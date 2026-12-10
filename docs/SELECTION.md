# Why this project

Markdown quality affects repositories, product documentation, knowledge bases,
release notes, education and content pipelines. The problem is broad, repeatable
and suitable for a portable library, a CLI, editor integrations and browser
tools.

The MoonBit ecosystem search performed on 2026-12-01 found adjacent projects
rather than a general markdownlint-compatible core. `moonbit-markdown` extracts
MoonBit fenced code for compilation. MoonDocKit summarizes documentation
quality and heading counts. MoonDocCheck checks package and contest documents.
MoonMarkLint instead exposes 53 named style/accessibility rules, precise
diagnostics, compatible fixes and typed extension callbacks over a native parser.

The scope was chosen from prior review feedback: it states a fixed reference
version and terminal behavior; covers a common document-engineering need; and
includes the complete reference functionality rather than a few fixed formats.
The package is original MoonBit implementation work. Rule behavior and metadata
are adapted from markdownlint 0.42.2 under MIT, with source, commit, hashes and
license preserved.
