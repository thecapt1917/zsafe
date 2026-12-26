# zsafe Sync Completion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Complete PRD §11 / Phase 6 concurrency primitives by adding `RwLock(T)`, `Shared(T)` alias/wrapper, and an `Io`-backed blocking mutex (`IoMutex(T)`) alongside the existing `Arc(T)` and spinlock `Mutex(T)`.

**Architecture:** All synchronization types stay in `src/sync/` with zero hidden allocations and explicit guard types (`ReadGuard`, `WriteGuard`, `Guard`) whose `unlock()` is idempotent. `RwLock(T)` uses an atomic state word (no `std.Io` required) suitable for short critical sections; `IoMutex(T)` wraps Zig `0.17.1`'s `std.Io.Mutex` for blocking/long critical sections.

**Tech Stack:** Zig `0.17.1` (`std.atomic`, `std.Io.Mutex`, `std.Thread`), `std.testing`.

**Spec:** `PRD.md` (v0.2.0 — §11 Concurrency Safety, §14 Phase 6, §16)

## Global Constraints

- Never claim `Arc(T)` makes mutation of `T` thread-safe; document explicitly that mutable sharing requires `Mutex(T)`, `IoMutex(T)`, or `RwLock(T)`.
- Every atomic operation must use explicit memory ordering (`.acquire`, `.release`, `.acq_rel`, `.monotonic`).
- Every guard `unlock()` must be idempotent and invalidate subsequent `get()`/`getMut()` calls with `error.InvalidHandle`.

## Review Focus

1. **Multiple concurrent `RwLock` readers:** Multiple `readLock()` calls must succeed simultaneously without blocking each other.
2. **`RwLock` writer exclusivity:** `tryWriteLock()` must return `null` while any reader or writer holds the lock; `writeLock()` must wait until all readers exit.
3. **Double `unlock()` on `ReadGuard` / `WriteGuard` / `IoMutex.Guard`:** Must be a safe no-op without corrupting lock state.
4. **`Shared(T)` consistency with `Arc(T)`:** `Shared(T)` must alias `Arc(T)` so no duplicate refcount implementation exists.
5. **Cross-thread stress test on `Arc(RwLock(usize))`:** Zero lost increments under concurrent readers + writers.

---

### Task 1: `RwLock(T)` and `Shared(T)`

**Files:**
- Modify: `src/sync/sync.zig`
- Modify: `src/zsafe.zig` (re-export `RwLock`, `Shared`)

**Interfaces:**
- Consumes: `Error` from `src/core/error.zig`, `Arc` from `src/sync/sync.zig`
- Produces:
  - `pub const Shared = Arc;`
  - `pub fn RwLock(comptime T: type) type`:
    - `init(value: T) Self`
    - `readLock() ReadGuard` (`get() Error!*const T`, `unlock() void`)
    - `tryReadLock() ?ReadGuard`
    - `writeLock() WriteGuard` (`get() Error!*const T`, `getMut() Error!*T`, `unlock() void`)
    - `tryWriteLock() ?WriteGuard`

- [x] **Step 1: Write unit & multi-threaded tests in `src/sync/sync.zig`**
  Test multiple concurrent readers via `tryReadLock()`, `tryWriteLock()` returns `null` while reader held, `tryReadLock()` returns `null` while writer held, idempotent `unlock()` returning `error.InvalidHandle` on subsequent `get()`, and 2-writer + 2-reader thread test on `Arc(RwLock(usize))` verifying exact total.
- [x] **Step 2: Run `zig build test` to confirm failure**
- [x] **Step 3: Implement `RwLock(T)` using an `std.atomic.Value(usize)` state (`WRITER_BIT = 1 << (@bitSizeOf(usize) - 1)`, lower bits = reader count) with explicit `.acquire`/`.release`/`.acq_rel` ordering, plus `pub const Shared = Arc;`**
- [x] **Step 4: Run `zig build test --summary all`**
  Expected: PASS with zero leaks.
- [x] **Step 5: Commit**
  `git add src/sync/sync.zig src/zsafe.zig && git commit -m add-rwlock-and-shared-alias`

---

### Task 2: `IoMutex(T)` Wrapper for Zig `0.17.1` `std.Io.Mutex`

**Files:**
- Modify: `src/sync/sync.zig`
- Modify: `src/zsafe.zig` (re-export `IoMutex`)

**Interfaces:**
- Consumes: `Error` from `src/core/error.zig`, `std.Io`
- Produces:
  - `pub fn IoMutex(comptime T: type) type`:
    - `init(value: T) Self`
    - `lock(io: std.Io) std.Io.Cancelable!Guard`
    - `lockUncancelable(io: std.Io) Guard`
    - `Guard`: `get() Error!*const T`, `getMut() Error!*T`, `unlock(io: std.Io) void` (idempotent)

- [x] **Step 1: Write unit test in `src/sync/sync.zig`**
  Use `std.testing.io` (or `std.Io.Threaded.init`) to test `lockUncancelable`, mutate via `getMut()`, double `unlock()`, and post-unlock `error.InvalidHandle`.
- [x] **Step 2: Run `zig build test` to confirm failure**
- [x] **Step 3: Implement `IoMutex(T)` and re-export from `src/zsafe.zig`**
- [x] **Step 4: Run `zig build test --summary all`**
  Expected: PASS with zero leaks.
- [x] **Step 5: Commit**
  `git add src/sync/sync.zig src/zsafe.zig && git commit -m add-iomutex-wrapper`
