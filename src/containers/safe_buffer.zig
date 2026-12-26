const std = @import("std");
const Error = @import("../core/error.zig").Error;

/// Bounds-checked byte buffer with explicit allocator ownership and borrow tracking.
/// shortcut: single-threaded only; synchronize via sync/.
pub const SafeBuffer = struct {
    pub const SliceBorrow = struct {
        owner: *SafeBuffer,
        slice: []const u8,
        released: bool,

        pub fn items(self: *const SliceBorrow) Error![]const u8 {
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
    list: std.ArrayList(u8),
    alive: bool,
    readers: usize,

    pub fn init(allocator: std.mem.Allocator) SafeBuffer {
        return .{
            .allocator = allocator,
            .list = .empty,
            .alive = true,
            .readers = 0,
        };
    }

    pub fn deinit(self: *SafeBuffer) Error!void {
        if (!self.alive) return Error.AlreadyDeinitialized;
        if (self.readers > 0) return Error.MutableBorrowConflict;
        self.alive = false;
        self.list.deinit(self.allocator);
    }

    pub fn len(self: *const SafeBuffer) usize {
        if (!self.alive) return 0;
        return self.list.items.len;
    }

    pub fn appendSlice(self: *SafeBuffer, data: []const u8) (Error || std.mem.Allocator.Error)!void {
        if (!self.alive) return Error.AlreadyDeinitialized;
        if (self.readers > 0) return Error.MutableBorrowConflict;
        try self.list.appendSlice(self.allocator, data);
    }

    pub fn clear(self: *SafeBuffer) Error!void {
        if (!self.alive) return Error.AlreadyDeinitialized;
        if (self.readers > 0) return Error.MutableBorrowConflict;
        self.list.clearRetainingCapacity();
    }

    pub fn readAt(self: *const SafeBuffer, index: usize) Error!?u8 {
        if (!self.alive) return Error.AlreadyDeinitialized;
        if (index >= self.list.items.len) return null;
        return self.list.items[index];
    }

    pub fn writeAt(self: *SafeBuffer, index: usize, byte: u8) Error!void {
        if (!self.alive) return Error.AlreadyDeinitialized;
        if (self.readers > 0) return Error.MutableBorrowConflict;
        if (index >= self.list.items.len) return Error.IndexOutOfBounds;
        self.list.items[index] = byte;
    }

    pub fn borrowSlice(self: *SafeBuffer) Error!SliceBorrow {
        if (!self.alive) return Error.AlreadyDeinitialized;
        self.readers += 1;
        return .{
            .owner = self,
            .slice = self.list.items,
            .released = false,
        };
    }

    /// Unsafe escape hatch: caller assumes responsibility for slice invalidation and lifetime.
    pub fn asRawSliceUnsafe(self: *const SafeBuffer) Error![]const u8 {
        if (!self.alive) return Error.AlreadyDeinitialized;
        return self.list.items;
    }
};

test "safe buffer append, readAt, writeAt, borrow, deinit" {
    var buf = SafeBuffer.init(std.testing.allocator);
    try buf.appendSlice(&.{ 1, 2, 3 });
    try std.testing.expectEqual(@as(?u8, 2), try buf.readAt(1));
    try std.testing.expectEqual(@as(?u8, null), try buf.readAt(3));
    try std.testing.expectError(Error.IndexOutOfBounds, buf.writeAt(3, 9));
    try buf.writeAt(1, 42);
    try std.testing.expectEqual(@as(?u8, 42), try buf.readAt(1));

    var b = try buf.borrowSlice();
    try std.testing.expectEqualSlices(u8, &.{ 1, 42, 3 }, try b.items());
    try std.testing.expectError(Error.MutableBorrowConflict, buf.writeAt(0, 7));
    try std.testing.expectError(Error.MutableBorrowConflict, buf.appendSlice(&.{4}));
    try std.testing.expectError(Error.MutableBorrowConflict, buf.clear());
    b.release();
    b.release();

    try buf.clear();
    try std.testing.expectEqual(@as(usize, 0), buf.len());
    try buf.deinit();
    try std.testing.expectError(Error.AlreadyDeinitialized, buf.deinit());
}
