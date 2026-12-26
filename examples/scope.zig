const std = @import("std");
const zsafe = @import("zsafe");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer _ = gpa.deinit();
    const alloc = gpa.allocator();

    var scope = try zsafe.Scope.init(alloc);
    defer scope.deinit();

    var ref = try scope.create(u32, 10);
    defer ref.release();
    (try ref.getMut()).* += 32;

    std.debug.print("scope example ok: {d}\n", .{(try ref.get()).*});
}
