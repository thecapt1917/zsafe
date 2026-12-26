const std = @import("std");
const Error = @import("../core/error.zig").Error;

/// Managed UTF-8/byte string with explicit allocator ownership and borrow tracking.
/// shortcut: single-threaded only; synchronize via sync/.
pub const SafeString = struct {
    pub const SliceBorrow = struct {
        owner: *SafeString,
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

    pub fn init(allocator: std.mem.Allocator) SafeString {
        return .{
            .allocator = allocator,
            .list = .empty,
            .alive = true,
            .readers = 0,
        };
    }

    pub fn deinit(self: *SafeString) Error!void {
        if (!self.alive) return Error.AlreadyDeinitialized;
        if (self.readers > 0) return Error.MutableBorrowConflict;
        self.alive = false;
        self.list.deinit(self.allocator);
    }

    pub fn len(self: *const SafeString) usize {
        if (!self.alive) return 0;
        return self.list.items.len;
    }

    pub fn appendSlice(self: *SafeString, data: []const u8) (Error || std.mem.Allocator.Error)!void {
        if (!self.alive) return Error.AlreadyDeinitialized;
        if (self.readers > 0) return Error.MutableBorrowConflict;
        try self.list.appendSlice(self.allocator, data);
    }

    pub fn clear(self: *SafeString) Error!void {
        if (!self.alive) return Error.AlreadyDeinitialized;
        if (self.readers > 0) return Error.MutableBorrowConflict;
        self.list.clearRetainingCapacity();
    }

    pub fn borrowSlice(self: *SafeString) Error!SliceBorrow {
        if (!self.alive) return Error.AlreadyDeinitialized;
        self.readers += 1;
        return .{
            .owner = self,
            .slice = self.list.items,
            .released = false,
        };
    }

    /// Unsafe escape hatch: caller assumes responsibility for slice invalidation and lifetime.
    pub fn asRawSliceUnsafe(self: *const SafeString) Error![]const u8 {
        if (!self.alive) return Error.AlreadyDeinitialized;
        return self.list.items;
    }
};

test "safe string append, borrow, clear, deinit" {
    var s = SafeString.init(std.testing.allocator);
    try s.appendSlice("hello");
    try s.appendSlice(" zsafe");
    try std.testing.expectEqual(@as(usize, 11), s.len());

    var b = try s.borrowSlice();
    try std.testing.expectEqualStrings("hello zsafe", try b.items());
    try std.testing.expectError(Error.MutableBorrowConflict, s.appendSlice("!"));
    try std.testing.expectError(Error.MutableBorrowConflict, s.clear());
    b.release();
    b.release(); // idempotent

    try s.clear();
    try std.testing.expectEqual(@as(usize, 0), s.len());
    try s.deinit();
    try std.testing.expectError(Error.AlreadyDeinitialized, s.deinit());
}
