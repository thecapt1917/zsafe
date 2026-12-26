const std = @import("std");
const builtin = @import("builtin");
const zsafe = @import("zsafe");

pub fn main(init: std.process.Init) !void {
    const alloc = init.gpa;
    const io = init.io;
    const iterations: usize = 100_000;

    std.debug.print("zsafe bench (optimize={s}, iterations={d})\n", .{
        @tagName(builtin.mode),
        iterations,
    });

    // Raw Zig ArrayList vs SafeArray
    const t0 = std.Io.Clock.awake.now(io);
    var raw_list: std.ArrayList(u32) = .empty;
    defer raw_list.deinit(alloc);
    for (0..iterations) |i| try raw_list.append(alloc, @intCast(i));
    const t1 = std.Io.Clock.awake.now(io);

    var safe_arr = zsafe.SafeArray(u32).init(alloc);
    defer safe_arr.deinit() catch {};
    for (0..iterations) |i| try safe_arr.append(@intCast(i));
    const t2 = std.Io.Clock.awake.now(io);

    std.debug.print("  raw ArrayList append: {d} ns\n", .{t0.durationTo(t1).nanoseconds});
    std.debug.print("  SafeArray append:     {d} ns\n", .{t1.durationTo(t2).nanoseconds});
}
