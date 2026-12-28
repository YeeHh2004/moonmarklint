///|
priv struct RuleState {
  options : Map[String, @json.Json]
  enabled : Map[String, Bool]
  severities : Map[String, String]
}

///|
fn engine_names(info : RuleInfo) -> Array[String] {
  [info.id, ..info.aliases, ..info.tags].map(s => s.to_upper())
}

///|
fn engine_truthy(value : @json.Json) -> Bool {
  match value {
    Null | False => false
    Number(n, ..) => n != 0.0
    String(s) => s != ""
    _ => true
  }
}

///|
fn engine_config(
  infos : Array[RuleInfo],
  config : @json.Json,
) -> Result[RuleState, LintError] {
  let object = match config {
    Object(m) => m
    _ => return Err(InvalidConfig("configuration must be a JSON object"))
  }
  let mut default = true
  let mut default_severity = "error"
  for key, value in object {
    if key.to_upper() == "DEFAULT" {
      default = engine_truthy(value)
      if value is String("warning") {
        default_severity = "warning"
      }
      break
    }
  }
  let enabled : Map[String, Bool] = Map([])
  let options : Map[String, @json.Json] = Map([])
  let severities : Map[String, String] = Map([])
  for info in infos {
    enabled[info.id] = default
    options[info.id] = @json.Json::empty_object()
    severities[info.id] = default_severity
  }
  for key, value in object {
    let name = key.to_upper()
    for info in infos {
      if !engine_names(info).contains(name) {
        continue
      }
      let mut on = engine_truthy(value)
      let mut opts = @json.Json::empty_object()
      let mut severity = if value is String("warning") {
        "warning"
      } else {
        "error"
      }
      if value is Object(m) {
        on = match m.get("enabled") {
          Some(v) => engine_truthy(v)
          _ => true
        }
        let filtered = m.copy()
        filtered.remove("enabled")
        filtered.remove("severity")
        opts = @json.Json::object(filtered)
        severity = if m.get("severity") is Some(String("warning")) {
          "warning"
        } else {
          "error"
        }
      }
      // Reject invalid or unsupported native regexp syntax explicitly.
      if opts is Object(m) {
        for field in ["ignored_pattern", "front_matter_title", "language_only"] {
          if m.get(field) is Some(String(pattern)) &&
            !regex_pattern_valid(pattern) {
            return Err(
              InvalidConfig(
                info.id +
                "." +
                field +
                ": unsupported or invalid regular expression",
              ),
            )
          }
        }
        if info.id == "MD043" && m.get("headings") is Some(Array(headers)) {
          for header in headers {
            if header is String(pattern) && pattern.has_prefix("%") {
              let mut start = 0
              while start < pattern.length() && pattern[start] == 37 {
                start = start + 1
              }
              let expression = syn_slice(pattern, start, pattern.length())
                .trim()
                .to_owned()
              if !regex_pattern_valid(expression) {
                return Err(
                  InvalidConfig(
                    "MD043.headings: unsupported or invalid regular expression",
                  ),
                )
              }
            }
          }
        }
        // Bound options that can expand one source character into large text.
        // This also rejects fractional values before any Int conversion.
        for
          field in [
            "indent", "start_indent", "spaces_per_tab", "ul_single", "ul_multi",
            "ol_single", "ol_multi", "lines_above", "lines_below",
          ] {
          if m.get(field) is Some(value) {
            let values = match value {
              Array(a) => a
              _ => [value]
            }
            for value in values {
              if value is Number(n, ..) &&
                (n < -1.0 || n > 1024.0 || n.trunc() != n) {
                return Err(
                  InvalidConfig(
                    info.id +
                    "." +
                    field +
                    ": integer must be between -1 and 1024",
                  ),
                )
              }
            }
          }
        }
      }
      enabled[info.id] = on
      options[info.id] = opts
      severities[info.id] = severity
    }
  }
  Ok({ enabled, options, severities, })
}

///|
priv struct Directive {
  action : String
  parameter : String
}

///|
/// Same raw-comment semantics as the frozen reference, including comments in code.
fn engine_directives(text : String) -> Array[Directive] {
  let result = []
  let mut i = 0
  while i + 4 <= text.length() {
    if text[i:i + 4] != "<!--" {
      i = i + 1
      continue
    }
    let mut start = i + 4
    while start < text.length() &&
          @ucd.is_white_space(text[start].to_int().unsafe_to_char()) {
      start = start + 1
    }
    let prefix = "markdownlint-"
    if start + prefix.length() > text.length() ||
      lowercase(syn_slice(text, start, start + prefix.length())) != prefix {
      i = i + 4
      continue
    }
    start = start + prefix.length()
    let mut end = start
    while end < text.length() &&
          (
            (text[end] >= 65 && text[end] <= 90) ||
            (text[end] >= 97 && text[end] <= 122) ||
            text[end] == 45
          ) {
      if end + 3 <= text.length() && text[end:end + 3] == "-->" {
        break
      }
      end = end + 1
    }
    let action = lowercase(syn_slice(text, start, end))
    if ![
        "disable", "enable", "capture", "restore", "disable-file", "enable-file",
        "disable-line", "disable-next-line", "configure-file",
      ].contains(action) {
      i = end
      continue
    }
    if end < text.length() &&
      !(end + 3 <= text.length() && text[end:end + 3] == "-->") &&
      !@ucd.is_white_space(text[end].to_int().unsafe_to_char()) {
      i = end
      continue
    }
    let mut close = end
    while close + 3 <= text.length() && text[close:close + 3] != "-->" {
      close = close + 1
    }
    if close + 3 > text.length() {
      break
    }
    result.push({
      action,
      parameter: syn_slice(text, end, close).trim().to_owned(),
    })
    i = close + 3
  }
  result
}

///|
fn engine_toggle(
  current : Map[String, Bool],
  directive : Directive,
  infos : Array[RuleInfo],
) -> Map[String, Bool] {
  let out = current.copy()
  // A split on all Unicode whitespace also accepts tabs between rule names.
  let names = if directive.parameter == "" {
    []
  } else {
    let words : Array[String] = []
    let word = StringBuilder()
    for c in directive.parameter {
      if @ucd.is_white_space(c) {
        if !word.is_empty() {
          words.push(word.to_string().to_upper())
          word.reset()
        }
      } else {
        word.write_char(c)
      }
    }
    if !word.is_empty() {
      words.push(word.to_string().to_upper())
    }
    words
  }
  let on = directive.action.has_prefix("enable")
  for info in infos {
    if names.is_empty() || engine_names(info).any(n => names.contains(n)) {
      out[info.id] = on
    }
  }
  out
}

///|
fn engine_custom(
  infos : Array[RuleInfo],
  custom : Array[Rule],
) -> Result[Array[RuleInfo], LintError] {
  let out = infos.copy()
  let occupied : Map[String, Bool] = Map([])
  for info in infos {
    for name in engine_names(info) {
      occupied[name] = true
    }
  }
  for rule in custom {
    let info = rule.info
    let names = [info.id, ..info.aliases].map(s => s.to_upper())
    if info.id == "" || info.description == "" {
      return Err(InvalidConfig("custom rules need a name and description"))
    }
    for name in names {
      if occupied.contains(name) || name == "DEFAULT" {
        return Err(
          InvalidConfig("duplicate or reserved custom rule name: " + name),
        )
      }
      if name.to_array().any(c => @ucd.is_white_space(c)) {
        return Err(InvalidConfig("custom rule names cannot contain whitespace"))
      }
      occupied[name] = true
    }
    out.push({ ..info, id: info.id.to_upper(), })
  }
  Ok(out)
}

///|
/// Lint a source snapshot. The engine and all built-in rule checks run in MoonBit.
/// Configuration keys are case-insensitive IDs, aliases or tags; later keys win.
pub fn lint_report(
  source : String,
  config~ : @json.Json = @json.Json::empty_object(),
  custom_rules~ : Array[Rule] = [],
  no_inline_config~ : Bool = false,
) -> Result[LintReport, LintError] {
  if source.length() > 2097152 {
    return Err(InvalidInput("source exceeds 2,097,152 UTF-16 code units"))
  }
  // The reference excludes an initial byte-order mark from diagnostic columns.
  let source = if source.has_prefix("\u{feff}") {
    syn_slice(source, 1, source.length())
  } else {
    source
  }
  let infos = match engine_custom(rules(), custom_rules) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let mut config = config
  if !no_inline_config {
    for directive in engine_directives(source) {
      if directive.action == "configure-file" {
        let parsed = Some(@json.parse(directive.parameter)) catch { _ => None }
        if parsed is Some(Object(m)) && config is Object(base) {
          let merged = base.copy()
          for k, v in m {
            merged[k] = v
          }
          config = @json.Json::object(merged)
        }
      }
    }
  }
  let state = match engine_config(infos, config) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let original_lines = fix_lines(source)
  let doc = parse(source)
  let directives = original_lines.map(line => {
    if no_inline_config {
      []
    } else {
      engine_directives(line)
    }
  })
  let mut current = state.enabled
  for line in directives {
    for d in line {
      if d.action == "disable-file" || d.action == "enable-file" {
        current = engine_toggle(current, d, infos)
      }
    }
  }
  let mut captured = state.enabled
  let per_line = []
  for line in directives {
    for d in line {
      match d.action {
        "capture" => captured = current
        "restore" => current = captured
        "disable" | "enable" => current = engine_toggle(current, d, infos)
        _ => ()
      }
    }
    per_line.push(current)
  }
  for index, line in directives {
    for d in line {
      let target = index + (if d.action == "disable-next-line" { 1 } else { 0 })
      if (d.action == "disable-line" || d.action == "disable-next-line") &&
        target < per_line.length() {
        per_line[target] = engine_toggle(per_line[target], d, infos)
      }
    }
  }
  let out : Array[Finding] = []
  for info in infos {
    if !per_line.any(line => line.get(info.id).unwrap_or(false)) {
      continue
    }
    let options = state.options
      .get(info.id)
      .unwrap_or(@json.Json::empty_object())
    let mut findings : Array[Finding] = []
    if custom_rules
      .iter()
      .find_first(rule => rule.info.id.to_upper() == info.id)
      is Some(rule) {
      findings = (rule.check)(doc, options)
    } else {
      findings = rules_block(doc, info.id, options)
      findings.append(rules_inline(doc, info.id, options))
    }
    for f in findings {
      if f.line < 1 ||
        f.line > doc.lines.length() ||
        f.column < 1 ||
        f.length < 0 ||
        f.column - 1 > original_lines[f.line - 1].length() ||
        f.length > original_lines[f.line - 1].length() - (f.column - 1) {
        return Err(
          InvalidFinding(info.id + ": diagnostic is outside its source line"),
        )
      }
      if per_line[f.line - 1].get(info.id).unwrap_or(false) {
        out.push({ ..f, rule: info.id, })
      }
    }
  }
  // Stable ordering matches the reference: rule ID, line, then emission order.
  let indexed = out.mapi((i, value) => (i, value))
  indexed.sort_by((a, b) => {
    let order = a.1.rule.compare(b.1.rule)
    if order != 0 {
      order
    } else if a.1.line != b.1.line {
      a.1.line - b.1.line
    } else {
      a.0 - b.0
    }
  })
  Ok({ findings: indexed.map(pair => pair.1), severities: state.severities, })
}

///|
/// Convenience API returning diagnostics; use lint_report to retain severities.
pub fn lint(
  source : String,
  config~ : @json.Json = @json.Json::empty_object(),
  custom_rules~ : Array[Rule] = [],
  no_inline_config~ : Bool = false,
) -> Result[Array[Finding], LintError] {
  lint_report(source, config~, custom_rules~, no_inline_config~).map(report => {
    report.findings
  })
}
