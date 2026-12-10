///|
test "Unicode lowercase and portable regex" {
  assert_eq(
    lowercase("İΣ ΟΣ ΟΣΑ HELLO"),
    "i\u{0307}ς ος οσα hello",
  )
  assert_true(regex_pattern_valid("^x[0-9]+$"))
  assert_true(!regex_pattern_valid("["))
  assert_true(regex_matches("^hello$", "HELLO", ignore_case=true))
  assert_true(is_absolute_url("https://example.com/a"))
  assert_true(is_absolute_url("mailto:hello@example.com"))
  assert_true(!is_absolute_url("../relative"))
}

///|
test "terminal width uses grapheme boundaries" {
  assert_eq(display_width("ASCII"), 5)
  assert_eq(display_width("中文"), 4)
  assert_eq(display_width("e\u{0301}"), 1)
  assert_eq(display_width("👨‍👩‍👧‍👦"), 2)
  assert_eq(display_width("🇨🇳"), 2)
  assert_eq(display_width("1\u{20e3}"), 2)
  assert_eq(display_width("\u{1100}\u{1161}\u{11a8}"), 2)
  assert_eq(display_width("\u{1b}[31mred\u{1b}[0m"), 3)
  assert_eq(display_width("\t\u{0301}\u{200d}"), 0)
}
