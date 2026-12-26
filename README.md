# zsafe

Memory-safety helpers, static analyzer, and minimal LSP for Zig `0.17.1`.

zsafe does **not** replace Zig's manual control and is **not** equivalent to Rust's borrow checker. See [docs/safety-model.md](docs/safety-model.md) for exact guarantees, unsafe boundaries, and limits.

## Requirements

- Zig `0.17.1`
- Zero external dependencies

## Quick Commands

```bash
zig build test --summary all       # Library, analyzer, and LSP tests
zig build examples                 # Run all examples
zig build bench -Doptimize=ReleaseFast  # Run micro-benchmark
zig build                          # Build zsafe-analyzer & zsafe-lsp
```

## Tooling

```bash
zig-out/bin/zsafe-analyzer src --format=text
zig-out/bin/zsafe-lsp              # JSON-RPC 2.0 over stdio
```

## API Overview

| Module | Types |
|--------|-------|
| `src/core/` | `Error`, `Owned(T)`, `Borrowed(T)`, `BorrowedMut(T)`, `Scope`, `ScopedRef(T)` |
| `src/containers/` | `SafeArray(T)`, `SafeString`, `SafeBuffer`, `SafeList(T)`, `SafeMap(K, V)` |
| `src/resource/` | `Resource(T, CleanupErr)` |
| `src/sync/` | `Arc(T)` / `Shared(T)`, `Mutex(T)`, `RwLock(T)`, `IoMutex(T)` |

## Documentation

- [Safety Model](docs/safety-model.md)
- [Ownership](docs/ownership.md)
- [Borrowing](docs/borrowing.md)
- [Lifetime & Scope](docs/lifetime.md)
- [Static Analyzer & LSP](docs/analyzer.md)
- [Changelog](CHANGELOG.md)
- [Contributing](CONTRIBUTING.md)
