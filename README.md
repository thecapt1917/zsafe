# zsafe

Memory-safety helpers for Zig `0.17.1`: explicit ownership, runtime-validated borrowing, lifetime scopes, bounds-checked arrays, and basic thread-safe wrappers (`Arc` / `Mutex`).

zsafe does **not** replace Zig's manual control and is **not** equivalent to Rust's borrow checker. See [docs/safety-model.md](docs/safety-model.md) for exact guarantees, unsafe boundaries, and limits.

## Requirements

- Zig `0.17.1`
- Zero external dependencies

## Quick Test

```bash
zig build test --summary all
```

## Minimal Example

```zig
const std = @import("std");
const zsafe = @import("zsafe");

pub fn main() !void {
    const alloc = std.heap.page_allocator;

    // Explicit ownership + runtime borrow checks (single-threaded)
    var owner = try zsafe.Owned(i32).init(alloc, 42);
    defer owner.deinit() catch {};

    var b = try owner.borrow();
    defer b.release();
    const val = (try b.get()).*;
    _ = val;

    // Generation-validated lifetime scope
    var scope = try zsafe.Scope.init(alloc);
    defer scope.deinit();
    var sref = try scope.create(u32, 7);
    defer sref.release();

    // Bounds-checked dynamic array with borrow tracking
    var arr = zsafe.SafeArray(u32).init(alloc);
    defer arr.deinit() catch {};
    try arr.append(10);

    // Cross-thread shared mutable state
    var shared = try zsafe.Arc(zsafe.Mutex(usize)).init(alloc, zsafe.Mutex(usize).init(0));
    defer shared.release();
}
```

## MVP API

| Type | Module | Scope |
|------|--------|-------|
| `Error` | `src/core/error.zig` | Shared error set |
| `Owned(T)` | `src/core/owned.zig` | Single-threaded explicit owner |
| `Borrowed(T)` / `BorrowedMut(T)` | `src/core/borrowed.zig` | Runtime-validated borrows |
| `Scope` / `ScopedRef(T)` | `src/core/scope.zig` | Arena scope + generation token |
| `SafeArray(T)` | `src/containers/safe_array.zig` | Bounds-checked array + slice borrow |
| `Arc(T)` / `Mutex(T)` | `src/sync/sync.zig` | Atomic refcount + spinlock mutex |
