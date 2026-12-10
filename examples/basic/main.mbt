///|
fn main {
  let markdown = "# Guide\n\n### Installation\n\nRead https://example.com for details.\n"
  let config = @json.parse(
    "{\"default\":false,\"headings\":true,\"MD034\":true}",
  )
  let findings = @lint.lint(markdown, config~).unwrap()
  for finding in findings {
    let detail = finding.detail.unwrap_or("")
    println("\{finding.rule} \{finding.line}:\{finding.column} \{detail}")
  }
}
