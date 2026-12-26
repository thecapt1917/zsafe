const std = @import("std");
const Error = @import("../core/error.zig").Error;

/// Explicit owner for non-memory resources (file handles, sockets, external handles).
/// Guarantees cleanup_fn runs at most once even if it returns an error.
/// shortcut: single-threaded only; synchronize via sync/.
pub fn Resource(comptime T: type, comptime CleanupErr: type) type {
    return struct {
        const Self = @This();

        value: T,
        cleanup_fn: *const fn (*T) CleanupErr!void,
        closed: bool,
        moved_out: bool,

        pub fn init(value: T, cleanup_fn: *const fn (*T) CleanupErr!void) Self {
            return .{
                .value = value,
                .cleanup_fn = cleanup_fn,
                .closed = false,
                .moved_out = false,
            };
        }

        fn ensureActive(self: *const Self) Error!void {
            if (self.moved_out) return Error.OwnershipTransferred;
            if (self.closed) return Error.AlreadyDeinitialized;
        }

        pub fn isValid(self: *const Self) bool {
            return !self.moved_out and !self.closed;
        }

        /// Marks the resource closed before calling cleanup_fn so failures cannot trigger double-close.
        pub fn deinit(self: *Self) (Error || CleanupErr)!void {
            try self.ensureActive();
            self.closed = true;
            try self.cleanup_fn(&self.value);
        }

        pub fn move(self: *Self) Error!Self {
            try self.ensureActive();
            const moved: Self = .{
                .value = self.value,
                .cleanup_fn = self.cleanup_fn,
                .closed = false,
                .moved_out = false,
            };
            self.moved_out = true;
            return moved;
        }

        pub fn get(self: *const Self) Error!*const T {
            try self.ensureActive();
            return &self.value;
        }

        pub fn getMut(self: *Self) Error!*T {
            try self.ensureActive();
            return &self.value;
        }

        /// Unsafe escape hatch: caller assumes responsibility for handle validity and closing order.
        pub fn asRawUnsafe(self: *const Self) Error!*const T {
            try self.ensureActive();
            return &self.value;
        }
    };
}

test "resource cleanup runs once and double deinit fails" {
    const FakeErr = error{CloseFailed};
    const Handle = struct {
        closes: *usize,
        fn close(h: *@This()) FakeErr!void {
            h.closes.* += 1;
        }
    };

    var close_count: usize = 0;
    var res = Resource(Handle, FakeErr).init(.{ .closes = &close_count }, Handle.close);
    try std.testing.expect(res.isValid());
    try res.deinit();
    try std.testing.expect(!res.isValid());
    try std.testing.expectEqual(@as(usize, 1), close_count);
    try std.testing.expectError(Error.AlreadyDeinitialized, res.deinit());
    try std.testing.expectEqual(@as(usize, 1), close_count);
}

test "resource cleanup error still marks closed to prevent double close" {
    const FakeErr = error{CloseFailed};
    const Handle = struct {
        closes: *usize,
        fn close(h: *@This()) FakeErr!void {
            h.closes.* += 1;
            return FakeErr.CloseFailed;
        }
    };

    var close_count: usize = 0;
    var res = Resource(Handle, FakeErr).init(.{ .closes = &close_count }, Handle.close);
    try std.testing.expectError(FakeErr.CloseFailed, res.deinit());
    try std.testing.expectError(Error.AlreadyDeinitialized, res.deinit());
    try std.testing.expectEqual(@as(usize, 1), close_count);
}

test "resource move transfers ownership and invalidates old handle" {
    const FakeErr = error{CloseFailed};
    const Handle = struct {
        id: u32,
        closes: *usize,
        fn close(h: *@This()) FakeErr!void {
            h.closes.* += 1;
        }
    };

    var close_count: usize = 0;
    var r1 = Resource(Handle, FakeErr).init(.{ .id = 7, .closes = &close_count }, Handle.close);
    var r2 = try r1.move();

    try std.testing.expect(!r1.isValid());
    try std.testing.expectError(Error.OwnershipTransferred, r1.get());
    try std.testing.expectError(Error.OwnershipTransferred, r1.move());
    try std.testing.expectError(Error.OwnershipTransferred, r1.deinit());

    try std.testing.expectEqual(@as(u32, 7), (try r2.get()).id);
    try r2.deinit();
    try std.testing.expectEqual(@as(usize, 1), close_count);
}
