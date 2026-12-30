# Development

Prerequisites are Git, Node.js 22 or newer, Python 3 available as `python3`, and
MoonBit. Python is needed by the native CommonMark/Unicode dependency prebuilds.
Use `moonc` 1.0.0-rc3 or later. The 0.1.1 release pins
`1.0.0-rc3+59b6157b9` (2026-12-22) on Linux and Windows; run
`moon version --all` to confirm which compiler your shell resolves.

```sh
npm ci --ignore-scripts --no-audit --no-fund
moon update
moon fmt --check
moon check --target js --deny-warn
moon check --target wasm-gc --deny-warn
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
npm run build
npm test
npm run test:oracle
```

`npm run serve` serves `web/` on `127.0.0.1:4173`. A compiled engine is
required, so run `npm run build` first.

Run `node node_modules/playwright/cli.js install chromium` once for the
browser suite. To use installed Edge instead, set `BROWSER_CHANNEL=msedge`.
Run `npm run test:browser` and inspect the results in `dist/`.
Run `node scripts/check-consumer.mjs` to test the checkout in a fresh workspace.
After `npm run build`, run `python3 scripts/check-mooncake.py` to inspect
the package and compare license texts with the web distribution.

To change compatibility behavior, start from the pinned upstream module and its
tests. Add a small native regression that explains the syntax boundary, then
regenerate the oracle and inspect the exact difference. Do not edit
`oracle.json` by hand. New code must preserve UTF-16 positions, CR/LF/CRLF fix
semantics, deterministic rule ordering and source bounds.

The JavaScript host may read files, walk directories and display results. Rule
algorithms, Markdown parsing, configuration and fix application stay in MoonBit.
