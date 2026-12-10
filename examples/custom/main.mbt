///|
fn no_todo() -> @lint.Rule {
  {
    info: {
      id: "ORG001",
      aliases: ["no-todo"],
      tags: ["team-policy"],
      description: "TODO markers must link to an issue",
    },
    check: fn(document, _options) {
      let findings : Array[@lint.Finding] = []
      for index, line in document.lines {
        if line.contains("TODO") {
          findings.push(@lint.Finding::{
            rule: "ORG001",
            line: index + 1,
            column: 1,
            length: 0,
            detail: Some("Replace TODO with an issue link"),
            context: Some(line),
            fix: None,
          })
        }
      }
      findings
    },
  }
}

///|
fn main {
  let config = @json.parse("{\"default\":false,\"team-policy\":true}")
  let findings = @lint.lint("# Plan\n\nTODO: document release\n", config~, custom_rules=[
    no_todo(),
  ]).unwrap()
  println("Custom findings: \{findings.length()}")
}
