const std = @import("std");
const Error = @import("../core/error.zig").Error;
const Arc = @import("sync.zig").Arc;

/// Bounded thread-safe FIFO channel backed by a ring buffer and spinlock mutex.
/// shortcut: spinlock ring buffer (no Io context required); switch to std.Io.Condition/Mutex for blocking waits.
pub fn Channel(comptime T: type) type {
    return struct {
        const Self = @This();

        allocator: std.mem.Allocator,
        buffer: []T,
        head: usize,
        tail: usize,
        count: usize,
        closed: bool,
        alive: bool,
        mu: std.atomic.Mutex,

        pub fn init(allocator: std.mem.Allocator, capacity: usize) (Error || std.mem.Allocator.Error)!Self {
            if (capacity == 0) return Error.InvalidHandle;
            const buffer = try allocator.alloc(T, capacity);
            return .{
                .allocator = allocator,
                .buffer = buffer,
                .head = 0,
                .tail = 0,
                .count = 0,
                .closed = false,
                .alive = true,
                .mu = .unlocked,
            };
        }

        fn lock(self: *Self) void {
            while (!self.mu.tryLock()) std.atomic.spinLoopHint();
        }

        fn unlock(self: *Self) void {
            self.mu.unlock();
        }

        pub fn deinit(self: *Self) Error!void {
            self.lock();
            if (!self.alive) {
                self.unlock();
                return Error.AlreadyDeinitialized;
            }
            self.alive = false;
            self.closed = true;
            const buf = self.buffer;
            const alloc = self.allocator;
            self.unlock();
            alloc.free(buf);
        }

        pub fn close(self: *Self) void {
            self.lock();
            defer self.unlock();
            self.closed = true;
        }

        pub fn len(self: *Self) usize {
            self.lock();
            defer self.unlock();
            return self.count;
        }

        /// Non-blocking send; returns false when the buffer is full.
        pub fn trySend(self: *Self, item: T) Error!bool {
            self.lock();
            defer self.unlock();
            if (!self.alive or self.closed) return Error.AlreadyDeinitialized;
            if (self.count == self.buffer.len) return false;
            self.buffer[self.tail] = item;
            self.tail = (self.tail + 1) % self.buffer.len;
            self.count += 1;
            return true;
        }

        /// Non-blocking receive; returns null when the buffer is empty.
        pub fn tryRecv(self: *Self) Error!?T {
            self.lock();
            defer self.unlock();
            if (!self.alive) return Error.AlreadyDeinitialized;
            if (self.count == 0) return null;
            const item = self.buffer[self.head];
            self.head = (self.head + 1) % self.buffer.len;
            self.count -= 1;
            return item;
        }

        /// Spins until space is available or the channel is closed.
        pub fn send(self: *Self, item: T) Error!void {
            while (true) {
                if (try self.trySend(item)) return;
                std.atomic.spinLoopHint();
            }
        }

        /// Spins until an item is available, or returns AlreadyDeinitialized when closed & empty.
        pub fn recv(self: *Self) Error!T {
            while (true) {
                self.lock();
                if (!self.alive) {
                    self.unlock();
                    return Error.AlreadyDeinitialized;
                }
                if (self.count > 0) {
                    const item = self.buffer[self.head];
                    self.head = (self.head + 1) % self.buffer.len;
                    self.count -= 1;
                    self.unlock();
                    return item;
                }
                const is_closed = self.closed;
                self.unlock();
                if (is_closed) return Error.AlreadyDeinitialized;
                std.atomic.spinLoopHint();
            }
        }
    };
}

test "channel fifo, trySend full, tryRecv empty, close, double deinit" {
    try std.testing.expectError(Error.InvalidHandle, Channel(u32).init(std.testing.allocator, 0));

    var ch = try Channel(u32).init(std.testing.allocator, 2);
    try std.testing.expectEqual(@as(?u32, null), try ch.tryRecv());
    try std.testing.expect(try ch.trySend(1));
    try std.testing.expect(try ch.trySend(2));
    try std.testing.expect(!try ch.trySend(3));
    try std.testing.expectEqual(@as(usize, 2), ch.len());

    try std.testing.expectEqual(@as(?u32, 1), try ch.tryRecv());
    try std.testing.expectEqual(@as(?u32, 2), try ch.tryRecv());
    try std.testing.expectEqual(@as(?u32, null), try ch.tryRecv());

    ch.close();
    try std.testing.expectError(Error.AlreadyDeinitialized, ch.recv());
    try std.testing.expectError(Error.AlreadyDeinitialized, ch.trySend(9));

    try ch.deinit();
    try std.testing.expectError(Error.AlreadyDeinitialized, ch.deinit());
}

test "channel multi-producer single-consumer across threads" {
    const Chan = Channel(usize);
    const cleanup = struct {
        fn deinitFn(c: *Chan, _: std.mem.Allocator) void {
            c.deinit() catch {};
        }
    }.deinitFn;

    var shared = try Arc(Chan).initWithDeinit(
        std.testing.allocator,
        try Chan.init(std.testing.allocator, 16),
        cleanup,
    );
    defer shared.release();

    const Producer = struct {
        fn run(arc: Arc(Chan), start: usize, end: usize) void {
            var h = arc;
            defer h.release();
            const ch = @constCast(h.get() catch return);
            var i = start;
            while (i < end) : (i += 1) {
                ch.send(i) catch return;
            }
        }
    };

    const t1 = try std.Thread.spawn(.{}, Producer.run, .{ try shared.clone(), 1, 251 });
    const t2 = try std.Thread.spawn(.{}, Producer.run, .{ try shared.clone(), 251, 501 });

    const ch = @constCast(try shared.get());
    var sum: usize = 0;
    var received: usize = 0;
    while (received < 500) : (received += 1) {
        sum += try ch.recv();
    }

    t1.join();
    t2.join();

    // Sum of 1..500 = 500 * 501 / 2 = 125250
    try std.testing.expectEqual(@as(usize, 125250), sum);
}
