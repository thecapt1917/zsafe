const std = @import("std");
const Error = @import("../core/error.zig").Error;

/// Hash map with explicit allocator ownership and borrow tracking to prevent
/// mutation/rehash invalidation while a borrowed value handle is active.
/// shortcut: single-threaded only; synchronize via sync/.
pub fn SafeMap(comptime K: type, comptime V: type) type {
    return struct {
        const Self = @This();

        pub const ValueBorrow = struct {
            owner: *Self,
            ptr: *const V,
            released: bool,

            pub fn get(self: *const ValueBorrow) Error!*const V {
                if (self.released) return Error.InvalidHandle;
                if (!self.owner.alive) return Error.BorrowExpired;
                return self.ptr;
            }

            pub fn release(self: *ValueBorrow) void {
                if (self.released) return;
                self.released = true;
                if (self.owner.readers > 0) self.owner.readers -= 1;
            }
        };

        allocator: std.mem.Allocator,
        map: std.AutoHashMapUnmanaged(K, V),
        alive: bool,
        readers: usize,

        pub fn init(allocator: std.mem.Allocator) Self {
            return .{
                .allocator = allocator,
                .map = .empty,
                .alive = true,
                .readers = 0,
            };
        }

        pub fn deinit(self: *Self) Error!void {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (self.readers > 0) return Error.MutableBorrowConflict;
            self.alive = false;
            self.map.deinit(self.allocator);
        }

        pub fn put(self: *Self, key: K, value: V) (Error || std.mem.Allocator.Error)!void {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (self.readers > 0) return Error.MutableBorrowConflict;
            try self.map.put(self.allocator, key, value);
        }

        pub fn get(self: *const Self, key: K) Error!?V {
            if (!self.alive) return Error.AlreadyDeinitialized;
            return self.map.get(key);
        }

        pub fn remove(self: *Self, key: K) Error!bool {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (self.readers > 0) return Error.MutableBorrowConflict;
            return self.map.remove(key);
        }

        pub fn contains(self: *const Self, key: K) Error!bool {
            if (!self.alive) return Error.AlreadyDeinitialized;
            return self.map.contains(key);
        }

        pub fn count(self: *const Self) usize {
            if (!self.alive) return 0;
            return self.map.count();
        }

        pub fn borrowValue(self: *Self, key: K) Error!?ValueBorrow {
            if (!self.alive) return Error.AlreadyDeinitialized;
            const ptr = self.map.getPtr(key) orelse return null;
            self.readers += 1;
            return .{
                .owner = self,
                .ptr = ptr,
                .released = false,
            };
        }
    };
}

test "safe map put, get, remove, borrowValue, deinit" {
    var m = SafeMap(u32, i32).init(std.testing.allocator);
    try m.put(1, 100);
    try m.put(2, 200);
    try std.testing.expectEqual(@as(usize, 2), m.count());
    try std.testing.expect(try m.contains(1));
    try std.testing.expectEqual(@as(?i32, 100), try m.get(1));
    try std.testing.expectEqual(@as(?i32, null), try m.get(99));

    var bv = (try m.borrowValue(1)).?;
    try std.testing.expectEqual(@as(i32, 100), (try bv.get()).*);
    try std.testing.expectError(Error.MutableBorrowConflict, m.put(3, 300));
    try std.testing.expectError(Error.MutableBorrowConflict, m.remove(1));
    bv.release();
    bv.release(); // idempotent
    try std.testing.expectError(Error.InvalidHandle, bv.get());

    try std.testing.expect(try m.remove(1));
    try std.testing.expectEqual(@as(usize, 1), m.count());
    try m.deinit();
    try std.testing.expectError(Error.AlreadyDeinitialized, m.deinit());
}
