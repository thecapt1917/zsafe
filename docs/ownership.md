# Ownership Model

`Owned(T)` represents explicit single ownership of a value backed by a refcounted control block.

- Create with `Owned(T).init(allocator, value)` or `Owned(T).initWithDeinit(allocator, value, cleanup_fn)`.
- Transfer ownership explicitly with `move()`. The previous handle becomes invalid and returns `error.OwnershipTransferred`.
- Clean up with `deinit()`. Calling `deinit()` twice returns `error.AlreadyDeinitialized`.
- `move()` fails with `error.MutableBorrowConflict` if any borrow is active.
- Unsafe escapes (`asRawUnsafe()`, `intoRawUnsafe()`) bypass zsafe tracking.

`Resource(T, CleanupErr)` provides the same single-owner semantics for non-memory handles (files, sockets, external resources) without allocating a control block.
