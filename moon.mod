name = "YeeHh2004/moonmarklint"

version = "0.1.0"

readme = "README.md"

repository = "https://github.com/YeeHh2004/moonmarklint"

license = "MIT"

keywords = [ "markdown", "lint", "autofix", "commonmark", "documentation" ]

preferred_target = "wasm-gc"

supported_targets = "+js+wasm-gc"

description = "Native Markdown style rules, precise diagnostics and guarded autofixes for MoonBit"

import {
  "moonbit-community/cmark@0.4.17",
  "moonbitlang/regexp@0.3.7",
  "tonyfettes/url@0.3.5",
  "moonbit-community/unicode-data@0.7.1",
  "moonbit-community/unicode-segmentation@0.8.1",
}
