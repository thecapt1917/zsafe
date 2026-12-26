# Borrowing Model

zsafe distinguishes immutable (`Borrowed(T)`) and exclusive mutable (`BorrowedMut(T)`) borrows:

- Multiple `Borrowed(T)` handles may coexist.
- `BorrowedMut(T)` is exclusive and conflicts with any active `Borrowed(T)` or `BorrowedMut(T)` (`error.MutableBorrowConflict`).
- Always call `release()` when done. `release()` is idempotent.
- If the owner is deinited while a borrow is alive, the borrow stays safe to inspect: `isValid()` returns `false`, `get()` returns `error.BorrowExpired`, and `release()` frees the remaining control block without UAF.

Containers (`SafeArray`, `SafeString`, `SafeBuffer`, `SafeList`, `SafeMap`) follow the same rule: mutations return `error.MutableBorrowConflict` while a slice or value borrow is active.
