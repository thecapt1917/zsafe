const std = @import("std");
const Error = @import("error.zig").Error;
const borrowed = @import("borrowed.zig");

pub const Borrowed = borrowed.Borrowed;
pub const BorrowedMut = borrowed.BorrowedMut;

/// Shared single-threaded control block keeping metadata alive until owner and all borrows release.
/// shortcut: single-threaded only; add atomic/mutex in Phase 6 sync/.
pub fn ControlBlock(comptime T: type) type {
    return struct {
        const Self = @This();

        value: T,
        allocator: std.mem.Allocator,
        deinit_fn: ?*const fn (*T, std.mem.Allocator) void,
        alive: bool,
        generation: u64,
        readers: usize,
        writer: bool,
        live_handles: usize,

        pub fn releaseHandle(self: *Self) void {
            self.live_handles -= 1;
            if (self.live_handles == 0) {
                const allocator = self.allocator;
                allocator.destroy(self);
            }
        }
    };
}

/// Explicit single-owner handle with runtime borrow and lifetime validation.
/// Allocates one ControlBlock(T) on the provided allocator; caller must call deinit() or intoRawUnsafe().
pub fn Owned(comptime T: type) type {
    return struct {
        const Self = @This();

        block: ?*ControlBlock(T),
        moved_out: bool,

        pub fn init(allocator: std.mem.Allocator, value: T) std.mem.Allocator.Error!Self {
            return initInternal(allocator, value, null);
        }

        pub fn initWithDeinit(
            allocator: std.mem.Allocator,
            value: T,
            deinit_fn: *const fn (*T, std.mem.Allocator) void,
        ) std.mem.Allocator.Error!Self {
            return initInternal(allocator, value, deinit_fn);
        }

        fn initInternal(
            allocator: std.mem.Allocator,
            value: T,
            deinit_fn: ?*const fn (*T, std.mem.Allocator) void,
        ) std.mem.Allocator.Error!Self {
            const block = try allocator.create(ControlBlock(T));
            block.* = .{
                .value = value,
                .allocator = allocator,
                .deinit_fn = deinit_fn,
                .alive = true,
                .generation = 0,
                .readers = 0,
                .writer = false,
                .live_handles = 1,
            };
            return .{
                .block = block,
                .moved_out = false,
            };
        }

        fn activeBlock(self: *const Self) Error!*ControlBlock(T) {
            if (self.moved_out) return Error.OwnershipTransferred;
            const block = self.block orelse return Error.AlreadyDeinitialized;
            if (!block.alive) return Error.AlreadyDeinitialized;
            return block;
        }

        pub fn isValid(self: *const Self) bool {
            if (self.moved_out) return false;
            const block = self.block orelse return false;
            return block.alive;
        }

        /// Invalidates the owned value and runs the optional cleanup hook.
        /// Any outstanding borrows remain safe to inspect and receive error.BorrowExpired.
        pub fn deinit(self: *Self) Error!void {
            const block = try self.activeBlock();
            block.alive = false;
            block.generation +%= 1;
            if (block.deinit_fn) |cleanup| {
                cleanup(&block.value, block.allocator);
            }
            self.block = null;
            block.releaseHandle();
        }

        /// Transfers ownership to a new handle and invalidates this handle.
        pub fn move(self: *Self) Error!Self {
            const block = try self.activeBlock();
            if (block.readers > 0 or block.writer) return Error.MutableBorrowConflict;
            self.moved_out = true;
            self.block = null;
            return .{
                .block = block,
                .moved_out = false,
            };
        }

        pub fn get(self: *const Self) Error!*const T {
            const block = try self.activeBlock();
            return &block.value;
        }

        pub fn getMut(self: *Self) Error!*T {
            const block = try self.activeBlock();
            if (block.readers > 0 or block.writer) return Error.MutableBorrowConflict;
            return &block.value;
        }

        pub fn borrow(self: *const Self) Error!Borrowed(T) {
            const block = try self.activeBlock();
            if (block.writer) return Error.MutableBorrowConflict;
            block.readers += 1;
            block.live_handles += 1;
            return .{
                .block = block,
                .expected_gen = block.generation,
                .released = false,
            };
        }

        pub fn borrowMut(self: *Self) Error!BorrowedMut(T) {
            const block = try self.activeBlock();
            if (block.readers > 0 or block.writer) return Error.MutableBorrowConflict;
            block.writer = true;
            block.live_handles += 1;
            return .{
                .block = block,
                .expected_gen = block.generation,
                .released = false,
            };
        }

        /// Unsafe escape hatch: caller assumes responsibility for pointer lifetime.
        pub fn asRawUnsafe(self: *const Self) Error!*const T {
            const block = try self.activeBlock();
            return &block.value;
        }

        /// Unsafe escape hatch: extracts T and invalidates the handle without running deinit_fn.
        pub fn intoRawUnsafe(self: *Self) Error!T {
            const block = try self.activeBlock();
            if (block.readers > 0 or block.writer) return Error.MutableBorrowConflict;
            const value = block.value;
            block.alive = false;
            block.generation +%= 1;
            self.block = null;
            block.releaseHandle();
            return value;
        }
    };
}

test "owned init, get, getMut, deinit" {
    var owned = try Owned(i32).init(std.testing.allocator, 42);
    try std.testing.expect(owned.isValid());
    try std.testing.expectEqual(@as(i32, 42), (try owned.get()).*);
    (try owned.getMut()).* = 99;
    try std.testing.expectEqual(@as(i32, 99), (try owned.get()).*);
    try owned.deinit();
    try std.testing.expect(!owned.isValid());
}

test "owned double deinit returns AlreadyDeinitialized" {
    var owned = try Owned(u8).init(std.testing.allocator, 7);
    try owned.deinit();
    try std.testing.expectError(Error.AlreadyDeinitialized, owned.deinit());
}

test "owned move transfers ownership and invalidates old handle" {
    var old_owner = try Owned(i32).init(std.testing.allocator, 10);
    var new_owner = try old_owner.move();

    try std.testing.expect(!old_owner.isValid());
    try std.testing.expectError(Error.OwnershipTransferred, old_owner.get());
    try std.testing.expectError(Error.OwnershipTransferred, old_owner.borrow());
    try std.testing.expectError(Error.OwnershipTransferred, old_owner.move());
    try std.testing.expectError(Error.OwnershipTransferred, old_owner.deinit());

    try std.testing.expect(new_owner.isValid());
    try std.testing.expectEqual(@as(i32, 10), (try new_owner.get()).*);
    try new_owner.deinit();
}

test "owned move fails while borrowed" {
    var owner = try Owned(i32).init(std.testing.allocator, 5);
    defer owner.deinit() catch {};

    var b = try owner.borrow();
    try std.testing.expectError(Error.MutableBorrowConflict, owner.move());
    b.release();

    var bm = try owner.borrowMut();
    try std.testing.expectError(Error.MutableBorrowConflict, owner.move());
    bm.release();
}

test "borrow multiple readers allowed, borrowMut conflicts" {
    var owner = try Owned(i32).init(std.testing.allocator, 123);
    defer owner.deinit() catch {};

    var b1 = try owner.borrow();
    var b2 = try owner.borrow();
    try std.testing.expectEqual(@as(i32, 123), (try b1.get()).*);
    try std.testing.expectEqual(@as(i32, 123), (try b2.get()).*);
    try std.testing.expectError(Error.MutableBorrowConflict, owner.borrowMut());

    b1.release();
    try std.testing.expectError(Error.MutableBorrowConflict, owner.borrowMut());
    b2.release();

    var bm = try owner.borrowMut();
    (try bm.get()).* = 456;
    bm.release();
    try std.testing.expectEqual(@as(i32, 456), (try owner.get()).*);
}

test "borrowMut exclusive and blocks borrow" {
    var owner = try Owned(i32).init(std.testing.allocator, 1);
    defer owner.deinit() catch {};

    var bm = try owner.borrowMut();
    try std.testing.expectError(Error.MutableBorrowConflict, owner.borrow());
    try std.testing.expectError(Error.MutableBorrowConflict, owner.borrowMut());
    try std.testing.expectError(Error.MutableBorrowConflict, owner.getMut());
    (try bm.get()).* = 2;
    bm.release();

    var b = try owner.borrow();
    try std.testing.expectEqual(@as(i32, 2), (try b.get()).*);
    b.release();
}

test "borrow after owner deinit returns BorrowExpired without UAF" {
    var owner = try Owned(i32).init(std.testing.allocator, 77);
    var b = try owner.borrow();
    try owner.deinit();

    try std.testing.expect(!b.isValid());
    try std.testing.expectError(Error.BorrowExpired, b.get());
    b.release();
}

test "borrow release is idempotent" {
    var owner = try Owned(i32).init(std.testing.allocator, 88);
    defer owner.deinit() catch {};

    var b = try owner.borrow();
    b.release();
    b.release();
    try std.testing.expectError(Error.InvalidHandle, b.get());

    var bm = try owner.borrowMut();
    bm.release();
    bm.release();
    try std.testing.expectError(Error.InvalidHandle, bm.get());
}

test "owned handles ZST" {
    var owned = try Owned(void).init(std.testing.allocator, {});
    try std.testing.expect(owned.isValid());
    _ = try owned.get();
    var b = try owned.borrow();
    _ = try b.get();
    b.release();
    try owned.deinit();
}

test "owned initWithDeinit runs cleanup and intoRawUnsafe skips it" {
    const State = struct {
        buf: []u8,
        fn cleanup(s: *@This(), alloc: std.mem.Allocator) void {
            alloc.free(s.buf);
        }
    };

    const buf1 = try std.testing.allocator.dupe(u8, "hi");
    var o1 = try Owned(State).initWithDeinit(std.testing.allocator, .{ .buf = buf1 }, State.cleanup);
    try o1.deinit();

    const buf2 = try std.testing.allocator.dupe(u8, "raw");
    var o2 = try Owned(State).initWithDeinit(std.testing.allocator, .{ .buf = buf2 }, State.cleanup);
    const extracted = try o2.intoRawUnsafe();
    defer std.testing.allocator.free(extracted.buf);
    try std.testing.expectError(Error.AlreadyDeinitialized, o2.deinit());
}
