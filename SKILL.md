---
name: zsafe
description: Write safer Zig 0.17.1 code using zsafe explicit ownership, borrowing, lifetime scopes, generational pools, safe containers, sync primitives, and zsafe-analyzer diagnostics.
---

# zsafe Skill for AI Agents

Use this skill when writing, reviewing, or refactoring Zig `0.17.1` code that imports `zsafe`.

## Core Principles

1. **No false guarantees:** zsafe is **not** Rust's borrow checker. Never claim compile-time lifetime safety from zsafe alone.
2. **Explicit ownership & cleanup:** Always pair `.init(...)` with `defer x.deinit() catch {};` (or return ownership with `return x;` / transfer with `x.move()`).
3. **Always release borrows:** Always pair `.borrow()`, `.borrowMut()`, `.borrowSlice()`, or `.borrowValue()` with `defer b.release();`. `release()` is idempotent.
4. **Visible unsafe boundaries:** Only use `*Unsafe` methods (`asRawUnsafe`, `intoRawUnsafe`, `asRawSliceUnsafe`) when required, and document caller lifetime responsibilities right next to the call.
5. **Explicit allocator contract:** Pass the owning `std.mem.Allocator` at `init`. For heap-owning payloads `T`, use `Owned(T).initWithDeinit` or `Arc(T).initWithDeinit`.

## Quick Type Selection

| Need | Use | Thread-Safe? |
|---|---|---|
| Single heap-tracked owner | `zsafe.Owned(T)` | No |
| Temporary read / write access | `owner.borrow()` / `owner.borrowMut()` | No |
| Arena-scoped lifetime | `zsafe.Scope` + `ScopedRef(T)` | No |
| Non-memory handle (file/socket) | `zsafe.Resource(T, CleanupErr)` | No |
| Dynamic array / string / buffer | `SafeArray(T)` / `SafeString` / `SafeBuffer` | No |
| LIFO list / hash map | `SafeList(T)` / `SafeMap(K, V)` | No |
| Generational handle pool (slotmap) | `zsafe.Pool(T)` | No |
| Shared atomic lifetime | `zsafe.Arc(T)` (alias `zsafe.Shared(T)`) | Refcount only |
| Short critical section lock | `zsafe.Mutex(T)` / `zsafe.RwLock(T)` | Yes (spinlock/atomic) |
| Blocking / long critical section | `zsafe.IoMutex(T)` (needs `std.Io`) | Yes |
| Bounded cross-thread queue | `zsafe.Channel(T)` | Yes (spinlock ring buffer) |

> **Important:** `Arc(T)` synchronizes refcount lifetime **only**. For mutable shared state across threads, wrap `T` inside `Arc(Mutex(T))`, `Arc(RwLock(T))`, or `Arc(IoMutex(T))`.

## Error Handling

Expect explicit `zsafe.Error` returns instead of silent UB:
- `AlreadyDeinitialized` — double `deinit()` or use after `deinit()` / closed `Channel`
- `OwnershipTransferred` — use after `move()`
- `BorrowExpired` — borrow used after owner/`Scope` ended
- `MutableBorrowConflict` — mutation, `move()`, or `borrowMut()` while a borrow is active
- `InvalidHandle` — stale `Pool.Handle`, released borrow/guard, or zero `Channel` capacity
- `IndexOutOfBounds` — out-of-range `SafeArray.set` / `SafeBuffer.writeAt`

## Verification Workflow

After editing Zig code, run:

```bash
zig build test --summary all
zig-out/bin/zsafe-analyzer src --format=text
```

Treat these analyzer warnings as actionable:
- `ZSAFE001` — possible use-after-free (access after `deinit()`)
- `ZSAFE002` — possible double-free (`deinit()` called twice)
- `ZSAFE003` — missing cleanup (`deinit()`, `defer deinit()`, `move()`, or `return`)
- `ZSAFE004` — unsafe escape (`*Unsafe`)
- `ZSAFE005` — possible use after `move()`
- `ZSAFE006` — missing borrow `release()`
