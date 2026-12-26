# zsafe Pool & Channel Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add `Pool(T)` (generational handle pool / slotmap) and `Channel(T)` (bounded thread-safe message passing) to complete the PRD v0.3.0 additions in §8.5 and §11.

**Architecture:** `Pool(T)` lives in `src/containers/pool.zig` using a dense slot array (`value: ?T`, `generation: u64`, `alive: bool`) plus a free-list of reusable slot indices so stale handles fail cleanly with `error.InvalidHandle` / `error.BorrowExpired` after `remove()` and slot reuse. `Channel(T)` lives in `src/sync/channel.zig` as a bounded ring buffer guarded by `std.atomic.Mutex` (no `std.Io` context required, matching `Mutex(T)`), with explicit `trySend`/`tryRecv` and spinning `send`/`recv`. Both are re-exported from `src/zsafe.zig`.

**Tech Stack:** Zig `0.17.1` (zero external dependencies), `std.testing`, `std.Thread`.

**Spec:** `PRD.md` (v0.3.0 — local git-ignored, FR-005 §8.5 `Pool(T)` and §11 `Channel(T)`)

## Global Constraints

- Zig `0.17.1` only; zero external dependencies.
- Reuse `Error` from `src/core/error.zig` (`AlreadyDeinitialized`, `InvalidHandle`, `BorrowExpired`).
- Explicit allocator contract: both `Pool(T)` and `Channel(T)` store the `std.mem.Allocator` passed to `init`.
- All negative tests must return explicit `Error` values (or `null`/`false`), never trigger UB.
- `Pool(T)` is single-threaded (`// shortcut: single-threaded only; synchronize via sync/`).
- `Channel(T)` uses `std.atomic.Mutex` spinlock (`// shortcut: spinlock ring buffer; use std.Io.Condition/Mutex for blocking waits`).

## Review Focus

1. **Stale `Pool.Handle` after slot reuse:** Removing slot 0 and inserting a new value must reuse slot 0 with an incremented generation so the old handle returns `error.InvalidHandle` instead of reading the new item.
2. **Double `remove()` on the same `Pool.Handle`:** Second call must return `error.InvalidHandle` without corrupting the free-list.
3. **Double `deinit()` on `Pool(T)` or `Channel(T)`:** Must return `error.AlreadyDeinitialized`, never double-free.
4. **Full `Channel(T)` `trySend` and empty `tryRecv`:** `trySend` must return `false` when full; `tryRecv` must return `null` when empty.
5. **Cross-thread producer/consumer on `Arc(Channel(usize))`:** Exact sum of all sent items received with zero lost messages and zero memory leaks.

---

### Task 1: `Pool(T)` Generational Handle Pool

**Files:**
- Create: `src/containers/pool.zig`
- Modify: `src/zsafe.zig` (re-export `Pool`)

**Interfaces:**
- Consumes: `Error` from `src/core/error.zig`
- Produces:
  - `pub fn Pool(comptime T: type) type`:
    - `pub const Handle = struct { index: usize, generation: u64 };`
    - `init(allocator: std.mem.Allocator) Self`
    - `deinit() Error!void`
    - `insert(value: T) (Error || std.mem.Allocator.Error)!Handle`
    - `get(handle: Handle) Error!*const T`
    - `getMut(handle: Handle) Error!*T`
    - `remove(handle: Handle) Error!T`
    - `isValid(handle: Handle) bool`
    - `len() usize`

- [x] **Step 1: Write unit & negative tests in `src/containers/pool.zig`**
  Test `insert`/`get`/`getMut`/`remove`/`len`, stale handle returns `error.InvalidHandle` after `remove()` **and** after slot reuse, double `remove()` returns `error.InvalidHandle`, double `deinit()` returns `error.AlreadyDeinitialized`, and zero leak on `std.testing.allocator`.
- [x] **Step 2: Run `zig build test` to confirm failure**
- [x] **Step 3: Implement `Pool(T)` using `std.ArrayList(Slot)` + `std.ArrayList(usize)` free-list and re-export from `src/zsafe.zig`**
- [x] **Step 4: Run `zig build test --summary all`**
  Expected: PASS with zero leaks.
- [x] **Step 5: Commit**
  `git add src/containers/pool.zig src/zsafe.zig && git commit -m add-generational-pool`

---

### Task 2: `Channel(T)` Bounded Thread-Safe Message Passing

**Files:**
- Create: `src/sync/channel.zig`
- Modify: `src/zsafe.zig` (re-export `Channel`)

**Interfaces:**
- Consumes: `Error` from `src/core/error.zig`
- Produces:
  - `pub fn Channel(comptime T: type) type`:
    - `init(allocator: std.mem.Allocator, capacity: usize) std.mem.Allocator.Error!Self` (requires `capacity > 0`, returns `error.OutOfMemory`? No: add assertion or return `Error` — validate `capacity > 0` returning `Error.InvalidHandle` if zero)
    - `deinit() Error!void`
    - `trySend(item: T) Error!bool` (returns `false` when full)
    - `tryRecv() Error!?T` (returns `null` when empty)
    - `send(item: T) Error!void` (spins until space available or closed)
    - `recv() Error!T` (spins until item available or returns `error.AlreadyDeinitialized` if closed & empty)
    - `close() void`
    - `len() usize`

- [x] **Step 1: Write unit & multi-threaded tests in `src/sync/channel.zig`**
  Test FIFO order, `trySend` returns `false` when full, `tryRecv` returns `null` when empty, double `deinit()` returns `error.AlreadyDeinitialized`, `close()` wakes/errors empty `recv()`, and 2-producer / 1-consumer thread test over `Arc(Channel(usize))` verifying exact total with zero leaks.
- [x] **Step 2: Run `zig build test` to confirm failure**
- [x] **Step 3: Implement `Channel(T)` ring buffer with `std.atomic.Mutex` and re-export from `src/zsafe.zig`**
- [x] **Step 4: Run `zig build test --summary all`**
  Expected: PASS with zero leaks.
- [x] **Step 5: Commit**
  `git add src/sync/channel.zig src/zsafe.zig && git commit -m add-bounded-channel`

---

### Task 3: Register `Pool` in Analyzer & Update Docs

**Files:**
- Modify: `analyzer/src/rules.zig` (add `"Pool"` and `"Channel"` to `isTrackedTypeName`)
- Modify: `README.md` (add `Pool(T)` and `Channel(T)` to API table)

- [x] **Step 1: Add `"Pool"` and `"Channel"` to `isTrackedTypeName` in `analyzer/src/rules.zig` and add a quick unit test verifying `ZSAFE003` fires for un-deinited `Pool`**
- [x] **Step 2: Update API overview table in `README.md`**
- [x] **Step 3: Run `zig build test --summary all && zig build`**
  Expected: PASS with zero leaks.
- [x] **Step 4: Commit**
  `git add analyzer/src/rules.zig README.md && git commit -m track-pool-and-channel-in-analyzer-and-readme`
