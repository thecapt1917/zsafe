const std = @import("std");
const Error = @import("../core/error.zig").Error;

/// Atomic reference-counted shared owner for immutable access across threads.
/// Note: Arc(T) only synchronizes lifetime (refcount), NOT mutation of T.
/// For shared mutable state across threads, wrap T inside Mutex(T).
pub fn Arc(comptime T: type) type {
    return struct {
        const Self = @This();

        const Inner = struct {
            value: T,
            allocator: std.mem.Allocator,
            deinit_fn: ?*const fn (*T, std.mem.Allocator) void,
            ref_count: std.atomic.Value(usize),
        };

        inner: ?*Inner,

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
            const inner = try allocator.create(Inner);
            inner.* = .{
                .value = value,
                .allocator = allocator,
                .deinit_fn = deinit_fn,
                .ref_count = std.atomic.Value(usize).init(1),
            };
            return .{ .inner = inner };
        }

        /// Increments the atomic reference count and returns a new handle.
        pub fn clone(self: *const Self) Error!Self {
            const inner = self.inner orelse return Error.AlreadyDeinitialized;
            _ = inner.ref_count.fetchAdd(1, .monotonic);
            return .{ .inner = inner };
        }

        pub fn get(self: *const Self) Error!*const T {
            const inner = self.inner orelse return Error.AlreadyDeinitialized;
            return &inner.value;
        }

        pub fn strongCount(self: *const Self) usize {
            const inner = self.inner orelse return 0;
            return inner.ref_count.load(.acquire);
        }

        /// Decrements the reference count; frees Inner (and runs deinit_fn) when it hits 0.
        pub fn release(self: *Self) void {
            const inner = self.inner orelse return;
            self.inner = null;
            if (inner.ref_count.fetchSub(1, .acq_rel) == 1) {
                if (inner.deinit_fn) |cleanup| {
                    cleanup(&inner.value, inner.allocator);
                }
                const allocator = inner.allocator;
                allocator.destroy(inner);
            }
        }
    };
}

/// Mutex-protected container requiring an explicit lock guard for access.
pub fn Mutex(comptime T: type) type {
    return struct {
        const Self = @This();

        pub const Guard = struct {
            mutex: *Self,
            unlocked: bool,

            pub fn get(self: *const Guard) Error!*const T {
                if (self.unlocked) return Error.InvalidHandle;
                return &self.mutex.value;
            }

            pub fn getMut(self: *Guard) Error!*T {
                if (self.unlocked) return Error.InvalidHandle;
                return &self.mutex.value;
            }

            pub fn unlock(self: *Guard) void {
                if (self.unlocked) return;
                self.unlocked = true;
                self.mutex.mu.unlock();
            }
        };

        // shortcut: spinlock via std.atomic.Mutex (no Io context required); switch to std.Io.Mutex for blocking/long critical sections.
        mu: std.atomic.Mutex = .unlocked,
        value: T,

        pub fn init(value: T) Self {
            return .{ .value = value };
        }

        pub fn lock(self: *Self) Guard {
            while (!self.mu.tryLock()) std.atomic.spinLoopHint();
            return .{ .mutex = self, .unlocked = false };
        }
    };
}

/// Alias for Arc(T) per PRD §11 naming.
pub const Shared = Arc;

/// Atomic readers-writer lock allowing multiple concurrent readers or one exclusive writer.
/// No std.Io context required; suitable for short critical sections.
pub fn RwLock(comptime T: type) type {
    return struct {
        const Self = @This();
        const WRITER_BIT: usize = 1 << (@bitSizeOf(usize) - 1);

        pub const ReadGuard = struct {
            lock_ptr: *Self,
            unlocked: bool,

            pub fn get(self: *const ReadGuard) Error!*const T {
                if (self.unlocked) return Error.InvalidHandle;
                return &self.lock_ptr.value;
            }

            pub fn unlock(self: *ReadGuard) void {
                if (self.unlocked) return;
                self.unlocked = true;
                _ = self.lock_ptr.state.fetchSub(1, .release);
            }
        };

        pub const WriteGuard = struct {
            lock_ptr: *Self,
            unlocked: bool,

            pub fn get(self: *const WriteGuard) Error!*const T {
                if (self.unlocked) return Error.InvalidHandle;
                return &self.lock_ptr.value;
            }

            pub fn getMut(self: *WriteGuard) Error!*T {
                if (self.unlocked) return Error.InvalidHandle;
                return &self.lock_ptr.value;
            }

            pub fn unlock(self: *WriteGuard) void {
                if (self.unlocked) return;
                self.unlocked = true;
                _ = self.lock_ptr.state.fetchAnd(~WRITER_BIT, .release);
            }
        };

        state: std.atomic.Value(usize) = std.atomic.Value(usize).init(0),
        value: T,

        pub fn init(value: T) Self {
            return .{ .value = value };
        }

        pub fn tryReadLock(self: *Self) ?ReadGuard {
            var cur = self.state.load(.monotonic);
            while (true) {
                if (cur & WRITER_BIT != 0) return null;
                if (self.state.cmpxchgWeak(cur, cur + 1, .acquire, .monotonic)) |next| {
                    cur = next;
                } else {
                    return .{ .lock_ptr = self, .unlocked = false };
                }
            }
        }

        pub fn readLock(self: *Self) ReadGuard {
            while (true) {
                if (self.tryReadLock()) |guard| return guard;
                std.atomic.spinLoopHint();
            }
        }

        pub fn tryWriteLock(self: *Self) ?WriteGuard {
            if (self.state.cmpxchgStrong(0, WRITER_BIT, .acquire, .monotonic) == null) {
                return .{ .lock_ptr = self, .unlocked = false };
            }
            return null;
        }

        pub fn writeLock(self: *Self) WriteGuard {
            while (true) {
                if (self.tryWriteLock()) |guard| return guard;
                std.atomic.spinLoopHint();
            }
        }
    };
}

/// Blocking mutex wrapper backed by Zig 0.17.1's std.Io.Mutex for long critical sections.
pub fn IoMutex(comptime T: type) type {
    return struct {
        const Self = @This();

        pub const Guard = struct {
            mutex: *Self,
            unlocked: bool,

            pub fn get(self: *const Guard) Error!*const T {
                if (self.unlocked) return Error.InvalidHandle;
                return &self.mutex.value;
            }

            pub fn getMut(self: *Guard) Error!*T {
                if (self.unlocked) return Error.InvalidHandle;
                return &self.mutex.value;
            }

            pub fn unlock(self: *Guard, io: std.Io) void {
                if (self.unlocked) return;
                self.unlocked = true;
                self.mutex.mu.unlock(io);
            }
        };

        mu: std.Io.Mutex = .init,
        value: T,

        pub fn init(value: T) Self {
            return .{ .value = value };
        }

        pub fn lock(self: *Self, io: std.Io) std.Io.Cancelable!Guard {
            try self.mu.lock(io);
            return .{ .mutex = self, .unlocked = false };
        }

        pub fn lockUncancelable(self: *Self, io: std.Io) Guard {
            self.mu.lockUncancelable(io);
            return .{ .mutex = self, .unlocked = false };
        }
    };
}

test "arc clone, read, release without leak" {
    var a1 = try Arc(i32).init(std.testing.allocator, 42);
    try std.testing.expectEqual(@as(usize, 1), a1.strongCount());

    var a2 = try a1.clone();
    try std.testing.expectEqual(@as(usize, 2), a1.strongCount());
    try std.testing.expectEqual(@as(i32, 42), (try a2.get()).*);

    a1.release();
    a1.release(); // idempotent
    try std.testing.expectError(Error.AlreadyDeinitialized, a1.get());
    try std.testing.expectEqual(@as(usize, 1), a2.strongCount());

    a2.release();
}

test "mutex lock guard protects value and unlock is idempotent" {
    var m = Mutex(i32).init(10);
    var g = m.lock();
    (try g.getMut()).* += 5;
    try std.testing.expectEqual(@as(i32, 15), (try g.get()).*);
    g.unlock();
    g.unlock(); // idempotent
    try std.testing.expectError(Error.InvalidHandle, g.get());
}

test "arc and mutex shared across threads" {
    const SharedMutex = Arc(Mutex(usize));
    var shared = try SharedMutex.init(std.testing.allocator, Mutex(usize).init(0));
    defer shared.release();

    const Worker = struct {
        fn run(arc: SharedMutex) void {
            var handle = arc;
            defer handle.release();
            const m = handle.get() catch return;
            var i: usize = 0;
            while (i < 1000) : (i += 1) {
                var g = @constCast(m).lock();
                defer g.unlock();
                const p = g.getMut() catch return;
                p.* += 1;
            }
        }
    };

    const t1 = try std.Thread.spawn(.{}, Worker.run, .{try shared.clone()});
    const t2 = try std.Thread.spawn(.{}, Worker.run, .{try shared.clone()});
    t1.join();
    t2.join();

    const m = try shared.get();
    var g = @constCast(m).lock();
    defer g.unlock();
    try std.testing.expectEqual(@as(usize, 2000), (try g.get()).*);
}

test "rwlock allows concurrent readers and exclusive writer" {
    var rw = RwLock(i32).init(10);
    var r1 = rw.tryReadLock().?;
    var r2 = rw.tryReadLock().?;
    try std.testing.expectEqual(@as(i32, 10), (try r1.get()).*);
    try std.testing.expectEqual(@as(i32, 10), (try r2.get()).*);
    try std.testing.expect(rw.tryWriteLock() == null);

    r1.unlock();
    r1.unlock(); // idempotent
    try std.testing.expectError(Error.InvalidHandle, r1.get());
    try std.testing.expect(rw.tryWriteLock() == null);
    r2.unlock();

    var w = rw.tryWriteLock().?;
    try std.testing.expect(rw.tryReadLock() == null);
    try std.testing.expect(rw.tryWriteLock() == null);
    (try w.getMut()).* = 99;
    w.unlock();
    w.unlock(); // idempotent
    try std.testing.expectError(Error.InvalidHandle, w.get());

    var r3 = rw.readLock();
    defer r3.unlock();
    try std.testing.expectEqual(@as(i32, 99), (try r3.get()).*);
}

test "shared arc rwlock across reader and writer threads" {
    const SharedRw = Shared(RwLock(usize));
    var shared = try SharedRw.init(std.testing.allocator, RwLock(usize).init(0));
    defer shared.release();

    const Writer = struct {
        fn run(arc: SharedRw) void {
            var h = arc;
            defer h.release();
            const rw = h.get() catch return;
            var i: usize = 0;
            while (i < 500) : (i += 1) {
                var w = @constCast(rw).writeLock();
                defer w.unlock();
                const p = w.getMut() catch return;
                p.* += 1;
            }
        }
    };

    const Reader = struct {
        fn run(arc: SharedRw) void {
            var h = arc;
            defer h.release();
            const rw = h.get() catch return;
            var i: usize = 0;
            while (i < 500) : (i += 1) {
                var r = @constCast(rw).readLock();
                defer r.unlock();
                _ = r.get() catch return;
            }
        }
    };

    const w1 = try std.Thread.spawn(.{}, Writer.run, .{try shared.clone()});
    const w2 = try std.Thread.spawn(.{}, Writer.run, .{try shared.clone()});
    const r1 = try std.Thread.spawn(.{}, Reader.run, .{try shared.clone()});
    const r2 = try std.Thread.spawn(.{}, Reader.run, .{try shared.clone()});
    w1.join();
    w2.join();
    r1.join();
    r2.join();

    const rw = try shared.get();
    var r = @constCast(rw).readLock();
    defer r.unlock();
    try std.testing.expectEqual(@as(usize, 1000), (try r.get()).*);
}

test "iomutex lock guard protects value and unlock is idempotent" {
    const io = std.testing.io;
    var m = IoMutex(i32).init(5);
    var g = m.lockUncancelable(io);
    (try g.getMut()).* += 7;
    try std.testing.expectEqual(@as(i32, 12), (try g.get()).*);
    g.unlock(io);
    g.unlock(io); // idempotent
    try std.testing.expectError(Error.InvalidHandle, g.get());
}
