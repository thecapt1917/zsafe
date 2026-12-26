const Error = @import("error.zig").Error;
const ControlBlock = @import("owned.zig").ControlBlock;

/// Immutable borrowed handle tied to an Owned(T) control block.
/// Does not own or free the value; caller must call release() when done.
pub fn Borrowed(comptime T: type) type {
    return struct {
        const Self = @This();

        block: *ControlBlock(T),
        expected_gen: u64,
        released: bool,

        pub fn isValid(self: *const Self) bool {
            return !self.released and self.block.alive and self.block.generation == self.expected_gen;
        }

        pub fn get(self: *const Self) Error!*const T {
            if (self.released) return Error.InvalidHandle;
            if (!self.block.alive or self.block.generation != self.expected_gen) return Error.BorrowExpired;
            return &self.block.value;
        }

        /// Idempotent release. Frees the control block once the owner and all borrows are gone.
        pub fn release(self: *Self) void {
            if (self.released) return;
            self.released = true;
            if (self.block.readers > 0) self.block.readers -= 1;
            self.block.releaseHandle();
        }
    };
}

/// Exclusive mutable borrowed handle tied to an Owned(T) control block.
/// Does not own or free the value; caller must call release() when done.
pub fn BorrowedMut(comptime T: type) type {
    return struct {
        const Self = @This();

        block: *ControlBlock(T),
        expected_gen: u64,
        released: bool,

        pub fn isValid(self: *const Self) bool {
            return !self.released and self.block.alive and self.block.generation == self.expected_gen;
        }

        pub fn get(self: *Self) Error!*T {
            if (self.released) return Error.InvalidHandle;
            if (!self.block.alive or self.block.generation != self.expected_gen) return Error.BorrowExpired;
            return &self.block.value;
        }

        /// Idempotent release. Frees the control block once the owner and all borrows are gone.
        pub fn release(self: *Self) void {
            if (self.released) return;
            self.released = true;
            self.block.writer = false;
            self.block.releaseHandle();
        }
    };
}
