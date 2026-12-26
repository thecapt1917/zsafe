# zsafe Safety Model

zsafe provides explicit ownership, borrowing, lifetime, and synchronization helpers for Zig `0.17.1`.
It is **not** equivalent to Rust's compile-time borrow checker and does not prevent every class of memory bug.

## Safety Levels

- **Level 0 — Raw Zig:** No guarantees from zsafe. Caller manages pointers, allocators, ownership, and lifetimes.
- **Level 1 — Safe API:** Explicit handles (`Owned`, `Borrowed`, `BorrowedMut`, `Scope`, `ScopedRef`, `SafeArray`, `Arc`, `Mutex`) that make ownership transfer, borrowing, and cleanup visible in code.
- **Level 2 — Runtime Validated:** Refcounted control blocks and generation tokens catch invalid usage with explicit `zsafe.Error` values instead of UB in negative tests (double `deinit`, use after `move`, borrow expiration after `deinit`, conflicting mutable borrows, out-of-bounds `SafeArray` access).
- **Level 3–4 — Static Analysis & LSP (Planned):** Not implemented yet.

## Allocator Contract

- zsafe assumes no global allocator.
- `Owned(T)`, `Scope`, `SafeArray(T)`, and `Arc(T)` store the `std.mem.Allocator` passed at `init` and use it when freeing internal metadata or backing storage.
- For heap-owning payloads `T`, pass a cleanup callback via `initWithDeinit`.

## Thread Safety Limits

- `Owned(T)`, `Borrowed(T)`, `BorrowedMut(T)`, `Scope`, `ScopedRef(T)`, and `SafeArray(T)` are **single-threaded only**. Do not share them across threads without external synchronization.
- `Arc(T)` synchronizes **reference counting (lifetime) only**, not mutation of `T`. Wrap mutable shared state in `Mutex(T)` (i.e., `Arc(Mutex(T))`).
- `Mutex(T)` currently uses a spinlock (`std.atomic.Mutex`) because Zig `0.17.1`'s `std.Io.Mutex` requires an `Io` context. Use `std.Io.Mutex` directly for long or blocking critical sections.

## Unsafe Boundary

Operations named `*Unsafe` bypass zsafe's lifetime or borrow tracking. Callers must uphold validity manually:

- `Owned(T).asRawUnsafe()` — returns `*const T` whose validity ends when the owner is deinited.
- `Owned(T).intoRawUnsafe()` — extracts `T` and invalidates the handle without running `deinit_fn`.
- `SafeArray(T).asRawSliceUnsafe()` — returns `[]const T` that may be invalidated by subsequent `append`, `set`, or `deinit`.

Any code using raw pointers, `@ptrCast`, `@alignCast`, pointer-integer casts, FFI/C, or inline assembly sits outside zsafe's guarantees.
