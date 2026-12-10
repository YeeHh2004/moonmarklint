///|
fn inline_test(
  source : String,
  rule : String,
  options~ : @json.Json = @json.Json::object({}),
) -> Array[Finding] {
  rules_inline(parse(source), rule, options)
}

///|
fn inline_test_fixed(
  source : String,
  rule : String,
  options~ : @json.Json = @json.Json::object({}),
) -> String {
  apply_fixes(source, inline_test(source, rule, options~)).unwrap().source
}

///|
test "MD011 reversed links skip code and escaped forms" {
  let source = "(name)[url]\n`(code)[url]`\n\\(escaped)[url]\n"
  let errors = inline_test(source, "MD011")
  assert_eq(errors.length(), 1)
  assert_eq((errors[0].line, errors[0].column, errors[0].length), (1, 1, 11))
  assert_eq(
    inline_test_fixed(source, "MD011"),
    "[name](url)\n`(code)[url]`\n\\(escaped)[url]\n",
  )
}

///|
test "MD033 inline HTML opening tags and allowlist" {
  let source = "Text <span>value</span> <br>\n"
  assert_eq(inline_test(source, "MD033").map(f => f.detail), [
    Some("Element: span"),
    Some("Element: br"),
  ])
  assert_eq(
    inline_test(
      source,
      "MD033",
      options=@json.parse("{\"allowed_elements\":[\"SPAN\",\"br\"]}"),
    ).length(),
    0,
  )
}

///|
test "MD034 bare URLs exclude existing autolinks and code" {
  let source = "https://example.com <https://example.com> `https://example.com`\n"
  assert_eq(inline_test(source, "MD034").length(), 1)
  assert_eq(
    inline_test_fixed(source, "MD034"),
    "<https://example.com> <https://example.com> `https://example.com`\n",
  )
}

///|
test "MD037 emphasis whitespace trims only delimiters" {
  let source = "** bold **\n"
  let errors = inline_test(source, "MD037")
  assert_eq(errors.map(f => f.column), [3, 8])
  assert_eq(inline_test_fixed(source, "MD037"), "**bold**\n")
  assert_eq(inline_test("**bold** and `** code **`\n", "MD037").length(), 0)
}

///|
test "MD038 code whitespace preserves single semantic padding" {
  assert_eq(inline_test("` code `\n", "MD038").length(), 0)
  assert_eq(inline_test_fixed("`  code  `\n", "MD038"), "`code`\n")
  assert_eq(inline_test("`   `\n", "MD038").length(), 0)
}

///|
test "MD039 link label whitespace context and fixes" {
  let errors = inline_test("[ text ](url)\n", "MD039")
  assert_eq(errors.map(f => (f.column, f.length)), [(2, 1), (7, 1)])
  assert_eq(errors.map(f => f.context), [Some("[ text ]"), Some("[ text ]")])
  assert_eq(inline_test_fixed("[ text ](url)\n", "MD039"), "[text](url)\n")
  assert_eq(inline_test("![ image ](url)\n", "MD039").length(), 0)
}

///|
test "MD042 empty links include hash references" {
  assert_eq(inline_test("[a]() [b](#) [c](#ok)\n", "MD042").length(), 2)
  assert_eq(inline_test("[a][ref]\n\n[ref]: #\n", "MD042").length(), 1)
}

///|
test "MD044 proper names configurable code exclusion" {
  let options = @json.parse("{\"names\":[\"MoonBit\"],\"code_blocks\":false}")
  let source = "moonbit `moonbit` MoonBit\n"
  let errors = inline_test(source, "MD044", options~)
  assert_eq(errors.map(f => (f.column, f.length)), [(1, 7)])
  assert_eq(
    inline_test_fixed(source, "MD044", options~),
    "MoonBit `moonbit` MoonBit\n",
  )
}

///|
test "MD045 images distinguish absent and present empty alt" {
  assert_eq(inline_test("![](a) ![ ](b)\n", "MD045").length(), 1)
  assert_eq(
    inline_test(
      "Text <img src='x'> <img alt='' src='x'> <img aria-hidden='true'>\n", "MD045",
    ).length(),
    1,
  )
}

///|
test "MD049 emphasis styles change both delimiters" {
  let source = "*one* _two_\n"
  assert_eq(inline_test(source, "MD049").map(f => f.column), [7, 11])
  assert_eq(inline_test_fixed(source, "MD049"), "*one* *two*\n")
  assert_eq(
    inline_test(
      "a*b*c\n",
      "MD049",
      options=@json.parse("{\"style\":\"underscore\"}"),
    ).length(),
    0,
  )
}

///|
test "MD050 strong styles configurable" {
  let source = "**one** __two__\n"
  assert_eq(
    inline_test_fixed(
      source,
      "MD050",
      options=@json.parse("{\"style\":\"underscore\"}"),
    ),
    "__one__ __two__\n",
  )
}

///|
test "MD051 heading fragments duplicate and Unicode slugs" {
  let source = "# Hello world\n\n# Hello world\n\n# 中文\n\n[one](#hello-world) [two](#hello-world-1) [han](#%E4%B8%AD%E6%96%87) [bad](#none)\n"
  let errors = inline_test(source, "MD051")
  assert_eq(errors.length(), 1)
  assert_eq(errors[0].line, 7)
  assert_eq(
    inline_test(
      "# Title\n\n[title](#TITLE)\n",
      "MD051",
      options=@json.parse("{\"ignore_case\":true}"),
    ).length(),
    0,
  )
}

///|
test "MD052 missing references handle shortcut option and ignored labels" {
  assert_eq(
    inline_test("[text][missing] [other][] [shortcut] [x]\n", "MD052").length(),
    2,
  )
  assert_eq(
    inline_test(
      "[text][missing] [other][] [shortcut] [x]\n",
      "MD052",
      options=@json.parse("{\"shortcut_syntax\":true}"),
    ).length(),
    3,
  )
  assert_eq(
    inline_test("[text][found]\n\n[found]: /url\n", "MD052").length(),
    0,
  )
}

///|
test "MD053 unused and duplicate reference definitions" {
  let source = "[used]\n\n[used]: /one\n[used]: /two\n[unused]: /three\n[//]: #\n"
  let errors = inline_test(source, "MD053")
  assert_eq(errors.map(f => f.line), [5, 4])
  assert_eq(
    inline_test_fixed(source, "MD053"),
    "[used]\n\n[used]: /one\n[//]: #\n",
  )
}

///|
test "MD054 disallowed inline links can become autolinks" {
  let source = "[example](https://example.com)\n"
  let options = @json.parse("{\"inline\":false}")
  assert_eq(
    inline_test_fixed(source, "MD054", options~),
    "<https://example.com>\n",
  )
  assert_eq(inline_test(source, "MD054").length(), 0)
}

///|
test "MD055 leading and trailing pipes use per-table policy" {
  let source = "a | b\n--|--\na | b |\n"
  let errors = inline_test(source, "MD055")
  assert_eq(errors.length(), 1)
  assert_eq(errors[0].line, 3)
  assert_true(errors[0].detail.unwrap().contains("Unexpected trailing pipe"))
}

///|
test "MD056 table count diagnoses missing and extra cells" {
  let source = "| a | b |\n|---|---|\n| a |\n| a | b | c |\n"
  let errors = inline_test(source, "MD056")
  assert_eq(errors.map(f => f.line), [3, 4])
  assert_true(errors[0].detail.unwrap().contains("Too few cells"))
  assert_true(errors[1].detail.unwrap().contains("Too many cells"))
}

///|
test "MD058 tables need surrounding blank lines" {
  let source = "before\n| a | b |\n|---|---|\n| x | y |\nafter\n"
  // A non-blank line without pipes is a one-cell continuation row in GFM.
  assert_eq(inline_test(source, "MD058").map(f => f.line), [2])
  assert_eq(
    inline_test_fixed(source, "MD058"),
    "before\n\n| a | b |\n|---|---|\n| x | y |\nafter\n",
  )
}

///|
test "MD059 descriptive links normalize punctuation but exempt code" {
  let errors = inline_test(
    "[click__here](url) [Useful topic](url) [`here`](url)\n", "MD059",
  )
  assert_eq(errors.length(), 1)
  assert_eq(errors[0].context, Some("[click__here]"))
  assert_eq(
    inline_test(
      "[here](url)\n",
      "MD059",
      options=@json.parse("{\"prohibited_texts\":[]}"),
    ).length(),
    0,
  )
}

///|
test "MD060 compact and tight styles offer reversible whitespace fixes" {
  let source = "|a|b|\n|-|-|\n|x|y|\n"
  let compact = @json.parse("{\"style\":\"compact\"}")
  let fixed = inline_test_fixed(source, "MD060", options=compact)
  assert_eq(fixed, "| a | b |\n| - | - |\n| x | y |\n")
  assert_eq(inline_test(fixed, "MD060", options=compact).length(), 0)
  assert_eq(
    inline_test_fixed(
      fixed,
      "MD060",
      options=@json.parse("{\"style\":\"tight\"}"),
    ),
    source,
  )
}
