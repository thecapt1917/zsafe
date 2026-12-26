# Static Analyzer & LSP

`zsafe-analyzer` is a conservative source-level static analyzer built on Zig `0.17.1`'s public `std.zig.Ast` parser (no dependency on unstable internal compiler AIR APIs).

## Usage

```bash
zig build
zig-out/bin/zsafe-analyzer <file-or-dir> [--format=text|json]
```

Exit codes: `0` (clean), `1` (diagnostics found), `2` (usage or parse error).

## Diagnostic Codes

| Code | Meaning |
|------|---------|
| `ZSAFE001` | Possible use-after-free (access after `deinit()`) |
| `ZSAFE002` | Possible double-free (`deinit()` called more than once) |
| `ZSAFE003` | Possible missing cleanup (no `deinit()`, `defer deinit()`, or `move()`) |
| `ZSAFE004` | Unsafe escape (`*Unsafe` method call) |
| `ZSAFE005` | Possible use after `move()` |
| `ZSAFE006` | Possible missing borrow `release()` |

## Limitations

The current rule engine performs an intraprocedural token-order scan per function block. It does not model control-flow branches, pointer aliasing, or cross-function ownership transfers.

## LSP

`zig-out/bin/zsafe-lsp` exposes `zsafe-analyzer` diagnostics over stdio JSON-RPC 2.0 (`initialize`, `textDocument/didOpen`, `textDocument/didChange`, `textDocument/didSave`, `shutdown`, `exit`).
