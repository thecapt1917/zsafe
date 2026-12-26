const std = @import("std");
const Error = @import("../core/error.zig").Error;

/// Bounds-checked dynamic array with explicit allocator ownership and borrow tracking.
/// shortcut: single-threaded only; keep synchronization explicit in sync/.
pub fn SafeArray(comptime T: type) type {
    return struct {
        const Self = @This();

        pub const SliceBorrow = struct {
            array: *Self,
            slice: []const T,
            released: bool,

            pub fn items(self: *const SliceBorrow) Error![]const T {
                if (self.released) return Error.InvalidHandle;
                if (!self.array.alive) return Error.BorrowExpired;
                return self.slice;
            }

            pub fn release(self: *SliceBorrow) void {
                if (self.released) return;
                self.released = true;
                if (self.array.readers > 0) self.array.readers -= 1;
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

        pub fn len(self: *const Self) usize {
            if (!self.alive) return 0;
            return self.list.items.len;
        }

        pub fn append(self: *Self, item: T) (Error || std.mem.Allocator.Error)!void {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (self.readers > 0) return Error.MutableBorrowConflict;
            try self.list.append(self.allocator, item);
        }

        pub fn get(self: *const Self, index: usize) Error!?T {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (index >= self.list.items.len) return null;
            return self.list.items[index];
        }

        pub fn set(self: *Self, index: usize, value: T) Error!void {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (self.readers > 0) return Error.MutableBorrowConflict;
            if (index >= self.list.items.len) return Error.IndexOutOfBounds;
            self.list.items[index] = value;
        }

        pub fn borrowSlice(self: *Self) Error!SliceBorrow {
            if (!self.alive) return Error.AlreadyDeinitialized;
            self.readers += 1;
            return .{
                .array = self,
                .slice = self.list.items,
                .released = false,
            };
        }

        /// Unsafe escape hatch: caller assumes responsibility for slice invalidation and lifetime.
        pub fn asRawSliceUnsafe(self: *const Self) Error![]const T {
            if (!self.alive) return Error.AlreadyDeinitialized;
            return self.list.items;
        }
    };
}

test "safe array append, get, set, len, deinit" {
    var arr = SafeArray(u32).init(std.testing.allocator);
    try arr.append(10);
    try arr.append(20);
    try std.testing.expectEqual(@as(usize, 2), arr.len());
    try std.testing.expectEqual(@as(?u32, 10), try arr.get(0));
    try arr.set(1, 99);
    try std.testing.expectEqual(@as(?u32, 99), try arr.get(1));
    try arr.deinit();
}

test "safe array bounds checks" {
    var arr = SafeArray(u32).init(std.testing.allocator);
    defer arr.deinit() catch {};
    try arr.append(5);
    try std.testing.expectEqual(@as(?u32, null), try arr.get(1));
    try std.testing.expectError(Error.IndexOutOfBounds, arr.set(1, 7));
}

test "safe array double deinit returns AlreadyDeinitialized" {
    var arr = SafeArray(u8).init(std.testing.allocator);
    try arr.deinit();
    try std.testing.expectError(Error.AlreadyDeinitialized, arr.deinit());
}

test "safe array append/set blocked while slice borrowed" {
    var arr = SafeArray(i32).init(std.testing.allocator);
    defer arr.deinit() catch {};
    try arr.append(1);

    var borrow = try arr.borrowSlice();
    try std.testing.expectError(Error.MutableBorrowConflict, arr.append(2));
    try std.testing.expectError(Error.MutableBorrowConflict, arr.set(0, 9));
    try std.testing.expectEqualSlices(i32, &.{1}, try borrow.items());
    borrow.release();
    borrow.release(); // idempotent

    try arr.append(2);
    try std.testing.expectEqual(@as(usize, 2), arr.len());
}
