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

## 中文快速验收

[在线工作台](https://yeehh2004.github.io/moonmarklint/) · [Mooncakes 安装页](https://mooncakes.io/docs/YeeHh2004/moonmarklint) · [CI 测试与报告](https://github.com/YeeHh2004/moonmarklint/actions/workflows/ci.yml)

**无需安装即可体验。** 在工作台输入以下两行正文，中间留一个空行：

```markdown
# Guide

Read https://example.com
```

点击 **Check**，MD034 会标出第 3 行第 6 列的裸链接。点击诊断可定位原文。
点击 **Apply fixes** 后，正文变为 `Read <https://example.com>`，问题数归零。
点击 **Undo fix** 可还原。浏览器在本机处理正文。打开 UTF-8 文件后，直接下载
会保留原始换行；编辑后按文件的首个换行符导出。

**在 MoonBit 项目中复用。** 运行 `moon add YeeHh2004/moonmarklint@0.1.1`，在
`moon.pkg` 中按[消费者示例](examples/consumer/moon.pkg)导入，再调用
`@lint.lint` 和 `@lint.apply_fixes`。解析、诊断与修复都在 MoonBit 中执行。
可直接运行[自定义规则示例](examples/custom/main.mbt)，定位 TODO 标记并提醒作者补充工单链接。

**复核兼容范围。** 对照 markdownlint 0.42.2 的 53 条有效规则，501 个案例的
诊断和单轮修复分别通过 501/501。下文列出复现命令和测试范围。
0.1.1 的测试路径与发布核对见[验收说明](docs/VALIDATION.md)和[变更记录](CHANGELOG.md)。

## Install the library

Install MoonBit with `moonc` 1.0.0-rc3 or later and make Python 3 available as
`python3` for dependency builds.
In a MoonBit module, run:

```sh
moon add YeeHh2004/moonmarklint@0.1.1
```

In your package's `moon.pkg` (merge these imports with existing ones):

```moonbit
import {
  "YeeHh2004/moonmarklint" @lint,
  "moonbitlang/core/json",
}
```

In `main.mbt` of an executable package:

```moonbit
fn main {
  let markdown = "# Guide\n\nRead https://example.com\n"
  let config = @json.parse("{\"default\":false,\"headings\":true,\"MD034\":true}")
  let findings = @lint.lint(markdown, config~).unwrap()
  for finding in findings {
    println("\{finding.rule} at \{finding.line}:\{finding.column}")
  }
  println(@lint.apply_fixes(markdown, findings).unwrap().source)
}
```

The package also provides `lint_report`, `parse`, `rules`, `apply_fixes` and
atomic `apply_edits`. See [the MoonBit API](docs/API.md) and the runnable
[basic](examples/basic/main.mbt), [fix](examples/fix/main.mbt) and
[custom-rule](examples/custom/main.mbt) examples.

## Use the CLI

From a source checkout, use Node.js 22+, Python 3 and MoonBit.
The release ZIP already contains the compiled engine for the CLI and workbench.
For a checkout, build it first:

```sh
moon update
npm ci --ignore-scripts --no-audit --no-fund
npm run build
node cli/moonmarklint.mjs --help
echo "Read https://example.com" | node cli/moonmarklint.mjs --stdin --fix
```

The last command writes `Read <https://example.com>` to stdout. For a CI
report without changing files, use `node cli/moonmarklint.mjs --format json docs/`.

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

After building, open `http://127.0.0.1:4173`. The browser worker executes the compiled MoonBit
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
The pinned release compiler is `1.0.0-rc3+59b6157b9`. CI also checks the
current official toolchain every week.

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
