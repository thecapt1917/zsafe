# Changelog

## Unreleased

### Added
- Core: `Error`, `Owned(T)`, `Borrowed(T)`, `BorrowedMut(T)`, `Scope`, `ScopedRef(T)`
- Containers: `SafeArray(T)`, `SafeString`, `SafeBuffer`, `SafeList(T)`, `SafeMap(K, V)`
- Resource: `Resource(T, CleanupErr)`
- Sync: `Arc(T)` / `Shared(T)`, `Mutex(T)`, `RwLock(T)`, `IoMutex(T)`
- Tooling: `zsafe-analyzer` CLI (`ZSAFE001`–`ZSAFE005`, text/JSON), minimal `zsafe-lsp` stdio server
- Docs, runnable `examples/`, micro-benchmark `bench/`, and GitHub Actions CI for Zig `0.17.1`
