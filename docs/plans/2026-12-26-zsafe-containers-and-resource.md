# zsafe Containers & Resource Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Complete PRD Phase 3 & Phase 4 by adding `SafeString`, `SafeBuffer`, `SafeList(T)`, `SafeMap(K, V)`, and `Resource(T)` matching the existing MVP ownership, borrow-tracking, and error conventions.

**Architecture:** Each container lives in its own focused file under `src/containers/` and follows the same explicit-allocator + `alive` + `readers` borrow-tracking pattern established in `src/containers/safe_array.zig`. `Resource(T)` lives in `src/resource/resource.zig` and wraps arbitrary non-memory handles with explicit `move()`, idempotent `deinit()`, and error-aware cleanup. All types are single-threaded and re-exported from `src/zsafe.zig`.

**Tech Stack:** Zig `0.17.1` (zero external dependencies), `std.testing`.

**Spec:** `PRD.md` (v0.2.0 — FR-005 §8.5, FR-007 §8.7, §14 Phase 3–4, §16, §18)

## Global Constraints

- Zig `0.17.1` only; zero external dependencies.
- Reuse `Error` from `src/core/error.zig` (`AlreadyDeinitialized`, `InvalidHandle`, `BorrowExpired`, `MutableBorrowConflict`, `OwnershipTransferred`, `IndexOutOfBounds`).
- No global allocator assumptions; every allocating type stores `std.mem.Allocator`.
- Unsafe escapes must end in `Unsafe` (e.g., `asRawSliceUnsafe`, `asRawUnsafe`).
- All negative tests must return explicit `Error` values, never trigger UB.
- Single-threaded only; document with `// shortcut: single-threaded only; synchronize via sync/`.

## Review Focus

1. **`SafeString` / `SafeBuffer` mutation while slice borrowed:** `appendSlice`/`clear` must return `error.MutableBorrowConflict` until `release()` is called.
2. **`SafeMap.remove` or `put` while value borrowed:** Must return `error.MutableBorrowConflict` so borrowed references are not invalidated by rehashing.
3. **`SafeList.pop` on empty list:** Must return `null` safely without underflow or UB.
4. **`Resource(T)` cleanup returning an error:** `deinit()` must still mark the resource closed (no double-close on retry) while propagating the cleanup error.
5. **`Resource(T).move()` after `deinit()` or double `move()`:** Must return `error.AlreadyDeinitialized` / `error.OwnershipTransferred`.

---

### Task 1: `SafeString` and `SafeBuffer`

**Files:**
- Create: `src/containers/safe_string.zig`
- Create: `src/containers/safe_buffer.zig`
- Modify: `src/zsafe.zig`

**Interfaces:**
- Consumes: `Error` from `src/core/error.zig`
- Produces:
  - `pub const SafeString`: `init(allocator)`, `deinit() Error!void`, `appendSlice([]const u8) (Error || Allocator.Error)!void`, `clear() Error!void`, `len() usize`, `borrowSlice() Error!SliceBorrow` (with `items() Error![]const u8`, `release() void`), `asRawSliceUnsafe() Error![]const u8`
  - `pub const SafeBuffer`: same API over `u8` plus `readAt(index: usize) Error!?u8` and `writeAt(index: usize, byte: u8) Error!void` (returns `error.IndexOutOfBounds` if out of range)

- [x] **Step 1: Write unit & negative tests in `src/containers/safe_string.zig` and `src/containers/safe_buffer.zig`**
  Test append/clear/len/deinit, double `deinit` (`AlreadyDeinitialized`), `appendSlice`/`clear` blocked while slice borrowed (`MutableBorrowConflict`), `SafeBuffer` bounds checks (`readAt` → `null`, `writeAt` → `IndexOutOfBounds`), and idempotent `release()`.
- [x] **Step 2: Run `zig build test` to confirm failure**
  Run: `zig build test` — Expected: FAIL (files not wired/implemented).
- [x] **Step 3: Implement `SafeString` and `SafeBuffer` wrapping `std.ArrayList(u8)` and re-export from `src/zsafe.zig`**
- [x] **Step 4: Run `zig build test --summary all`**
  Expected: PASS with zero leaks.
- [x] **Step 5: Commit**
  `git add src/containers/safe_string.zig src/containers/safe_buffer.zig src/zsafe.zig && git commit -m add-safestring-and-safebuffer`

---

### Task 2: `SafeList(T)`

**Files:**
- Create: `src/containers/safe_list.zig`
- Modify: `src/zsafe.zig`

**Interfaces:**
- Consumes: `Error` from `src/core/error.zig`
- Produces:
  - `pub fn SafeList(comptime T: type) type`: `init(allocator)`, `deinit() Error!void`, `push(item: T) (Error || Allocator.Error)!void`, `pop() Error!?T`, `get(index: usize) Error!?T`, `len() usize`, `isEmpty() bool`, `borrowSlice() Error!SliceBorrow`

- [x] **Step 1: Write unit & negative tests in `src/containers/safe_list.zig`**
  Test `push`/`pop` LIFO order, `pop` on empty returns `null`, `get` bounds check returns `null`, double `deinit`, and `push`/`pop` blocked during active `borrowSlice`.
- [x] **Step 2: Run `zig build test` to confirm failure**
- [x] **Step 3: Implement `SafeList(T)` over `std.ArrayList(T)` and re-export from `src/zsafe.zig`**
- [x] **Step 4: Run `zig build test --summary all`**
  Expected: PASS with zero leaks.
- [x] **Step 5: Commit**
  `git add src/containers/safe_list.zig src/zsafe.zig && git commit -m add-safelist`

---

### Task 3: `SafeMap(K, V)`

**Files:**
- Create: `src/containers/safe_map.zig`
- Modify: `src/zsafe.zig`

**Interfaces:**
- Consumes: `Error` from `src/core/error.zig`
- Produces:
  - `pub fn SafeMap(comptime K: type, comptime V: type) type` backed by `std.AutoHashMapUnmanaged(K, V)`:
    - `init(allocator) Self`
    - `deinit() Error!void`
    - `put(key: K, value: V) (Error || Allocator.Error)!void` (blocks while `readers > 0`)
    - `get(key: K) Error!?V`
    - `remove(key: K) Error!bool` (blocks while `readers > 0`)
    - `contains(key: K) Error!bool`
    - `count() usize`
    - `borrowValue(key: K) Error!?ValueBorrow` (increments `readers`; returns `error.InvalidHandle` after `release()`)

- [x] **Step 1: Write unit & negative tests in `src/containers/safe_map.zig`**
  Test `put`/`get`/`remove`/`contains`/`count`, double `deinit`, and `put`/`remove` returning `error.MutableBorrowConflict` while `ValueBorrow` is active (then succeeding after `release()`).
- [x] **Step 2: Run `zig build test` to confirm failure**
- [x] **Step 3: Implement `SafeMap(K, V)` and re-export from `src/zsafe.zig`**
- [x] **Step 4: Run `zig build test --summary all`**
  Expected: PASS with zero leaks.
- [x] **Step 5: Commit**
  `git add src/containers/safe_map.zig src/zsafe.zig && git commit -m add-safemap`

---

### Task 4: `Resource(T)` for Non-Memory Cleanup

**Files:**
- Create: `src/resource/resource.zig`
- Modify: `src/zsafe.zig`

**Interfaces:**
- Consumes: `Error` from `src/core/error.zig`
- Produces:
  - `pub fn Resource(comptime T: type, comptime CleanupErr: type) type`:
    - `init(value: T, cleanup_fn: *const fn (*T) CleanupErr!void) Self`
    - `deinit() (Error || CleanupErr)!void` (marks `closed = true` before invoking `cleanup_fn` so repeated calls return `error.AlreadyDeinitialized`)
    - `move() Error!Self` (invalidates source with `moved_out = true`)
    - `get() Error!*const T`
    - `getMut() Error!*T`
    - `isValid() bool`
    - `asRawUnsafe() Error!*const T`

- [x] **Step 1: Write unit & negative tests in `src/resource/resource.zig`**
  Test normal cleanup runs exactly once, double `deinit()` returns `error.AlreadyDeinitialized`, failing cleanup propagates `CleanupErr` and still marks closed (no retry double-close), `move()` transfers ownership and invalidates old handle (`OwnershipTransferred`).
- [x] **Step 2: Run `zig build test` to confirm failure**
- [x] **Step 3: Implement `Resource(T, CleanupErr)` and re-export from `src/zsafe.zig`**
- [x] **Step 4: Run `zig build test --summary all`**
  Expected: PASS with zero leaks.
- [x] **Step 5: Commit**
  `git add src/resource/resource.zig src/zsafe.zig && git commit -m add-resource-wrapper`
