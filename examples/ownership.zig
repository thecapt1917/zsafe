const std = @import("std");
const zsafe = @import("zsafe");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer _ = gpa.deinit();
    const alloc = gpa.allocator();

    var owner = try zsafe.Owned(i32).init(alloc, 42);
    var moved = try owner.move();
    defer moved.deinit() catch {};

    var b = try moved.borrow();
    const val = (try b.get()).*;
    b.release();

    var bm = try moved.borrowMut();
    (try bm.get()).* = val + 8;
    bm.release();

    std.debug.print("ownership example ok: {d}\n", .{(try moved.get()).*});
}
