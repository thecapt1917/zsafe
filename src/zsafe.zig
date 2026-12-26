const std = @import("std");

pub const Error = @import("core/error.zig").Error;
const owned_mod = @import("core/owned.zig");
const scope_mod = @import("core/scope.zig");
const safe_array_mod = @import("containers/safe_array.zig");
const sync_mod = @import("sync/sync.zig");

pub const Owned = owned_mod.Owned;
pub const Borrowed = owned_mod.Borrowed;
pub const BorrowedMut = owned_mod.BorrowedMut;
pub const Scope = scope_mod.Scope;
pub const ScopedRef = scope_mod.ScopedRef;
pub const SafeArray = safe_array_mod.SafeArray;
pub const Arc = sync_mod.Arc;
pub const Mutex = sync_mod.Mutex;

test {
    _ = owned_mod;
    _ = scope_mod;
    _ = safe_array_mod;
    _ = sync_mod;
}

test "error set is accessible" {
    const err: Error = Error.AlreadyDeinitialized;
    try std.testing.expectEqual(Error.AlreadyDeinitialized, err);
}
