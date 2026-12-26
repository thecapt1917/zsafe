const std = @import("std");
const rules = @import("analyzer_rules");

/// Decodes a file:// URI into a filesystem path (handles Windows drive letters and %20 / %3A).
pub fn decodeFileUri(allocator: std.mem.Allocator, uri: []const u8) ![]u8 {
    var rest = uri;
    const has_triple_slash = std.mem.startsWith(u8, rest, "file:///");
    if (has_triple_slash) {
        rest = rest["file:///".len..];
    } else if (std.mem.startsWith(u8, rest, "file://")) {
        rest = rest["file://".len..];
    }

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var i: usize = 0;
    while (i < rest.len) {
        if (rest[i] == '%' and i + 2 < rest.len) {
            if (std.fmt.parseInt(u8, rest[i + 1 .. i + 3], 16)) |byte| {
                try out.append(allocator, byte);
                i += 3;
                continue;
            } else |_| {}
        }
        try out.append(allocator, rest[i]);
        i += 1;
    }

    // Check Windows drive letter AFTER percent-decoding (handles file:///d%3A/...).
    const is_windows_drive = out.items.len >= 2 and std.ascii.isAlphabetic(out.items[0]) and out.items[1] == ':';
    if (has_triple_slash and !is_windows_drive) {
        try out.insert(allocator, 0, '/');
    }
    return out.toOwnedSlice(allocator);
}

/// Parses Content-Length from LSP header lines; returns null if missing or malformed.
pub fn parseContentLength(header_block: []const u8) ?usize {
    var it = std.mem.splitScalar(u8, header_block, '\n');
    while (it.next()) |raw_line| {
        const line = std.mem.trimEnd(u8, raw_line, "\r");
        const prefix = "Content-Length:";
        if (line.len >= prefix.len and std.ascii.eqlIgnoreCase(line[0..prefix.len], prefix)) {
            const val = std.mem.trim(u8, line[prefix.len..], " \t");
            return std.fmt.parseInt(usize, val, 10) catch null;
        }
    }
    return null;
}

fn writeFramed(out: *std.Io.Writer, json_body: []const u8) !void {
    try out.print("Content-Length: {d}\r\n\r\n{s}", .{ json_body.len, json_body });
    try out.flush();
}

fn writeJsonString(w: *std.Io.Writer, s: []const u8) !void {
    try w.writeByte('"');
    for (s) |c| switch (c) {
        '"' => try w.writeAll("\\\""),
        '\\' => try w.writeAll("\\\\"),
        '\n' => try w.writeAll("\\n"),
        '\r' => try w.writeAll("\\r"),
        '\t' => try w.writeAll("\\t"),
        else => try w.writeByte(c),
    };
    try w.writeByte('"');
}

fn publishDiagnostics(
    allocator: std.mem.Allocator,
    io: std.Io,
    out: *std.Io.Writer,
    uri: []const u8,
    inline_text: ?[]const u8,
) !void {
    const path = try decodeFileUri(allocator, uri);
    defer allocator.free(path);

    const owned_raw: ?[]u8 = if (inline_text == null)
        (std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .unlimited) catch return)
    else
        null;
    defer if (owned_raw) |r| allocator.free(r);
    const raw = inline_text orelse owned_raw.?;

    const source = try allocator.allocSentinel(u8, raw.len, 0);
    defer allocator.free(source);
    @memcpy(source, raw);

    const ds = rules.analyzeSource(allocator, path, source) catch return;
    defer allocator.free(ds);

    var aw: std.Io.Writer.Allocating = .init(allocator);
    defer aw.deinit();
    try aw.writer.writeAll("{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{\"uri\":");
    try writeJsonString(&aw.writer, uri);
    try aw.writer.writeAll(",\"diagnostics\":[");
    for (ds, 0..) |d, idx| {
        if (idx > 0) try aw.writer.writeByte(',');
        const line0 = if (d.line > 0) d.line - 1 else 0;
        try aw.writer.print(
            "{{\"range\":{{\"start\":{{\"line\":{d},\"character\":{d}}},\"end\":{{\"line\":{d},\"character\":{d}}}}},\"severity\":2,\"code\":\"{s}\",\"source\":\"zsafe\",\"message\":",
            .{ line0, d.col, line0, d.end_col, @tagName(d.code) },
        );
        try writeJsonString(&aw.writer, d.reason);
        try aw.writer.writeByte('}');
    }
    try aw.writer.writeAll("]}}");
    try writeFramed(out, aw.written());
}

fn readMessage(allocator: std.mem.Allocator, in: *std.Io.Reader) !?[]u8 {
    var header: std.ArrayList(u8) = .empty;
    defer header.deinit(allocator);

    while (true) {
        const b = in.takeByte() catch |err| switch (err) {
            error.EndOfStream => return null,
            else => return err,
        };
        try header.append(allocator, b);
        const len = header.items.len;
        if (len >= 4 and std.mem.eql(u8, header.items[len - 4 .. len], "\r\n\r\n")) break;
        if (len >= 2 and std.mem.eql(u8, header.items[len - 2 .. len], "\n\n")) break;
        if (len > 8192) return error.InvalidHeader;
    }

    const content_len = parseContentLength(header.items) orelse return error.InvalidHeader;
    const body = try allocator.alloc(u8, content_len);
    errdefer allocator.free(body);
    try in.readSliceAll(body);
    return body;
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    const io = init.io;

    var in_buf: [8192]u8 = undefined;
    var out_buf: [8192]u8 = undefined;
    var stdin_r = std.Io.File.stdin().reader(io, &in_buf);
    var stdout_w = std.Io.File.stdout().writer(io, &out_buf);
    const in = &stdin_r.interface;
    const out = &stdout_w.interface;

    var shutting_down = false;

    while (true) {
        const body = readMessage(allocator, in) catch |err| switch (err) {
            error.InvalidHeader => {
                try writeFramed(out, "{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32700,\"message\":\"Invalid Content-Length header\"}}");
                continue;
            },
            else => return err,
        } orelse break;
        defer allocator.free(body);

        var parsed = std.json.parseFromSlice(std.json.Value, allocator, body, .{}) catch {
            try writeFramed(out, "{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32700,\"message\":\"Parse error\"}}");
            continue;
        };
        defer parsed.deinit();

        const obj = switch (parsed.value) {
            .object => |o| o,
            else => continue,
        };
        const method_val = obj.get("method") orelse continue;
        const method = switch (method_val) {
            .string => |s| s,
            else => continue,
        };

        if (std.mem.eql(u8, method, "initialize")) {
            var aw: std.Io.Writer.Allocating = .init(allocator);
            defer aw.deinit();
            try aw.writer.writeAll("{\"jsonrpc\":\"2.0\",\"id\":");
            if (obj.get("id")) |id_val| {
                switch (id_val) {
                    .integer => |n| try aw.writer.print("{d}", .{n}),
                    .string => |s| try writeJsonString(&aw.writer, s),
                    else => try aw.writer.writeAll("null"),
                }
            } else try aw.writer.writeAll("null");
            try aw.writer.writeAll(",\"result\":{\"capabilities\":{\"textDocumentSync\":1}}}");
            try writeFramed(out, aw.written());
        } else if (std.mem.eql(u8, method, "textDocument/didOpen") or
            std.mem.eql(u8, method, "textDocument/didSave") or
            std.mem.eql(u8, method, "textDocument/didChange"))
        {
            const params = obj.get("params") orelse continue;
            if (params != .object) continue;
            const td = params.object.get("textDocument") orelse continue;
            if (td != .object) continue;
            const uri_val = td.object.get("uri") orelse continue;
            if (uri_val != .string) continue;

            var inline_text: ?[]const u8 = null;
            if (std.mem.eql(u8, method, "textDocument/didOpen")) {
                if (td.object.get("text")) |tv| {
                    if (tv == .string) inline_text = tv.string;
                }
            } else if (std.mem.eql(u8, method, "textDocument/didChange")) {
                if (params.object.get("contentChanges")) |cc| {
                    if (cc == .array and cc.array.items.len > 0) {
                        const first = cc.array.items[0];
                        if (first == .object) {
                            if (first.object.get("text")) |tv| {
                                if (tv == .string) inline_text = tv.string;
                            }
                        }
                    }
                }
            }
            try publishDiagnostics(allocator, io, out, uri_val.string, inline_text);
        } else if (std.mem.eql(u8, method, "shutdown")) {
            shutting_down = true;
            var aw: std.Io.Writer.Allocating = .init(allocator);
            defer aw.deinit();
            try aw.writer.writeAll("{\"jsonrpc\":\"2.0\",\"id\":");
            if (obj.get("id")) |id_val| {
                switch (id_val) {
                    .integer => |n| try aw.writer.print("{d}", .{n}),
                    .string => |s| try writeJsonString(&aw.writer, s),
                    else => try aw.writer.writeAll("null"),
                }
            } else try aw.writer.writeAll("null");
            try aw.writer.writeAll(",\"result\":null}");
            try writeFramed(out, aw.written());
        } else if (std.mem.eql(u8, method, "exit")) {
            std.process.exit(if (shutting_down) 0 else 1);
        }
    }
}

test "decodeFileUri handles Windows drive letters and %20" {
    const p1 = try decodeFileUri(std.testing.allocator, "file:///D:/DEV/Zig/zsafe/src/zsafe.zig");
    defer std.testing.allocator.free(p1);
    try std.testing.expectEqualStrings("D:/DEV/Zig/zsafe/src/zsafe.zig", p1);

    const p2 = try decodeFileUri(std.testing.allocator, "file:///tmp/my%20file.zig");
    defer std.testing.allocator.free(p2);
    try std.testing.expectEqualStrings("/tmp/my file.zig", p2);

    const p3 = try decodeFileUri(std.testing.allocator, "file:///d%3A/DEV/Zig/zsafe/test_diag.zig");
    defer std.testing.allocator.free(p3);
    try std.testing.expectEqualStrings("d:/DEV/Zig/zsafe/test_diag.zig", p3);
}

test "parseContentLength parses valid header and rejects malformed" {
    try std.testing.expectEqual(@as(?usize, 42), parseContentLength("Content-Length: 42\r\n\r\n"));
    try std.testing.expectEqual(@as(?usize, 7), parseContentLength("content-length:7\r\n\r\n"));
    try std.testing.expectEqual(@as(?usize, null), parseContentLength("Content-Type: text/plain\r\n\r\n"));
    try std.testing.expectEqual(@as(?usize, null), parseContentLength("Content-Length: abc\r\n\r\n"));
}
