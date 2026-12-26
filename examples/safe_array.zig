const std = @import("std");
const zsafe = @import("zsafe");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer _ = gpa.deinit();
    const alloc = gpa.allocator();

    var arr = zsafe.SafeArray(u32).init(alloc);
    defer arr.deinit() catch {};
    try arr.append(10);
    try arr.append(20);

    var slice_borrow = try arr.borrowSlice();
    defer slice_borrow.release();
    std.debug.print("safe_array example ok: len={d} first={d}\n", .{ arr.len(), (try slice_borrow.items())[0] });
}
