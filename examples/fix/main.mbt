///|
fn main {
  let source = "#  Title\n\nText with spaces.   \n"
  let config = @json.parse("{\"default\":false,\"MD019\":true,\"MD009\":true}")
  let findings = @lint.lint(source, config~).unwrap()
  let fixed = @lint.apply_fixes(source, findings).unwrap()
  println(fixed.source)
}
