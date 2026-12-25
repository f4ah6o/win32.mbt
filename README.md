# win32.mbt

Pure MoonBit Win32-compatible API library designed for host-side WebAssembly acceleration of guest Windows x64 workloads (distinct from Windows host bindings).

## Package Architecture

- `core/`: Pure Win32 arithmetic semantics (`mul_div`) with zero Wine, OS, or browser dependencies.
- `state/`: Explicit execution state (`MonotonicClock` for `GetTickCount`/`GetTickCount64` with 32-bit wrap-around; `ThreadErrorTable` for per-thread `GetLastError`/`SetLastError`).
- `abi/`: Win64 x64 ABI adapter (`Win64Regs`, `GuestAddr`, `ResolvedTarget`, `CallGuard`, `DispatchResult`) distinguishing `Handled`, `Delegatable`, `FailedPreCommit`, `FailedPostCommit`, and `RejectedReentry`. Once committed, a `CallGuard` can never fall back to the guest or double-execute; post-commit faults halt with zero original-API re-execution.
- `wasm_exports/`: Standalone Wasm export boundary (`win32_mul_div`, `win32_tick_*`, `win32_get_tick_count*`) instantiable in Node.js and Chromium with zero Wasm imports.
- `cmd/diff_oracle/`: Pure MoonBit differential test vector oracle (boundary suite + 10,000 fixed-seed random triples).
- `capabilities.v1.json`: Versioned capability contract consumed by `winecute`.

## Verification

```sh
moon fmt --check
moon check
moon test --target native
moon test --target wasm
moon build --target wasm --release
moon run --target native cmd/diff_oracle > /tmp/oracle_moon.tsv
node tests/differential/verify_wasm.mjs _build/wasm/release/build/wasm_exports/wasm_exports.wasm /tmp/oracle_moon.tsv
```

## Runtime Replacement Safety

- `kernel32!MulDiv` is `defaultEnabled: false` (opt-in only) until Windows/Wine differential behavior and end-to-end benchmark gains are verified.
- `GetTickCount`, `GetTickCount64`, `GetLastError`, and `SetLastError` are explicitly disabled for runtime replacement (`optInRuntimeReplacement: false`) until monotonic clock origin and guest TEB (`GS:[0x68]`) sharing with Wine is implemented.
