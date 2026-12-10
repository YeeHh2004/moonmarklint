# Validation

The release gate runs the following layers on Linux and Windows:

1. Format and warning-free checks on JS and Wasm GC.
2. Native MoonBit unit tests on both targets, including parser positions, rule
   options, Unicode widths, directives and conflicting fixes.
3. Three runnable MoonBit examples on both targets.
4. A reproducibility check for the pinned 501-case upstream oracle.
5. Exact comparison of findings and fixed text against all oracle cases.
6. Host protocol and CLI tests, including malformed UTF-8, bounded reads,
   symlinks, stale-file protection and exit codes.
7. Chromium acceptance tests for editor, diagnostics, fixes, configuration,
   downloads and mobile overflow.
8. A clean consumer project and inspection of the actual Mooncakes archive.

The oracle input manifest records SHA-256 for every copied upstream file. The
source archive SHA-256 is
`7c80496d2d02b7e9f943355824bf05041fcdd46e399cc16367345301e4cb4a5e`.
Its upstream commit and license are retained in the fixture directory.

Release archives are built only from a clean commit. They contain a build-info
record, a deterministic file checksum manifest and compiled engine/notices
hashes. GitHub Pages deploys only the artifact produced by a successful CI run
for the current `main` commit.
