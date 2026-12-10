///|
fn failure(kind : String, message : String) -> @json.Json {
  { "ok": false, "error": { "kind": kind, "message": message } }
}

///|
fn lint_failure(error : @lint.LintError) -> @json.Json {
  match error {
    InvalidConfig(s) => failure("InvalidConfig", s)
    InvalidInput(s) => failure("InvalidInput", s)
    InvalidFinding(s) => failure("InvalidFinding", s)
    InvalidFix(s) => failure("InvalidFix", s)
    Conflict(s) => failure("Conflict", s)
  }
}

///|
fn get_int(
  object : Map[String, @json.Json],
  key : String,
  default : Int32,
) -> Int32 {
  match object.get(key) {
    Some(Number(n, ..)) if n >= -2147483648.0 &&
      n <= 2147483647.0 &&
      n == n.trunc() => n.to_int()
    _ => default
  }
}

///|
/// Keep absent diagnostic fields explicit in the stable host protocol.
fn[T : ToJson] optional_json(value : T?) -> @json.Json {
  match value {
    Some(v) => @json.to_json(v)
    None => @json.null
  }
}

///|
fn findings_json(findings : Array[@lint.Finding]) -> @json.Json {
  @json.Json::array(
    findings.map(f => {
      "rule": f.rule,
      "line": f.line,
      "column": f.column,
      "length": f.length,
      "detail": optional_json(f.detail),
      "context": optional_json(f.context),
      "fix": optional_json(f.fix),
    }),
  )
}

///|
fn request(value : @json.Json) -> @json.Json {
  let object = match value {
    Object(m) => m
    _ => return failure("InvalidRequest", "request must be an object")
  }
  let op = match object.get("op") {
    Some(String(s)) => s
    _ => "lint"
  }
  if op == "rules" {
    return {
      "ok": true,
      "version": "0.1.0",
      "referenceVersion": "0.42.2",
      "rules": @json.to_json(@lint.rules()),
    }
  }
  let source = match object.get("source") {
    Some(String(s)) => s
    _ => return failure("InvalidRequest", "source must be a string")
  }
  if source.length() > 2097152 {
    return failure("InvalidInput", "source exceeds 2,097,152 UTF-16 code units")
  }
  let config = object.get("config").unwrap_or(@json.Json::empty_object())
  let no_inline_config = object.get("noInlineConfig") ==
    Some(@json.Json::boolean(true))
  if op == "applyFixes" {
    let values = match object.get("findings") {
      Some(Array(a)) => a
      _ => return failure("InvalidRequest", "findings must be an array")
    }
    let findings = []
    for value in values {
      let item = match value {
        Object(m) => m
        _ => return failure("InvalidRequest", "each finding must be an object")
      }
      let fix = match item.get("fix") {
        None | Some(Null) => None
        Some(Object(f)) => {
          let insert_text = match f.get("insert_text") {
            Some(String(s)) => s
            _ => ""
          }
          Some(@lint.Fix::{
            line: get_int(f, "line", 0),
            column: get_int(f, "column", 1),
            delete_count: get_int(f, "delete_count", 0),
            insert_text,
          })
        }
        _ => return failure("InvalidRequest", "fix must be an object or null")
      }
      findings.push(@lint.Finding::{
        rule: "",
        line: get_int(item, "line", 1),
        column: 1,
        length: 0,
        detail: None,
        context: None,
        fix,
      })
    }
    return match @lint.apply_fixes(source, findings) {
      Ok(result) =>
        {
          "ok": true,
          "source": result.source,
          "applied": result.applied,
          "skipped": result.skipped,
          "edits": @json.to_json(result.edits),
        }
      Err(error) => lint_failure(error)
    }
  }
  if op != "lint" && op != "fix" {
    return failure("InvalidRequest", "unknown operation: " + op)
  }
  let report = match @lint.lint_report(source, config~, no_inline_config~) {
    Ok(v) => v
    Err(e) => return lint_failure(e)
  }
  let before = report.findings
  let severities = report.severities
  if op == "lint" {
    return {
      "ok": true,
      "findings": findings_json(before),
      "severities": @json.to_json(severities),
    }
  }
  let max_passes = get_int(object, "maxPasses", 10)
  if max_passes < 1 || max_passes > 20 {
    return failure(
      "InvalidRequest", "maxPasses must be an integer from 1 to 20",
    )
  }
  let mut current = source
  let mut findings = before
  let seen = [source]
  let mut applied = 0
  let mut passes = 0
  let mut converged = true
  for _ in 0..<max_passes {
    if !findings.any(f => f.fix is Some(_)) {
      break
    }
    let result = match @lint.apply_fixes(current, findings) {
      Ok(v) => v
      Err(e) => return lint_failure(e)
    }
    if result.source == current {
      converged = false
      break
    }
    if seen.contains(result.source) {
      converged = false
      break
    }
    applied = applied + result.applied
    passes = passes + 1
    current = result.source
    seen.push(current)
    findings = match @lint.lint(current, config~, no_inline_config~) {
      Ok(v) => v
      Err(e) => return lint_failure(e)
    }
  }
  if findings.any(f => f.fix is Some(_)) {
    converged = false
  }
  {
    "ok": true,
    "source": current,
    "originalFindings": findings_json(before),
    "severities": @json.to_json(severities),
    "findings": findings_json(findings),
    "passes": passes,
    "applied": applied,
    "converged": converged,
  }
}

///|
/// JSON protocol shared by the compiled CLI and browser. No host rule execution.
pub fn process(text : String) -> String {
  if text.length() > 12582912 {
    return failure("InvalidInput", "request exceeds 12 Mi UTF-16 units").stringify()
  }
  let parsed = @json.parse(text[:], reject_duplicate_keys=true) catch {
    _ =>
      return failure(
        "InvalidRequest", "request must be valid JSON without duplicate keys",
      ).stringify()
  }
  request(parsed).stringify()
}
