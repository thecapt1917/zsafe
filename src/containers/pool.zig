const std = @import("std");
const Error = @import("../core/error.zig").Error;

/// Generational handle pool (slotmap) detecting stale handles even after slot reuse.
/// shortcut: single-threaded only; synchronize via sync/.
pub fn Pool(comptime T: type) type {
    return struct {
        const Self = @This();

        pub const Handle = struct {
            index: usize,
            generation: u64,
        };

        const Slot = struct {
            value: ?T,
            generation: u64,
            alive: bool,
        };

        allocator: std.mem.Allocator,
        slots: std.ArrayList(Slot),
        free_list: std.ArrayList(usize),
        active_count: usize,
        alive: bool,

        pub fn init(allocator: std.mem.Allocator) Self {
            return .{
                .allocator = allocator,
                .slots = .empty,
                .free_list = .empty,
                .active_count = 0,
                .alive = true,
            };
        }

        pub fn deinit(self: *Self) Error!void {
            if (!self.alive) return Error.AlreadyDeinitialized;
            self.alive = false;
            self.slots.deinit(self.allocator);
            self.free_list.deinit(self.allocator);
            self.active_count = 0;
        }

        pub fn len(self: *const Self) usize {
            if (!self.alive) return 0;
            return self.active_count;
        }

        pub fn insert(self: *Self, value: T) (Error || std.mem.Allocator.Error)!Handle {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (self.free_list.pop()) |idx| {
                const slot = &self.slots.items[idx];
                slot.value = value;
                slot.alive = true;
                self.active_count += 1;
                return .{ .index = idx, .generation = slot.generation };
            }
            const idx = self.slots.items.len;
            try self.slots.append(self.allocator, .{
                .value = value,
                .generation = 0,
                .alive = true,
            });
            self.active_count += 1;
            return .{ .index = idx, .generation = 0 };
        }

        pub fn isValid(self: *const Self, handle: Handle) bool {
            if (!self.alive) return false;
            if (handle.index >= self.slots.items.len) return false;
            const slot = &self.slots.items[handle.index];
            return slot.alive and slot.generation == handle.generation;
        }

        pub fn get(self: *const Self, handle: Handle) Error!*const T {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (handle.index >= self.slots.items.len) return Error.InvalidHandle;
            const slot = &self.slots.items[handle.index];
            if (!slot.alive or slot.generation != handle.generation) return Error.InvalidHandle;
            return &(slot.value.?);
        }

        pub fn getMut(self: *Self, handle: Handle) Error!*T {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (handle.index >= self.slots.items.len) return Error.InvalidHandle;
            const slot = &self.slots.items[handle.index];
            if (!slot.alive or slot.generation != handle.generation) return Error.InvalidHandle;
            return &(slot.value.?);
        }

        pub fn remove(self: *Self, handle: Handle) Error!T {
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (handle.index >= self.slots.items.len) return Error.InvalidHandle;
            const slot = &self.slots.items[handle.index];
            if (!slot.alive or slot.generation != handle.generation) return Error.InvalidHandle;

            const value = slot.value.?;
            slot.value = null;
            slot.alive = false;
            slot.generation +%= 1;
            self.active_count -= 1;
            self.free_list.append(self.allocator, handle.index) catch {};
            return value;
        }
    };
}

test "pool insert, get, getMut, remove, len, deinit" {
    var pool = Pool(i32).init(std.testing.allocator);
    const h1 = try pool.insert(10);
    const h2 = try pool.insert(20);
    try std.testing.expectEqual(@as(usize, 2), pool.len());
    try std.testing.expect(pool.isValid(h1));
    (try pool.getMut(h1)).* = 15;
    try std.testing.expectEqual(@as(i32, 15), (try pool.get(h1)).*);
    try std.testing.expectEqual(@as(i32, 20), (try pool.get(h2)).*);

    const removed = try pool.remove(h1);
    try std.testing.expectEqual(@as(i32, 15), removed);
    try std.testing.expectEqual(@as(usize, 1), pool.len());
    try std.testing.expect(!pool.isValid(h1));
    try std.testing.expectError(Error.InvalidHandle, pool.get(h1));
    try std.testing.expectError(Error.InvalidHandle, pool.remove(h1));

    try pool.deinit();
    try std.testing.expectError(Error.AlreadyDeinitialized, pool.deinit());
}

test "pool rejects stale handle after slot reuse" {
    var pool = Pool(u32).init(std.testing.allocator);
    defer pool.deinit() catch {};

    const old_h = try pool.insert(100);
    _ = try pool.remove(old_h);
    const new_h = try pool.insert(200);

    try std.testing.expectEqual(old_h.index, new_h.index);
    try std.testing.expect(old_h.generation != new_h.generation);
    try std.testing.expect(!pool.isValid(old_h));
    try std.testing.expectError(Error.InvalidHandle, pool.get(old_h));
    try std.testing.expectEqual(@as(u32, 200), (try pool.get(new_h)).*);
}
