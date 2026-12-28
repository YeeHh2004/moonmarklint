///|
fn main {
  let config = @json.parse("{\"default\":false,\"MD009\":true}")
  let source = "Text.   \n"
  let findings = @lint.lint(source, config~).unwrap()
  let fixed = @lint.apply_fixes(source, findings).unwrap()
  println("\{findings[0].rule}:\{findings[0].line}:\{findings[0].column}")
  // Check the public result verbatim: trimming would hide trailing-space bugs.
  guard fixed.source == "Text.\n" else { abort("Unexpected MD009 edit") }
  guard @lint.lint(fixed.source, config~).unwrap().is_empty() else {
    abort("Fixed text must pass rechecking")
  }
  println(fixed.source.trim_end())
}
