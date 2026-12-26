const std = @import("std");
const diag = @import("diagnostic.zig");
const rules = @import("rules.zig");

const Format = enum { text, json };

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    const io = init.io;

    var args_it = try std.process.Args.Iterator.initAllocator(init.minimal.args, allocator);
    defer args_it.deinit();
    _ = args_it.next(); // program name

    var target_path: ?[]const u8 = null;
    var format: Format = .text;

    while (args_it.next()) |arg| {
        if (std.mem.eql(u8, arg, "--format=json")) {
            format = .json;
        } else if (std.mem.eql(u8, arg, "--format=text")) {
            format = .text;
        } else if (target_path == null) {
            target_path = arg;
        } else {
            std.debug.print("usage: zsafe-analyzer <file-or-dir> [--format=text|json]\n", .{});
            std.process.exit(2);
        }
    }

    const path = target_path orelse {
        std.debug.print("usage: zsafe-analyzer <file-or-dir> [--format=text|json]\n", .{});
        std.process.exit(2);
    };

    var total_diagnostics: usize = 0;
    var out_buf: [4096]u8 = undefined;
    var stdout_w = std.Io.File.stdout().writer(io, &out_buf);
    const out = &stdout_w.interface;

    if (std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true })) |dir_const| {
        var dir = dir_const;
        defer dir.close(io);
        var walker = try dir.walk(allocator);
        defer walker.deinit();
        while (try walker.next(io)) |entry| {
            if (entry.kind != .file) continue;
            if (!std.mem.endsWith(u8, entry.path, ".zig")) continue;
            const full_path = try std.fs.path.join(allocator, &.{ path, entry.path });
            defer allocator.free(full_path);
            total_diagnostics += analyzeFile(allocator, io, full_path, format, out) catch |err| {
                std.debug.print("error analyzing {s}: {s}\n", .{ full_path, @errorName(err) });
                std.process.exit(2);
            };
        }
    } else |_| {
        total_diagnostics += analyzeFile(allocator, io, path, format, out) catch |err| {
            std.debug.print("error analyzing {s}: {s}\n", .{ path, @errorName(err) });
            std.process.exit(2);
        };
    }

    try out.flush();
    if (total_diagnostics > 0) std.process.exit(1);
}

fn analyzeFile(
    allocator: std.mem.Allocator,
    io: std.Io,
    path: []const u8,
    format: Format,
    out: *std.Io.Writer,
) !usize {
    const raw = try std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .unlimited);
    defer allocator.free(raw);

    const source = try allocator.allocSentinel(u8, raw.len, 0);
    defer allocator.free(source);
    @memcpy(source, raw);

    const ds = try rules.analyzeSource(allocator, path, source);
    defer allocator.free(ds);

    for (ds) |d| {
        switch (format) {
            .text => try diag.formatText(d, out),
            .json => try diag.formatJson(d, out),
        }
    }
    return ds.len;
}

test {
    _ = diag;
    _ = rules;
}
