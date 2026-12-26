# zsafe LSP & Ecosystem Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver PRD Phase 7 and supporting repository polish: a minimal stdio LSP server (`zsafe-lsp`) publishing `zsafe-analyzer` diagnostics, runnable `examples/`, focused topic docs, a benchmark harness, and repo metadata files.

**Architecture:** `zsafe-lsp` is a small JSON-RPC 2.0 server over stdin/stdout that reuses `analyzer/src/rules.zig` (`analyzeSource`) to publish `textDocument/publishDiagnostics` on `didOpen` and `didSave`. Keep it strictly diagnostic-focused (no full AST completion engine).

**Tech Stack:** Zig `0.17.1` (zero external dependencies), `zsafe` + `zsafe-analyzer`.

**Spec:** `PRD.md` (v0.2.0 — FR-010 §8.10, §13, §14 Phase 7, §16.5, §18)

## Global Constraints

- Depends on `docs/plans/2026-12-26-zsafe-analyzer.md` (`analyzeSource`) being completed first.
- Zero external dependencies.
- Keep examples runnable via `zig build examples` and verified in CI.
- Docs must clearly separate compiler/type guarantees, runtime checks, static analysis heuristics, and unsafe boundaries.

## Review Focus

1. **Malformed JSON-RPC header / missing `Content-Length`:** LSP must ignore or return JSON-RPC error `-32700` without crashing.
2. **Shutdown sequence (`shutdown` then `exit`):** Must reply `null` to `shutdown` and exit `0` on `exit`.
3. **File URI with spaces or Windows drive letters (`file:///D:/...`):** Path decoding must convert cleanly before passing to `analyzeSource`.
4. **Examples stay in sync with API:** `zig build examples` must compile and pass with zero leaks.
5. **Benchmark output reproducibility:** Must print build optimize mode (`Debug`/`ReleaseSafe`/`ReleaseFast`) alongside raw Zig vs `zsafe` timings.

---

### Task 1: Minimal `zsafe-lsp` Stdio Server

**Files:**
- Create: `lsp/src/main.zig`
- Modify: `build.zig` (add `zsafe-lsp` exe target)

**Interfaces:**
- Consumes: `analyzeSource` from `analyzer/src/rules.zig`
- Produces: LSP binary handling `initialize`, `textDocument/didOpen`, `textDocument/didSave`, `shutdown`, and `exit`.

- [x] **Step 1: Write framing & URI-decoding tests in `lsp/src/main.zig`**
  Verify `Content-Length` framing round-trip and `file:///D:/DEV/Zig/zsafe/src/zsafe.zig` decoding.
- [x] **Step 2: Run test to confirm failure**
- [x] **Step 3: Implement minimal JSON-RPC loop invoking `analyzeSource` and emitting `textDocument/publishDiagnostics`**
- [x] **Step 4: Run `zig build test` and verify `zsafe-lsp` responds to `initialize` + `shutdown` + `exit`**
- [x] **Step 5: Commit**
  `git add lsp/src/main.zig build.zig && git commit -m add-minimal-zsafe-lsp`

---

### Task 2: Runnable `examples/` and Benchmark Harness

**Files:**
- Create: `examples/ownership.zig`
- Create: `examples/scope.zig`
- Create: `examples/safe_array.zig`
- Create: `examples/sync.zig`
- Create: `bench/main.zig`
- Modify: `build.zig` (add `examples` and `bench` steps)

- [x] **Step 1: Write the 4 concise runnable examples using `std.heap.GeneralPurposeAllocator` or `DebugAllocator`**
- [x] **Step 2: Write `bench/main.zig` comparing raw Zig pointer/ArrayList ops vs `Owned(T)` / `SafeArray(T)` and printing optimize mode + elapsed ns**
- [x] **Step 3: Run `zig build examples` and `zig build bench -Doptimize=ReleaseFast`** — Expected: PASS.
- [x] **Step 4: Commit**
  `git add examples bench build.zig && git commit -m add-examples-and-benchmarks`

---

### Task 3: Remaining PRD Documentation & Repo Metadata

**Files:**
- Create: `docs/ownership.md`
- Create: `docs/borrowing.md`
- Create: `docs/lifetime.md`
- Create: `docs/analyzer.md`
- Create: `CHANGELOG.md`
- Create: `CONTRIBUTING.md`
- Modify: `README.md` (link new docs + analyzer/LSP usage)
- Modify: `.github/workflows/ci.yml` (add `zig build examples`)

- [x] **Step 1: Write concise docs grounded in actual implemented APIs (no unimplemented promises)**
- [x] **Step 2: Update `README.md` and `.github/workflows/ci.yml`**
- [x] **Step 3: Run `zig build test --summary all && zig build examples`** — Expected: PASS.
- [x] **Step 4: Commit**
  `git add docs/ CHANGELOG.md CONTRIBUTING.md README.md .github/workflows/ci.yml && git commit -m add-topic-docs-and-repo-metadata`
