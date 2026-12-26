# Contributing

1. Target Zig `0.17.1` with zero external dependencies.
2. Keep public APIs explicit about ownership, cleanup, and `*Unsafe` boundaries.
3. Add unit and negative tests (triggering `zsafe.Error`, never UB) for every change.
4. Before submitting a PR, run:
   ```bash
   zig build test --summary all
   zig build examples
   zig build
   ```
