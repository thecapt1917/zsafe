const std = @import("std");

pub const Severity = enum {
    warning,
    @"error",
};

pub const Code = enum {
    ZSAFE001, // possible use-after-free
    ZSAFE002, // possible double-free
    ZSAFE003, // possible missing cleanup
    ZSAFE004, // unsafe pointer/raw escape
    ZSAFE005, // possible use after move
    ZSAFE006, // possible missing borrow release
};

pub const Diagnostic = struct {
    code: Code,
    severity: Severity,
    file: []const u8,
    line: usize,
    col: usize = 0,
    end_col: usize = 1,
    reason: []const u8,
    suggestion: []const u8,
};

pub fn formatText(d: Diagnostic, writer: *std.Io.Writer) !void {
    try writer.print(
        "{s}[{s}]: {s}:{d}\n  reason: {s}\n  suggestion: {s}\n",
        .{
            @tagName(d.severity),
            @tagName(d.code),
            d.file,
            d.line,
            d.reason,
            d.suggestion,
        },
    );
}

pub fn formatJson(d: Diagnostic, writer: *std.Io.Writer) !void {
    try writer.print(
        "{{\"code\":\"{s}\",\"severity\":\"{s}\",\"file\":",
        .{ @tagName(d.code), @tagName(d.severity) },
    );
    try writeJsonString(d.file, writer);
    try writer.print(",\"line\":{d},\"reason\":", .{d.line});
    try writeJsonString(d.reason, writer);
    try writer.writeAll(",\"suggestion\":");
    try writeJsonString(d.suggestion, writer);
    try writer.writeAll("}\n");
}

fn writeJsonString(s: []const u8, writer: *std.Io.Writer) !void {
    try writer.writeByte('"');
    for (s) |c| switch (c) {
        '"' => try writer.writeAll("\\\""),
        '\\' => try writer.writeAll("\\\\"),
        '\n' => try writer.writeAll("\\n"),
        '\r' => try writer.writeAll("\\r"),
        '\t' => try writer.writeAll("\\t"),
        else => try writer.writeByte(c),
    };
    try writer.writeByte('"');
}

test "formatText includes severity, code, location, reason, suggestion" {
    var aw: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer aw.deinit();

    const d: Diagnostic = .{
        .code = .ZSAFE001,
        .severity = .warning,
        .file = "src/example.zig",
        .line = 42,
        .reason = "owner may have been deinitialized",
        .suggestion = "review lifetime",
    };
    try formatText(d, &aw.writer);
    const out = aw.written();
    try std.testing.expect(std.mem.indexOf(u8, out, "warning[ZSAFE001]") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "src/example.zig:42") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "owner may have been deinitialized") != null);
}

test "formatJson emits valid JSON line" {
    var aw: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer aw.deinit();

    const d: Diagnostic = .{
        .code = .ZSAFE004,
        .severity = .warning,
        .file = "src\\a.zig",
        .line = 7,
        .reason = "unsafe escape",
        .suggestion = "audit caller",
    };
    try formatJson(d, &aw.writer);
    const out = aw.written();
    try std.testing.expect(std.mem.indexOf(u8, out, "\"code\":\"ZSAFE004\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "\"file\":\"src\\\\a.zig\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "\"line\":7") != null);
}
