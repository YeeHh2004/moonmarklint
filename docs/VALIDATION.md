# Validation

## Reproduce the review

Run from the repository root after the [development setup](DEVELOPMENT.md).
Use `npm run build` before the host tests and package audit. The pinned
compiler is `moonc 1.0.0-rc3+59b6157b9` on Linux and Windows. The
[CI workflow](../.github/workflows/ci.yml) records `moon version --all`,
checks, builds and tests both JS and Wasm GC, then exercises Chromium.

| Check | Command | Expected result on this revision |
| --- | --- | --- |
| MoonBit engine | `moon test --target js --deny-warn` and `moon test --target wasm-gc --deny-warn` | 54 tests per target |
| Node CLI and JSON bridge | `npm test` | 10 tests |
| Frozen reference | `npm run test:oracle` | 501 matching lint results and 501 matching one-pass fix outputs |
| Workbench | `npm run test:browser` | 16 Chromium checks |
| Local library | `node scripts/check-consumer.mjs` | Independent JS and Wasm GC builds and runs |
| Public library | `node scripts/check-consumer.mjs --registry` | Mooncakes 0.1.1, both targets and matching native sources |
| Distribution | `python3 scripts/check-mooncake.py` | Package contents, excluded files and bundled licenses checked |

Install the browser with `node node_modules/playwright/cli.js install chromium`.
Open a completed [CI run](https://github.com/YeeHh2004/moonmarklint/actions/workflows/ci.yml)
for the revision being reviewed. The two differential artifacts contain per-rule
counts and exact mismatches. The browser artifact contains the check count and a
desktop screenshot. Artifacts expire after 30 days.

The reference comparison checks the complete ordered diagnostics, then applies
the **reference** findings in the MoonBit engine to isolate edit behavior.
Multi-pass convergence is checked separately by the protocol tests. See
[compatibility boundaries](COMPATIBILITY.md) for the excluded host APIs.

## Published package and current source

The acceptance release is **0.1.1**. The registry consumer installs this exact
version, compares its root MoonBit sources and generated interface with the
checkout (normalizing line endings), and runs the sample on JS and Wasm GC.
The local consumer uses the checkout directly. The original 0.1.0 source
hashes remain in [the historical manifest](../scripts/published-0.1.0.json).
The Mooncakes library excludes the browser, Node CLI, development scripts
and upstream fixtures. The workbench is deployed separately via GitHub Pages.

## Release checks

The release checks cover Linux and Windows, with Chromium on Linux:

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
