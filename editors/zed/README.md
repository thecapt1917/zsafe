# zsafe Zed Dev Extension

1. Build `zsafe-lsp` from the repo root:
   ```bash
   zig build -Doptimize=ReleaseSafe
   ```
2. In Zed: **Command Palette → `zed: install dev extension`** → select `D:\DEV\Zig\zsafe\editors\zed`.
3. Optional custom binary path in Zed `settings.json`:
   ```json
   {
     "lsp": {
       "zsafe-lsp": {
         "binary": {
           "path": "D:/DEV/Zig/zsafe/zig-out/bin/zsafe-lsp.exe"
         }
       }
     }
   }
   ```
4. Open or save any `.zig` file to receive `ZSAFE001`–`ZSAFE005` diagnostics.
