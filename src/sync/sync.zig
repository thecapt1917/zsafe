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
    const Shared = Arc(Mutex(usize));
    var shared = try Shared.init(std.testing.allocator, Mutex(usize).init(0));
    defer shared.release();

    const Worker = struct {
        fn run(arc: Shared) void {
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
