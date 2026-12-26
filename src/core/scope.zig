const std = @import("std");
const Error = @import("error.zig").Error;

/// Shared single-threaded scope state keeping generation metadata alive until
/// the scope and all ScopedRef handles release.
/// shortcut: single-threaded only; keep synchronization explicit in sync/.
const ScopeState = struct {
    parent_allocator: std.mem.Allocator,
    arena: std.heap.ArenaAllocator,
    alive: bool,
    generation: u64,
    live_refs: usize,

    fn releaseHandle(self: *ScopeState) void {
        self.live_refs -= 1;
        if (self.live_refs == 0) {
            const allocator = self.parent_allocator;
            allocator.destroy(self);
        }
    }
};

/// Generation-validated reference to a value allocated inside a Scope.
/// Does not own the backing memory; caller must call release() when done.
pub fn ScopedRef(comptime T: type) type {
    return struct {
        const Self = @This();

        state: *ScopeState,
        ptr: *T,
        expected_gen: u64,
        released: bool,

        pub fn isValid(self: *const Self) bool {
            return !self.released and self.state.alive and self.state.generation == self.expected_gen;
        }

        pub fn get(self: *const Self) Error!*const T {
            if (self.released) return Error.InvalidHandle;
            if (!self.state.alive or self.state.generation != self.expected_gen) return Error.BorrowExpired;
            return self.ptr;
        }

        pub fn getMut(self: *Self) Error!*T {
            if (self.released) return Error.InvalidHandle;
            if (!self.state.alive or self.state.generation != self.expected_gen) return Error.BorrowExpired;
            return self.ptr;
        }

        /// Idempotent release. Frees ScopeState once the scope and all refs are gone.
        pub fn release(self: *Self) void {
            if (self.released) return;
            self.released = true;
            self.state.releaseHandle();
        }
    };
}

/// Arena-backed lifetime scope. All values created via create() are freed on deinit(),
/// invalidating outstanding ScopedRef handles so subsequent access returns error.BorrowExpired.
pub const Scope = struct {
    state: ?*ScopeState,

    pub fn init(allocator: std.mem.Allocator) std.mem.Allocator.Error!Scope {
        const state = try allocator.create(ScopeState);
        state.* = .{
            .parent_allocator = allocator,
            .arena = std.heap.ArenaAllocator.init(allocator),
            .alive = true,
            .generation = 0,
            .live_refs = 1,
        };
        return .{ .state = state };
    }

    pub fn isValid(self: *const Scope) bool {
        const state = self.state orelse return false;
        return state.alive;
    }

    /// Idempotent cleanup. Frees all arena allocations and expires outstanding ScopedRefs.
    pub fn deinit(self: *Scope) void {
        const state = self.state orelse return;
        self.state = null;
        if (!state.alive) return;
        state.alive = false;
        state.generation +%= 1;
        state.arena.deinit();
        state.releaseHandle();
    }

    /// Allocates T in this scope's arena and returns a generation-validated ScopedRef(T).
    pub fn create(self: *Scope, comptime T: type, value: T) (Error || std.mem.Allocator.Error)!ScopedRef(T) {
        const state = self.state orelse return Error.AlreadyDeinitialized;
        if (!state.alive) return Error.AlreadyDeinitialized;
        const ptr = try state.arena.allocator().create(T);
        ptr.* = value;
        state.live_refs += 1;
        return .{
            .state = state,
            .ptr = ptr,
            .expected_gen = state.generation,
            .released = false,
        };
    }
};

test "scope create and read/mutate" {
    const Point = struct { x: i32, y: i32 };
    var scope = try Scope.init(std.testing.allocator);
    defer scope.deinit();

    var ref = try scope.create(Point, .{ .x = 1, .y = 2 });
    defer ref.release();

    try std.testing.expect(scope.isValid());
    try std.testing.expect(ref.isValid());
    try std.testing.expectEqual(@as(i32, 1), (try ref.get()).x);
    (try ref.getMut()).y = 9;
    try std.testing.expectEqual(@as(i32, 9), (try ref.get()).y);
}

test "scoped ref after scope deinit returns BorrowExpired" {
    var scope = try Scope.init(std.testing.allocator);
    var ref = try scope.create(i32, 42);
    scope.deinit();

    try std.testing.expect(!scope.isValid());
    try std.testing.expect(!ref.isValid());
    try std.testing.expectError(Error.BorrowExpired, ref.get());
    try std.testing.expectError(Error.BorrowExpired, ref.getMut());
    ref.release();
}

test "scope double deinit is safe" {
    var scope = try Scope.init(std.testing.allocator);
    var ref = try scope.create(u64, 99);
    ref.release();
    scope.deinit();
    scope.deinit();
}

test "nested scopes independent lifetimes" {
    var outer = try Scope.init(std.testing.allocator);
    defer outer.deinit();
    var outer_ref = try outer.create(i32, 100);
    defer outer_ref.release();

    var inner = try Scope.init(std.testing.allocator);
    var inner_ref = try inner.create(i32, 200);
    inner.deinit();

    try std.testing.expect(!inner_ref.isValid());
    try std.testing.expectError(Error.BorrowExpired, inner_ref.get());
    inner_ref.release();

    try std.testing.expect(outer_ref.isValid());
    try std.testing.expectEqual(@as(i32, 100), (try outer_ref.get()).*);
}
