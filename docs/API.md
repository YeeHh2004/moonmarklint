# MoonBit API

MoonMarkLint parses Markdown and executes every built-in rule in MoonBit. Line
and column numbers are one-based. Offsets and edit lengths count UTF-16 code
units, which makes positions stable across the JS and Wasm GC targets.

```moonbit
let config = @json.parse("{\"default\":false,\"headings\":true}")
let findings = @lint.lint(source, config~).unwrap()
let fixed = @lint.apply_fixes(source, findings).unwrap()
```

## Public functions

- `rules() -> Array[RuleInfo]` returns the frozen 53-rule registry.
- `parse(String) -> Document` returns the source-preserving syntax snapshot.
- `lint(source, config?, custom_rules?, no_inline_config?)` returns findings.
- `lint_report(...)` also returns effective severities by canonical rule ID.
- `apply_fixes(source, findings)` implements markdownlint fix ordering, duplicate
  collapse, collision handling and whole-line deletion. On the current branch,
  an edit that would split a UTF-16 surrogate pair returns `InvalidFix` for
  the entire batch. For example, in `A😀B`, replacing the emoji starts at
  column 2 and deletes two units. Deleting only one would corrupt the text.
  Findings use one-based columns and may have a zero-length range at the
  end of a line, but never past it.
- `apply_edits(source, edits, expected_source?)` applies an atomic edit batch;
  it rejects overlaps, stale snapshots, bounds errors and surrogate splits.

`Document` exposes original source, sanitized source lines, root and flat token
arrays, line offsets and extracted front matter. Token end positions are
exclusive. Custom callbacks receive the same immutable syntax snapshot used by
built-in rules and return ordinary `Finding` values.

## Configuration

Configuration is a JSON object. Keys are case-insensitive rule IDs, aliases or
tags. `default` chooses the initial state. Later keys win, including when a tag
is followed by a rule-specific override. A truthy object enables the rule;
`enabled` and `severity` are engine fields and the remaining fields are passed
to that rule.

```json
{
  "default": false,
  "headings": true,
  "MD013": { "enabled": true, "severity": "warning", "line_length": 100 }
}
```

Inline controls include `disable`, `enable`, `capture`, `restore`,
`disable-file`, `enable-file`, `disable-line`, `disable-next-line` and
`configure-file`. Set `no_inline_config=true` when comments must not change
policy.

Custom rule names and aliases must be unique across built-in and custom rules.
MoonMarkLint intentionally accepts MoonBit callbacks rather than executing
arbitrary JavaScript plugins.
