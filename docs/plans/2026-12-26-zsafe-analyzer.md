# zsafe-analyzer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the `zsafe-analyzer` CLI MVP (PRD FR-009 / Phase 5) using Zig's public `std.zig.Ast` parser to emit stable, line-accurate diagnostics (`ZSAFE001`–`ZSAFE005`) without depending on unstable internal compiler AIR APIs.

**Architecture:** Source-level AST analyzer compiled as a standalone executable (`zig build analyzer`) inside `analyzer/`. A small rule engine walks each function body tracking simple local ownership state (`owned`, `moved`, `deinited`, `raw_escape`) and reports structured diagnostics in text or JSON format (for later LSP consumption).

**Tech Stack:** Zig `0.17.1` (`std.zig.Ast`, zero external dependencies), `std.testing`.

**Spec:** `PRD.md` (v0.2.0 — FR-009 §8.9, §12.4, §14 Phase 5, §16.4, §19.2)

## Global Constraints

- Use public `std.zig.Ast` only; no dependency on internal Zig compiler APIs (PRD §12.4 & §14).
- Stable diagnostic codes: `ZSAFE001` (possible use-after-free), `ZSAFE002` (possible double-free), `ZSAFE003` (missing cleanup / `deinit`), `ZSAFE004` (pointer/raw escape via `*Unsafe`), `ZSAFE005` (possible use after `move`).
- Every diagnostic includes: code, severity (`warning`/`error`), file path, 1-based line, reason, and suggestion.
- Document false positives/negatives explicitly; never claim full-program Zig soundness.

## Review Focus

1. **Syntax error in target `.zig` file:** Analyzer must emit a parse error message and exit non-zero without panicking.
2. **Valid `defer x.deinit()` pattern:** Must NOT emit `ZSAFE003` (false positive check).
3. **Sequential `x.deinit()` followed by `x.deinit()`:** Must emit `ZSAFE002`.
4. **Use of `x.get()` after `x.move()`:** Must emit `ZSAFE005`.
5. **Empty file or directory with no `.zig` files:** Must exit 0 with zero diagnostics.

---

### Task 1: Diagnostic Model & JSON/Text Formatter

**Files:**
- Create: `analyzer/src/diagnostic.zig`
- Modify: `build.zig` (register `analyzer-test` or include analyzer tests)

**Interfaces:**
- Produces:
  - `pub const Severity = enum { warning, @"error" };`
  - `pub const Code = enum { ZSAFE001, ZSAFE002, ZSAFE003, ZSAFE004, ZSAFE005 };`
  - `pub const Diagnostic = struct { code: Code, severity: Severity, file: []const u8, line: usize, reason: []const u8, suggestion: []const u8 };`
  - `pub fn formatText(d: Diagnostic, writer: anytype) !void`
  - `pub fn formatJson(d: Diagnostic, writer: anytype) !void`

- [x] **Step 1: Write unit tests for `formatText` and `formatJson` in `analyzer/src/diagnostic.zig`**
  Assert exact output contains `warning[ZSAFE001]`, file:line, reason, and valid JSON fields.
- [x] **Step 2: Run `zig test analyzer/src/diagnostic.zig` to confirm failure**
- [x] **Step 3: Implement `Diagnostic`, `formatText`, and `formatJson`**
- [x] **Step 4: Run `zig test analyzer/src/diagnostic.zig`** — Expected: PASS.
- [x] **Step 5: Commit**
  `git add analyzer/src/diagnostic.zig && git commit -m add-analyzer-diagnostic-model`

---

### Task 2: AST Rule Engine (`ZSAFE001`–`ZSAFE005`)

**Files:**
- Create: `analyzer/src/rules.zig`

**Interfaces:**
- Consumes: `Diagnostic`, `Code`, `Severity` from `analyzer/src/diagnostic.zig`
- Produces:
  - `pub fn analyzeSource(allocator: std.mem.Allocator, file: []const u8, source: [:0]const u8) ![]Diagnostic`

- [x] **Step 1: Write regression tests in `analyzer/src/rules.zig`**
  Inline Zig source snippets covering:
  - `ZSAFE001`: `x.deinit(); _ = x.get();` → emits `ZSAFE001`.
  - `ZSAFE002`: `x.deinit(); x.deinit();` → emits `ZSAFE002`.
  - `ZSAFE003`: `var x = try Owned(i32).init(a, 1);` with no `deinit` or `move` → emits `ZSAFE003`.
  - `ZSAFE003` negative: `defer x.deinit();` → zero diagnostics.
  - `ZSAFE004`: `x.asRawUnsafe()` / `x.intoRawUnsafe()` → emits `ZSAFE004` warning.
  - `ZSAFE005`: `const y = try x.move(); _ = x.get();` → emits `ZSAFE005`.
  - Syntax error input returns `error.ParseError` cleanly.
- [x] **Step 2: Run test to confirm failure**
- [x] **Step 3: Implement `analyzeSource` using `std.zig.Ast.parse` and token/node walking per function block**
- [x] **Step 4: Run test** — Expected: PASS with zero leaks.
- [x] **Step 5: Commit**
  `git add analyzer/src/rules.zig && git commit -m add-ast-analyzer-rules`

---

### Task 3: `zsafe-analyzer` CLI Executable & Build Wiring

**Files:**
- Create: `analyzer/src/main.zig`
- Modify: `build.zig` (add `zsafe-analyzer` exe + `run-analyzer` and `test` dependency)

**Interfaces:**
- Consumes: `analyzeSource` from `analyzer/src/rules.zig`, `formatText`/`formatJson` from `analyzer/src/diagnostic.zig`
- Produces: CLI accepting `<path>` and optional `--format=json|text` (default `text`), exiting `0` when clean, `1` when diagnostics found, `2` on usage/parse error.

- [x] **Step 1: Write `analyzer/src/main.zig` and wire executable + tests in `build.zig`**
- [x] **Step 2: Verify `zig build test --summary all` and run `zsafe-analyzer` against `src/`**
  Expected: exits 0 on clean code; reports `ZSAFE004` when pointed at a snippet calling `asRawUnsafe()`.
- [x] **Step 3: Commit**
  `git add analyzer/src/main.zig build.zig && git commit -m add-zsafe-analyzer-cli`
