///|
test "block heading hierarchy styles duplicate titles and punctuation" {
  let cases : Array[(String, String, @json.Json, Int32)] = [
    ("MD001", "# A\n### B\n", {}, 1),
    ("MD001", "---\ntitle: A\n---\n### B\n", {}, 1),
    ("MD003", "# A\n\nB\n---\n", {}, 1),
    ("MD003", "A\n=\n\n### B ###\n", { "style": "setext_with_atx_closed" }, 0),
    ("MD024", "# Same\n\n## Same\n", {}, 1),
    ("MD024", "# A\n## Same\n# B\n## Same\n", { "siblings_only": true }, 0),
    ("MD025", "# A\n\n# B\n", {}, 1),
    ("MD025", "Preamble\n\n# A\n\n# B\n", {}, 0),
    ("MD025", "---\ntitle: A\n---\n# B\n", {}, 1),
    ("MD026", "# What?\n# Bang!\n# Entity &copy;\n# Emoji :smile:\n", {}, 1),
    ("MD035", "---\n\n***\n", { "style": "---" }, 1),
    ("MD036", "**A heading**\n\n*Sentence.*\n", {}, 1),
    ("MD041", "<!-- comment -->\n\n## Wrong\n", {}, 1),
    ("MD041", "Preamble\n\n# Right\n", { "allow_preamble": true }, 0),
    (
      "MD043",
      "# Start\n\n## Anything\n\n# End\n",
      { "headings": ["# Start", "*", "# End"] },
      0,
    ),
    ("MD043", "# Bad\n", { "headings": ["# Good"] }, 1),
  ]
  for (rule, source, options, count) in cases {
    assert_eq(
      rules_block(parse(source), rule, options).length(),
      count,
      msg=rule +
        ": " +
        source +
        @debug.to_string(rules_block(parse(source), rule, options)),
    )
  }
}

///|
test "block heading spacing diagnostics use UTF16 positions and precise edits" {
  let cases : Array[(String, String, Int32, Int32, Int32, String)] = [
    ("MD018", "##你好\n", 1, 3, 0, " "),
    ("MD019", "##  😄\n", 4, 4, 1, ""),
    ("MD020", "##Hello##\n", 1, 1, 9, "## Hello ##"),
    ("MD021", "##  Hello  ##\n", 4, 4, 1, ""),
    ("MD023", "  # Hello\n", 1, 1, 2, ""),
    ("MD026", "# Hello !\n", 8, 8, 2, ""),
  ]
  for
    (rule, source, diagnostic_col, edit_col, delete_count, insert_text) in cases {
    let findings = rules_block(parse(source), rule, {})
    assert_true(!findings.is_empty(), msg=rule)
    assert_eq(findings[0].column, diagnostic_col, msg=rule)
    let fix = findings[0].fix.unwrap()
    assert_eq(fix.column, edit_col, msg=rule)
    assert_eq(fix.delete_count, delete_count, msg=rule)
    assert_eq(fix.insert_text, insert_text, msg=rule)
  }
  assert_eq(
    rules_block(parse("```md\n##bad\n```\n\n<div>\n##bad\n</div>\n"), "MD018", {}).length(),
    0,
  )
}

///|
test "block list styles indentation ordered numbering and marker spacing" {
  let cases : Array[(String, String, @json.Json, Int32)] = [
    ("MD004", "- A\n\n+ B\n", {}, 1),
    ("MD004", "- A\n  - B\n", { "style": "sublist" }, 1),
    ("MD005", "1. A\n 2. B\n", {}, 1),
    ("MD007", "- A\n   - B\n", {}, 1),
    ("MD007", "  - A\n    - B\n", { "start_indented": true }, 0),
    ("MD029", "1. A\n3. B\n", {}, 1),
    ("MD029", "0. A\n1. B\n", {}, 0),
    ("MD029", "1. A\n1. B\n", { "style": "ordered" }, 1),
    ("MD030", "-  A\n- B\n", {}, 1),
    ("MD030", "-  A\n-  B\n", { "ul_single": 2 }, 0),
    ("MD032", "Text\n- A\n- B\n\n", {}, 1),
  ]
  for (rule, source, options, count) in cases {
    assert_eq(
      rules_block(parse(source), rule, options).length(),
      count,
      msg=rule +
        ": " +
        source +
        @debug.to_string(rules_block(parse(source), rule, options)),
    )
  }
  let numbering = rules_block(parse("1. A\n3. B\n"), "MD029", {})
  assert_eq(numbering[0].fix.unwrap().insert_text, "2")
  let indent = rules_block(parse("- A\n   - B\n"), "MD007", {})
  assert_eq(indent[0].fix.unwrap().column, 1)
  assert_eq(indent[0].fix.unwrap().delete_count, 1)
}

///|
test "block whitespace hardbreak exclusions tabs blank lines and line length" {
  let cases : Array[(String, String, @json.Json, Int32)] = [
    ("MD009", "one  \ntwo   \n", {}, 1),
    ("MD009", "one  \ntwo  \n", { "strict": true }, 1),
    ("MD009", "```\none   \n```\n", {}, 0),
    ("MD009", "```\none   \n```\n", { "code_blocks": true }, 1),
    ("MD010", "one\t\ttwo\n", {}, 1),
    ("MD010", "```js\n\tcode\n```\n", { "ignore_code_languages": ["JS"] }, 0),
    ("MD010", "`one\ttwo`\n", { "code_blocks": false }, 0),
    ("MD012", "a\n\n\nb\n", {}, 1),
    ("MD012", "```\n\n\n\n```\n", {}, 0),
    ("MD013", "one two three four\n", { "line_length": 8 }, 1),
    ("MD013", "averylongword\n", { "line_length": 8 }, 0),
    ("MD013", "averylongword\n", { "line_length": 8, "strict": true }, 1),
    ("MD047", "last line", {}, 1),
    ("MD047", "last line\n", {}, 0),
  ]
  for (rule, source, options, count) in cases {
    assert_eq(
      rules_block(parse(source), rule, options).length(),
      count,
      msg=rule +
        ": " +
        source +
        @debug.to_string(rules_block(parse(source), rule, options)),
    )
  }
  let tabs = rules_block(parse("a\t\tb\n"), "MD010", { "spaces_per_tab": 3 })
  assert_eq(tabs[0].column, 2)
  assert_eq(tabs[0].length, 2)
  assert_eq(tabs[0].fix.unwrap().insert_text, "      ")
}

///|
test "block code rules distinguish commands output languages and fence styles" {
  let cases : Array[(String, String, @json.Json, Int32)] = [
    ("MD014", "```sh\n$ one\n$ two\n```\n", {}, 2),
    ("MD014", "```sh\n$ one\noutput\n```\n", {}, 0),
    ("MD031", "text\n```js\ncode\n```\nnext\n", {}, 2),
    ("MD040", "```\ncode\n```\n", {}, 1),
    (
      "MD040",
      "```js title\ncode\n```\n",
      { "allowed_languages": ["ts"], "language_only": true },
      2,
    ),
    ("MD046", "```js\ncode\n```\n\n    indented\n", {}, 1),
    ("MD048", "```js\ncode\n```\n\n~~~js\ncode\n~~~\n", {}, 1),
  ]
  for (rule, source, options, count) in cases {
    assert_eq(
      rules_block(parse(source), rule, options).length(),
      count,
      msg=rule +
        ": " +
        source +
        @debug.to_string(rules_block(parse(source), rule, options)),
    )
  }
}

///|
test "block blank-line rules preserve quote markers and heading level options" {
  let findings = rules_block(parse("text\n## Heading\nnext\n"), "MD022", {
    "lines_above": [0, 2],
    "lines_below": 0,
  })
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].detail, Some("Expected: 2; Actual: 0; Above"))
  assert_eq(findings[0].fix.unwrap().insert_text, "\n\n")
  assert_eq(rules_block(parse("> one\n\n> two\n"), "MD028", {}).length(), 1)
  assert_eq(rules_block(parse("> one\n>\n> two\n"), "MD028", {}).length(), 0)
  let quote_spaces = rules_block(parse(">  text\n"), "MD027", {})
  assert_eq(quote_spaces.length(), 1)
  assert_eq(quote_spaces[0].fix.unwrap().delete_count, 1)
}

///|
test "block required heading wildcards regex and loops" {
  let cases : Array[(String, @json.Json, Int32)] = [
    ("# A\n# B\n# C\n", { "headings": ["# A", "+", "# C"] }, 0),
    ("# A\n# B\n# C\n", { "headings": ["# A", "?", "# C"] }, 0),
    ("# A\n", { "headings": ["# A", "*"] }, 0),
    ("# A\n", { "headings": ["# A", "+"] }, 1),
    ("# Item 12\n", { "headings": ["% ^Item [0-9]+$"] }, 0),
    (
      "# A\n## B\n## B\n# C\n",
      { "headings": ["# A", "^", "## B", "^", "# C"] },
      0,
    ),
    ("# A\n", { "headings": ["invalid"] }, 1),
  ]
  for (source, options, count) in cases {
    assert_eq(
      rules_block(parse(source), "MD043", options).length(),
      count,
      msg=source,
    )
  }
}

///|
test "block HTML first heading blank command lines and absent heading list" {
  assert_true(
    regex_matches("^\\s*<h[1-6](?:\\s|>)", "<h1>Title</h1>", ignore_case=true),
  )
  let html = parse("<h1>Title</h1>\n")
  assert_eq(html.tokens[0].kind, "htmlFlow")
  assert_eq(rules_block(html, "MD041", {}).length(), 0)
  assert_eq(
    rules_block(parse("```sh\n\n$ command\n```\n"), "MD014", {}).length(),
    1,
  )
  assert_eq(
    rules_block(parse("# Unexpected\n"), "MD043", { "headings": [] }).length(),
    1,
  )
  assert_eq(
    rules_block(parse("---\ntitle: T\n---\n\n# A\n"), "MD012", {}).length(),
    0,
  )
  let tabs = rules_block(parse("`in\tcode`\t outside\n"), "MD010", {
    "code_blocks": false,
  })
  assert_eq(tabs.length(), 0)
  let distant_tabs = rules_block(parse("`in\tcode` \t outside\n"), "MD010", {
    "code_blocks": false,
  })
  assert_eq(distant_tabs.length(), 1)
}
