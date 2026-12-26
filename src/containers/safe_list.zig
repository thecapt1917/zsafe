const std = @import("std");
const Error = @import("../core/error.zig").Error;

/// Bounds-checked dynamic LIFO list with explicit allocator ownership and borrow tracking.
/// shortcut: single-threaded only; synchronize via sync/.
pub fn SafeList(comptime T: type) type {
    return struct {
        const Self = @This();

        pub const SliceBorrow = struct {
            owner: *Self,
            slice: []const T,
            released: bool,

            pub fn items(self: *const SliceBorrow) Error![]const T {
                if (self.released) return Error.InvalidHandle;
                if (!self.owner.alive) return Error.BorrowExpired;
                return self.slice;
            }

            pub fn release(self: *SliceBorrow) void {
                if (self.released) return;
                self.released = true;
                if (self.owner.readers > 0) self.owner.readers -= 1;
            }
        };

        allocator: std.mem.Allocator,
        list: std.ArrayList(T),
        alive: bool,
        readers: usize,

        pub fn init(allocator: std.mem.Allocator) Self {
            return .{
                .allocator = allocator,
                .list = .empty,
                .alive = true,
                .readers = 0,
            };
        }

        pub fn deinit(self: *Self) Error!void {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (self.readers > 0) return Error.MutableBorrowConflict;
            self.alive = false;
            self.list.deinit(self.allocator);
        }

        pub fn push(self: *Self, item: T) (Error || std.mem.Allocator.Error)!void {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (self.readers > 0) return Error.MutableBorrowConflict;
            try self.list.append(self.allocator, item);
        }

        pub fn pop(self: *Self) Error!?T {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (self.readers > 0) return Error.MutableBorrowConflict;
            return self.list.pop();
        }

        pub fn get(self: *const Self, index: usize) Error!?T {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (index >= self.list.items.len) return null;
            return self.list.items[index];
        }

        pub fn len(self: *const Self) usize {
            if (!self.alive) return 0;
            return self.list.items.len;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.len() == 0;
        }

        pub fn borrowSlice(self: *Self) Error!SliceBorrow {
            if (!self.alive) return Error.AlreadyDeinitialized;
            self.readers += 1;
            return .{
                .owner = self,
                .slice = self.list.items,
                .released = false,
            };
        }
    };
}

test "safe list push, pop, get, borrow, deinit" {
    var list = SafeList(i32).init(std.testing.allocator);
    try std.testing.expect(list.isEmpty());
    try std.testing.expectEqual(@as(?i32, null), try list.pop());

    try list.push(10);
    try list.push(20);
    try std.testing.expectEqual(@as(usize, 2), list.len());
    try std.testing.expectEqual(@as(?i32, 10), try list.get(0));
    try std.testing.expectEqual(@as(?i32, null), try list.get(2));

    var b = try list.borrowSlice();
    try std.testing.expectEqualSlices(i32, &.{ 10, 20 }, try b.items());
    try std.testing.expectError(Error.MutableBorrowConflict, list.push(30));
    try std.testing.expectError(Error.MutableBorrowConflict, list.pop());
    b.release();
    b.release(); // idempotent

    try std.testing.expectEqual(@as(?i32, 20), try list.pop());
    try std.testing.expectEqual(@as(?i32, 10), try list.pop());
    try std.testing.expectEqual(@as(?i32, null), try list.pop());
    try list.deinit();
    try std.testing.expectError(Error.AlreadyDeinitialized, list.deinit());
}
