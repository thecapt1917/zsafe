/// Error set returned by zsafe ownership, borrowing, lifetime, and container APIs.
pub const Error = error{
    AlreadyDeinitialized,
    InvalidHandle,
    BorrowExpired,
    MutableBorrowConflict,
    OwnershipTransferred,
    InvalidLifetime,
    IndexOutOfBounds,
};
