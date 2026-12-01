# MoonMarkLint

Native Markdown diagnostics and guarded automatic fixes for MoonBit.

This project is under active implementation. Its compatibility target is the
53 active built-in rules of **markdownlint 0.42.2**, with rule options,
configuration, inline controls and fix information. It uses a native MoonBit
CommonMark/GFM parser; JavaScript markdownlint is a development test oracle only.

## Development

Install MoonBit and Python 3 (available as `python3`, required by parser/Unicode
dependency prebuilds). The initial verified toolchain is
`1.0.0-rc1+3c0520448`, published 2026-11-26. Supported targets: JS and Wasm GC.

```sh
moon update
moon check --target js
moon test --target js
moon test --target wasm-gc
```

See [the frozen rule registry](docs/rules.json), [NOTICE](NOTICE) and
[MIT license](LICENSE). Completion and compatibility evidence will be recorded
alongside the executable examples and test results as implementation proceeds.
