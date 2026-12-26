# Lifetime & Scope

`Scope` provides arena-backed lifetime management paired with generation-validated `ScopedRef(T)` handles.

- Initialize with `Scope.init(allocator)`.
- Allocate values with `scope.create(T, value)` returning `ScopedRef(T)`.
- Call `scope.deinit()` to free all arena allocations at once and increment the generation token.
- `scope.deinit()` is idempotent.
- Accessing a `ScopedRef(T)` after `scope.deinit()` returns `error.BorrowExpired` (no UAF). Call `ref.release()` to release the tiny metadata block.
- Nested scopes maintain independent lifetimes.
