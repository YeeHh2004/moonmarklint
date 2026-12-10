# Security and robustness

MoonMarkLint treats Markdown and configuration as untrusted input. The public
engine rejects source above 2,097,152 UTF-16 code units. The JSON bridge limits
requests to 12 Mi UTF-16 units and duplicate keys. The CLI bounds byte reads,
decodes UTF-8 strictly, skips recursive symlinks and build directories, and
rechecks a file before atomic replacement.

Configured regular expressions compile in MoonBit's predictable VM. Invalid
patterns are errors. Host callbacks and arbitrary JavaScript plugins are outside
the portable API. Custom MoonBit findings are validated against source bounds
before they can be returned or fixed.

Fix batches validate lines, columns, deletion lengths and UTF-16 boundaries.
Atomic edits reject overlaps and optional stale snapshots. The reference fix
algorithm resolves rule collisions deterministically and lint-after-fix runs are
bounded to 20 passes.

Report security issues privately to the repository owner. Do not include secret
documents in a public issue; a minimal synthetic reproducer is preferred.
