const std = @import("std");

pub const Error = @import("core/error.zig").Error;

test "error set is accessible" {
    const err: Error = Error.AlreadyDeinitialized;
    try std.testing.expectEqual(Error.AlreadyDeinitialized, err);
}
