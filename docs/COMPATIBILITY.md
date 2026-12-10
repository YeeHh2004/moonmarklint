# Compatibility target

MoonMarkLint targets the **53 active built-in rules in markdownlint 0.42.2**,
tag `v0.42.2`, commit `92992da11c2da77f8c4261378563098f3dc77f80`.
The terminal scope includes each rule's options, IDs, aliases and tags; default
and severity handling; inline controls; diagnostics; `fixInfo`; and guarded fix
application. MD002 and MD006 are absent from that upstream active registry.

The parser accepts CommonMark plus the GFM syntax needed by the frozen rules,
including tables, autolink literals, strikethrough, task lists and footnotes.
Front matter handling follows markdownlint's YAML, TOML and JSON-like delimiters.

The compatibility oracle contains 501 calls derived from the complete upstream
0.42.2 test corpus: all 437 top-level Markdown scenarios and 64 configuration
calls extracted from upstream declarations. It covers all 53 rules and 3,441
reference findings. `scripts/generate-oracle.mjs --check` re-executes the pinned
reference and detects fixture or expected-output drift. The JavaScript package
is a development-only oracle; the shipped engine does not import it.

## Deliberate API boundary

MoonMarkLint implements the portable lint core. It does not clone Node-specific
file globbing, asynchronous JavaScript custom rules, JavaScript parser injection
or markdownlint's callback API. Filesystem traversal belongs to the thin Node
CLI. Extensions use typed MoonBit `Rule` callbacks over a `Document` snapshot.
This boundary keeps the library usable on JS and Wasm GC without running
untrusted host code.

Regular expressions use `moonbitlang/regexp`, a predictable native VM. Invalid
or unsupported configured expressions return `InvalidConfig`; they are never
silently treated as non-matches. URL classification uses a native WHATWG parser.
Table display widths use grapheme segmentation, Unicode properties and East
Asian Width, including emoji clusters and combining marks.

See `dist/differential-results.json` in CI artifacts for exact per-rule evidence.
