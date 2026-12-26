const std = @import("std");

pub const Error = @import("core/error.zig").Error;
const owned_mod = @import("core/owned.zig");
pub const Owned = owned_mod.Owned;
pub const Borrowed = owned_mod.Borrowed;
pub const BorrowedMut = owned_mod.BorrowedMut;

test {
    _ = owned_mod;
}

test "error set is accessible" {
    const err: Error = Error.AlreadyDeinitialized;
    try std.testing.expectEqual(Error.AlreadyDeinitialized, err);
}
