# MoonMarkLint

[![CI](https://github.com/YeeHh2004/moonmarklint/actions/workflows/ci.yml/badge.svg)](https://github.com/YeeHh2004/moonmarklint/actions/workflows/ci.yml)
[![Mooncakes](https://img.shields.io/badge/mooncakes-YeeHh2004%2Fmoonmarklint-5c7c45)](https://mooncakes.io/docs/YeeHh2004/moonmarklint)
[![License: MIT](https://img.shields.io/badge/license-MIT-365c48)](LICENSE)

Native Markdown linting, precise diagnostics and guarded fixes for MoonBit.
MoonMarkLint targets all **53 active built-in rules from markdownlint 0.42.2**
and implements parsing, rule execution, configuration and fixes in MoonBit. It
runs as a library on JS and Wasm GC, as a CLI, and in a local browser workbench.

```text
docs/guide.md:14:81 warning MD013 Expected: 100; Actual: 119
docs/guide.md:27:1 error MD034 Bare URL used [https://example.com]
1 file(s), 1 error(s), 1 warning(s)
```

## Install the library

MoonBit and Python 3 are needed to build the parser dependencies from source.

```sh
moon add YeeHh2004/moonmarklint
```

```moonbit
let config = @json.parse("{\"default\":false,\"headings\":true,\"MD034\":true}")
let findings = @lint.lint(markdown, config~).unwrap()
for finding in findings {
  println("\{finding.rule} at \{finding.line}:\{finding.column}")
}
```

The package also provides `lint_report`, `parse`, `rules`, `apply_fixes` and
atomic `apply_edits`. See [the MoonBit API](docs/API.md) and the runnable
[basic](examples/basic/main.mbt), [fix](examples/fix/main.mbt) and
[custom-rule](examples/custom/main.mbt) examples.

## Use the CLI

Clone a release/source tree, install development dependencies and compile the
native engine once:

```sh
npm ci --ignore-scripts --no-audit --no-fund
npm run build
node cli/moonmarklint.mjs docs/
node cli/moonmarklint.mjs --fix README.md
cat README.md | node cli/moonmarklint.mjs --stdin --format json
```

`--config path.json` accepts IDs (`MD013`), aliases (`line-length`) and tags
(`headings`). `--no-inline-config` ignores document control comments. With
`--fix`, files are rechecked and replaced atomically only if their bytes have
not changed since linting. Exit codes are 0 for clean/warnings, 1 for remaining
errors and 2 for configuration or I/O errors.

## Browser workbench

Open the [hosted workbench](https://yeehh2004.github.io/moonmarklint/) or run it locally:

```sh
npm run serve
```

Open `http://127.0.0.1:4173`. The browser worker executes the compiled MoonBit
engine locally. It can open, diagnose, fix, undo and download Markdown without
uploading the document.

## Compatibility and evidence

The terminal compatibility target is markdownlint 0.42.2 tag `v0.42.2`, commit
`92992da11c2da77f8c4261378563098f3dc77f80`: its 53 active built-in rules, rule
options, aliases/tags, configuration precedence, inline controls, diagnostics
and fix semantics. A reproducible oracle derived from the complete upstream test
corpus contains 501 calls, covers 53/53 rules and records 3,441 findings.
All 501 diagnostic comparisons and all 501 fix comparisons pass.

```sh
npm run test:oracle
```

The reference JavaScript package is a development-only oracle and is never
loaded by the runtime engine. The portable API uses typed MoonBit custom rules
rather than arbitrary JavaScript plugins. See [compatibility](docs/COMPATIBILITY.md),
[validation](docs/VALIDATION.md), [development](docs/DEVELOPMENT.md),
[security](docs/SECURITY.md) and [project selection](docs/SELECTION.md).

## Build and test

The verified release toolchain is recorded in generated `web/build-info.json`.
The first supported version is `1.0.0-rc1+3c0520448`; CI also checks the current
official toolchain every week.

```sh
moon check --target js --deny-warn
moon check --target wasm-gc --deny-warn
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
moon run examples/basic --target js
npm run build
npm test
```

## License and provenance

MoonMarkLint is MIT licensed. Rule algorithms, metadata, configuration and fix
semantics are adapted from David Anson's markdownlint 0.42.2 under MIT. The
fixed source commit, archive hash, upstream fixtures and full license are
retained in this repository. Native runtime dependencies retain their own
Apache-2.0 notices; compiled distributions collect the actually resolved notices
in `THIRD-PARTY-NOTICES.txt`. See [NOTICE](NOTICE).
