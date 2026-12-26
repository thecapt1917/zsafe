const std = @import("std");

pub const Error = @import("core/error.zig").Error;
const owned_mod = @import("core/owned.zig");
const scope_mod = @import("core/scope.zig");
const safe_array_mod = @import("containers/safe_array.zig");
const safe_string_mod = @import("containers/safe_string.zig");
const safe_buffer_mod = @import("containers/safe_buffer.zig");
const safe_list_mod = @import("containers/safe_list.zig");
const safe_map_mod = @import("containers/safe_map.zig");
const pool_mod = @import("containers/pool.zig");
const resource_mod = @import("resource/resource.zig");
const sync_mod = @import("sync/sync.zig");
const channel_mod = @import("sync/channel.zig");

pub const Owned = owned_mod.Owned;
pub const Borrowed = owned_mod.Borrowed;
pub const BorrowedMut = owned_mod.BorrowedMut;
pub const Scope = scope_mod.Scope;
pub const ScopedRef = scope_mod.ScopedRef;
pub const SafeArray = safe_array_mod.SafeArray;
pub const SafeString = safe_string_mod.SafeString;
pub const SafeBuffer = safe_buffer_mod.SafeBuffer;
pub const SafeList = safe_list_mod.SafeList;
pub const SafeMap = safe_map_mod.SafeMap;
pub const Pool = pool_mod.Pool;
pub const Resource = resource_mod.Resource;
pub const Arc = sync_mod.Arc;
pub const Shared = sync_mod.Shared;
pub const Mutex = sync_mod.Mutex;
pub const RwLock = sync_mod.RwLock;
pub const IoMutex = sync_mod.IoMutex;
pub const Channel = channel_mod.Channel;

test {
    _ = owned_mod;
    _ = scope_mod;
    _ = safe_array_mod;
    _ = safe_string_mod;
    _ = safe_buffer_mod;
    _ = safe_list_mod;
    _ = safe_map_mod;
    _ = pool_mod;
    _ = resource_mod;
    _ = sync_mod;
    _ = channel_mod;
}

test "error set is accessible" {
    const err: Error = Error.AlreadyDeinitialized;
    try std.testing.expectEqual(Error.AlreadyDeinitialized, err);
}
