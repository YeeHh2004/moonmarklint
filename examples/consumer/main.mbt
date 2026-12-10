///|
fn main {
  let config = @json.parse("{\"default\":false,\"MD009\":true}")
  let source = "Text.   \n"
  let findings = @lint.lint(source, config~).unwrap()
  let fixed = @lint.apply_fixes(source, findings).unwrap()
  println("\{findings[0].rule}:\{findings[0].line}:\{findings[0].column}")
  println(fixed.source.trim_end())
}
