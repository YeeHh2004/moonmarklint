# Changelog

## 0.1.1

- Verify builds on MoonBit `1.0.0-rc3+59b6157b9` for JS and Wasm GC.
- Reject out-of-range diagnostics and fix batches that split UTF-16 surrogate pairs.
- Preserve UTF-8 BOM and newline style in the browser file workflow. Restore the
  original filename on undo and ignore a delayed file read after a newer edit.
- Bundle the Unicode data and upstream Unicode module licenses. Check both the
  Mooncakes archive and the notices in the web distribution.
- Publish per-rule compatibility and browser test reports through CI.

## 0.1.0

- Initial Mooncakes library with the 53 active markdownlint 0.42.2 rules,
  automatic fixes, custom MoonBit rules, a Node CLI and a browser workbench.
