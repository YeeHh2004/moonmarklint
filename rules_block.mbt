///|
/// Block rules follow markdownlint 0.42.2 (David Anson, MIT). Syntax context
/// comes from the CommonMark adapter; source scans retain UTF-16 fix positions.
fn block_slice(text : String, start : Int32, end : Int32) -> String {
  text.clamped_view(start~, end~).to_owned()
}

///|
fn block_line(doc : Document, line : Int32) -> String {
  if line < 1 || line > doc.lines.length() {
    ""
  } else {
    doc.lines[line - 1]
  }
}

///|
fn block_end(token : Token) -> Int32 {
  if token.end.column == 1 && token.end.line > token.start.line {
    token.end.line - 1
  } else {
    token.end.line
  }
}

///|
fn block_space(c : UInt16) -> Bool {
  c == 32 || c == 9
}

///|
fn block_context(
  text : String,
  end~ : Bool = false,
  both~ : Bool = false,
) -> String {
  let text = text
    .replace_all(old="\r\n", new="\\n")
    .replace_all(old="\r", new="\\n")
    .replace_all(old="\n", new="\\n")
  if text.length() <= 30 {
    text
  } else if both {
    block_slice(text, 0, 15) +
    "..." +
    block_slice(text, text.length() - 15, text.length())
  } else if end {
    "..." + block_slice(text, text.length() - 30, text.length())
  } else {
    block_slice(text, 0, 30) + "..."
  }
}

///|
fn block_emit(
  out : Array[Finding],
  rule : String,
  line : Int32,
  column~ : Int32 = 1,
  length~ : Int32 = 0,
  detail~ : String? = None,
  context~ : String? = None,
  fix~ : Fix? = None,
) -> Unit {
  out.push({ rule, line, column, length, detail, context, fix, })
}

///|
fn block_detail(
  expected : String,
  actual : String,
  suffix~ : String = "",
) -> String {
  "Expected: " +
  expected +
  "; Actual: " +
  actual +
  (if suffix.is_empty() { "" } else { "; " + suffix })
}

///|
fn block_children(token : Token, kinds : Array[String]) -> Array[Token] {
  token.children.filter(t => kinds.contains(t.kind))
}

///|
fn block_heading_level(token : Token) -> Int32 {
  for child in token.children {
    if child.kind == "atxHeadingSequence" {
      return @cmp.minimum(6, child.text.length())
    }
    if child.kind == "setextHeadingLineSequence" ||
      child.kind == "setextHeadingLine" {
      return if child.text.has_prefix("-") { 2 } else { 1 }
    }
  }
  1
}

///|
fn block_heading_style(token : Token) -> String {
  if token.kind == "setextHeading" {
    "setext"
  } else if block_children(token, ["atxHeadingSequence"]).length() > 1 {
    "atx_closed"
  } else {
    "atx"
  }
}

///|
fn block_heading_text(token : Token) -> String {
  let parts : Array[String] = []
  for text in block_children(token, ["atxHeadingText", "setextHeadingText"]) {
    if text.children.is_empty() {
      parts.push(text.text)
    } else {
      for child in text.children {
        if child.kind != "htmlText" {
          parts.push(child.text)
        }
      }
    }
  }
  parts
  .join("")
  .replace_all(old="\r\n", new=" ")
  .replace_all(old="\r", new=" ")
  .replace_all(old="\n", new=" ")
  .trim()
  .to_owned()
}

///|
fn block_blank(line : String) -> Bool {
  let mut text = line
  // An HTML comment (including a comment spanning this line) is blank context.
  while true {
    match text.find("<!--") {
      Some(start) =>
        match block_slice(text, start + 4, text.length()).find("-->") {
          Some(end) =>
            text = block_slice(text, 0, start) +
              block_slice(text, start + 4 + end + 3, text.length())
          None => {
            text = block_slice(text, 0, start)
            break
          }
        }
      None => break
    }
  }
  match text.find("-->") {
    Some(end) => text = block_slice(text, end + 3, text.length())
    None => ()
  }
  text.replace_all(old=">", new="").trim().is_empty()
}

///|
fn block_front_title(doc : Document, options : @json.Json) -> Bool {
  let pattern = option_string(
    options, "front_matter_title", "^\\s*\"?title\"?\\s*[:=]",
  )
  !pattern.is_empty() &&
  doc.front_matter_lines.any(line => {
    regex_matches(pattern, line, ignore_case=true)
  })
}

///|
fn block_mark(mask : Array[Bool], start : Int32, end : Int32) -> Unit {
  for line in @cmp.maximum(1, start)..<@cmp.minimum(mask.length(), end + 1) {
    mask[line] = true
  }
}

///|
fn block_code_mask(doc : Document, interior~ : Bool = false) -> Array[Bool] {
  let mask = Array::make(doc.lines.length() + 1, false)
  for token in tokens_of(doc, ["codeFenced", "codeIndented"]) {
    if interior && token.kind == "codeFenced" {
      let fences = block_children(token, ["codeFencedFence"])
      let end = if fences.length() > 1 {
        fences[1].start.line - 1
      } else {
        block_end(token)
      }
      block_mark(mask, token.start.line + 1, end)
    } else {
      block_mark(mask, token.start.line, block_end(token))
    }
  }
  mask
}

///|
fn block_prefix(doc : Document, line : Int32) -> String {
  // The quote markers survive insertion; spaces after the last marker do not.
  let prefixes = tokens_of(doc, ["blockQuotePrefix", "linePrefix"]).filter(t => {
    t.start.line == line
  })
  let mut text = prefixes.map(t => t.text).join("")
  let raw = block_line(doc, line)
  let mut first_quote = 0
  while first_quote < raw.length() && block_space(raw[first_quote]) {
    first_quote += 1
  }
  if first_quote < raw.length() && raw[first_quote] == 62 {
    let leading = block_slice(raw, 0, first_quote)
    if !leading.is_empty() && !text.has_prefix(leading) {
      text = leading + text
    }
  }
  text.trim_end().to_owned() + "\n"
}

///|
fn block_non_content(kind : String) -> Bool {
  [
    "blockQuoteMarker", "blockQuotePrefix", "blockQuotePrefixWhitespace", "gfmFootnoteDefinitionIndent",
    "lineEnding", "lineEndingBlank", "linePrefix", "listItemIndent", "undefinedReference",
    "undefinedReferenceCollapsed", "undefinedReferenceFull", "undefinedReferenceShortcut",
  ].contains(kind)
}

///|
fn block_html_comment(token : Token) -> Bool {
  let text = token.text.trim().to_owned()
  token.kind == "htmlFlow" &&
  text.has_prefix("<!--") &&
  text.has_suffix("-->") &&
  !text.has_prefix("<!-->") &&
  !text.has_prefix("<!--->") &&
  !text.has_suffix("--->")
}

///|
fn block_list_prefixes(token : Token) -> Array[Token] {
  block_children(token, ["listItemPrefix"])
}

///|
fn block_adjust(
  line : Int32,
  column : Int32,
  actual : Int32,
  expected : Int32,
) -> Fix {
  {
    line,
    column: column + @cmp.minimum(actual, expected),
    delete_count: @cmp.maximum(0, actual - expected),
    insert_text: String::make(@cmp.maximum(0, expected - actual), ' '),
  }
}

///|
fn block_number(text : String) -> Int32 {
  let mut n = 0
  for i in 0..<text.length() {
    let c = text[i].to_int()
    if c < 48 || c > 57 {
      break
    }
    n = @cmp.minimum(1000000000, n * 10 + c - 48)
  }
  n
}

///|
fn block_option_level(
  options : @json.Json,
  key : String,
  level : Int32,
  fallback : Int32,
) -> Int32 {
  match options {
    Object(m) =>
      match m.get(key) {
        Some(Number(n, ..)) => n.to_int()
        Some(Array(a)) if level > 0 && level <= a.length() =>
          match a[level - 1] {
            Number(n, ..) => n.to_int()
            _ => fallback
          }
        _ => fallback
      }
    _ => fallback
  }
}

///|
fn block_fence_prefix(line : String) -> String? {
  let chars = []
  let mut found = false
  for i in 0..<line.length() {
    if line[i] == 96 || line[i] == 126 {
      found = true
      break
    }
    chars.push(if line[i] == 62 { ">" } else { " " })
  }
  if found {
    Some(chars.join("").trim().to_owned() + "\n")
  } else {
    None
  }
}

///|
fn block_last_content(token : Token) -> Token {
  let meaningful = token.children.filter(t => !block_non_content(t.kind))
  if meaningful.is_empty() {
    token
  } else {
    block_last_content(meaningful[meaningful.length() - 1])
  }
}

///|
fn block_docfx(token : Token) -> Bool {
  let text = block_heading_text(token)
  regex_matches("^\\[.*\\]\\(#tab/[^)]+\\)$", text)
}

///|
fn rules_block(
  doc : Document,
  rule : String,
  options : @json.Json,
) -> Array[Finding] {
  let out : Array[Finding] = []
  let headings = tokens_of(doc, ["atxHeading", "setextHeading"])
  let lists = tokens_of(doc, ["listOrdered", "listUnordered"])
  match rule {
    "MD001" => {
      let mut previous = if block_front_title(doc, options) { 1 } else { 100 }
      for heading in headings {
        let level = block_heading_level(heading)
        if level > previous + 1 {
          block_emit(
            out,
            rule,
            heading.start.line,
            detail=Some(block_detail("h\{previous + 1}", "h\{level}")),
          )
        }
        previous = level
      }
    }
    "MD003" => {
      let configured = option_string(options, "style", "consistent")
      let mut expected = configured
      for heading in headings {
        let actual = block_heading_style(heading)
        if expected == "consistent" {
          expected = actual
        }
        let expected = if expected == "setext_with_atx" ||
          expected == "setext_with_atx_closed" {
          if block_heading_level(heading) <= 2 {
            "setext"
          } else if expected == "setext_with_atx" {
            "atx"
          } else {
            "atx_closed"
          }
        } else {
          expected
        }
        if expected != actual {
          block_emit(
            out,
            rule,
            heading.start.line,
            detail=Some(block_detail(expected, actual)),
          )
        }
      }
    }
    "MD004" => {
      let configured = option_string(options, "style", "consistent")
      let mut consistent = ""
      let nesting_styles : Array[String] = []
      for list in lists {
        if list.kind != "listUnordered" {
          continue
        }
        let mut depth = 0
        let mut ancestor = parent_of_type(doc, list, [
          "listOrdered", "listUnordered",
        ])
        while ancestor is Some(parent) {
          depth += 1
          ancestor = parent_of_type(doc, parent, [
            "listOrdered", "listUnordered",
          ])
        }
        for prefix in block_list_prefixes(list) {
          for marker in block_children(prefix, ["listItemMarker"]) {
            let actual = if marker.text == "+" {
              "plus"
            } else if marker.text == "*" {
              "asterisk"
            } else {
              "dash"
            }
            if consistent.is_empty() {
              consistent = actual
            }
            while nesting_styles.length() <= depth {
              nesting_styles.push("")
            }
            if nesting_styles[depth].is_empty() {
              let prev = if depth == 0 { "" } else { nesting_styles[depth - 1] }
              nesting_styles[depth] = if actual != prev {
                actual
              } else if prev == "dash" {
                "plus"
              } else if prev == "plus" {
                "asterisk"
              } else {
                "dash"
              }
            }
            let expected = if configured == "consistent" {
              consistent
            } else if configured == "sublist" {
              nesting_styles[depth]
            } else if ["dash", "plus", "asterisk"].contains(configured) {
              configured
            } else {
              "dash"
            }
            if actual != expected {
              let replacement = if expected == "plus" {
                "+"
              } else if expected == "asterisk" {
                "*"
              } else {
                "-"
              }
              block_emit(
                out,
                rule,
                marker.start.line,
                column=marker.start.column,
                length=marker.text.length(),
                detail=Some(block_detail(expected, actual)),
                fix=Some({
                  line: marker.start.line,
                  column: marker.start.column,
                  delete_count: marker.text.length(),
                  insert_text: replacement,
                }),
              )
            }
          }
        }
      }
    }
    "MD005" =>
      for list in lists {
        let expected = list.start.column - 1
        let prefixes = block_list_prefixes(list)
        let mut expected_end = -1
        let mut end_matching = false
        for prefix in prefixes {
          let actual = prefix.start.column - 1
          let actual_end = prefix.start.column + prefix.text.trim().length() - 1
          if expected_end < 0 {
            expected_end = actual_end
          }
          if actual != expected || end_matching {
            if list.kind == "listOrdered" && actual_end == expected_end {
              end_matching = true
              continue
            }
            let detail = if end_matching {
              block_detail("(\{expected_end})", "(\{actual_end})")
            } else {
              block_detail(expected.to_string(), actual.to_string())
            }
            block_emit(
              out,
              rule,
              prefix.start.line,
              length=@cmp.maximum(0, prefix.end.column - 1),
              detail=Some(detail),
              fix=if list.kind == "listOrdered" {
                Some(
                  block_adjust(
                    prefix.start.line,
                    1,
                    actual,
                    if end_matching {
                      actual + expected_end - actual_end
                    } else {
                      expected
                    },
                  ),
                )
              } else {
                None
              },
            )
          }
        }
      }
    "MD007" => {
      let indent = @cmp.maximum(0, option_int(options, "indent", 2))
      let start = if option_bool(options, "start_indented", false) {
        @cmp.maximum(0, option_int(options, "start_indent", indent))
      } else {
        0
      }
      let quote_adjustments : Map[Int32, Int32] = Map([])
      for quote in tokens_of(doc, ["blockQuotePrefix"]) {
        quote_adjustments[quote.start.line] = @cmp.maximum(
          quote_adjustments.get(quote.start.line).unwrap_or(0),
          quote.end.column - 1,
        )
      }
      for list in lists {
        if list.kind != "listUnordered" {
          continue
        }
        let mut nesting = 0
        let mut skip = false
        let mut ancestor = parent_of_type(doc, list, [
          "blockQuote", "listOrdered", "listUnordered",
        ])
        while ancestor is Some(parent) {
          if parent.kind == "blockQuote" {
            break
          }
          if parent.kind == "listOrdered" {
            skip = true
            break
          }
          nesting += 1
          ancestor = parent_of_type(doc, parent, [
            "blockQuote", "listOrdered", "listUnordered",
          ])
        }
        if skip {
          continue
        }
        let expected = start +
          nesting * indent +
          (if parent_of_type(doc, list, ["gfmFootnoteDefinition"]) is Some(_) {
            4
          } else {
            0
          })
        for prefix in block_list_prefixes(list) {
          let base = quote_adjustments.get(prefix.start.line).unwrap_or(0)
          let actual = prefix.start.column - 1 - base
          if actual != expected {
            block_emit(
              out,
              rule,
              prefix.start.line,
              length=@cmp.maximum(0, prefix.end.column - 1),
              detail=Some(
                block_detail(expected.to_string(), actual.to_string()),
              ),
              fix=Some({
                line: prefix.start.line,
                column: base + 1,
                delete_count: @cmp.maximum(0, actual - expected),
                insert_text: String::make(
                  @cmp.maximum(0, expected - actual),
                  ' ',
                ),
              }),
            )
          }
        }
      }
    }
    "MD009" => {
      let br = option_int(options, "br_spaces", 2)
      let allowed = if br >= 2 { br } else { 0 }
      let code = if option_bool(options, "code_blocks", false) {
        Array::make(doc.lines.length() + 1, false)
      } else {
        block_code_mask(doc, interior=true)
      }
      let strict = option_bool(options, "strict", false)
      let breaks = Array::make(doc.lines.length() + 1, false)
      for paragraph in tokens_of(doc, ["paragraph"]) {
        block_mark(breaks, paragraph.start.line, block_end(paragraph) - 1)
      }
      for inline in tokens_of(doc, ["codeText"]) {
        for line in inline.start.line..<block_end(inline) {
          if line > 0 && line < breaks.length() {
            breaks[line] = false
          }
        }
      }
      let list_blank = option_bool(options, "list_item_empty_lines", false)
      let list_allowed = Array::make(doc.lines.length() + 1, false)
      if list_blank {
        for list in lists {
          block_mark(list_allowed, list.start.line, block_end(list))
          let mut trailing_indent = true
          let mut j = list.children.length() - 1
          while j >= 0 {
            let child = list.children[j]
            if child.kind == "listItemPrefix" {
              trailing_indent = true
            } else if child.kind == "listItemIndent" && trailing_indent {
              if child.start.line > 0 &&
                child.start.line < list_allowed.length() {
                list_allowed[child.start.line] = false
              }
            } else if child.kind == "content" || child.kind == "paragraph" {
              trailing_indent = false
            }
            j -= 1
          }
        }
      }
      for i in 0..<doc.lines.length() {
        let line = doc.lines[i]
        let count = line.length() - line.trim_end().length()
        if count > 0 &&
          !code[i + 1] &&
          !list_allowed[i + 1] &&
          (count != allowed || (strict && !breaks[i + 1])) {
          block_emit(
            out,
            rule,
            i + 1,
            column=line.length() - count + 1,
            length=count,
            detail=Some(
              block_detail(
                if allowed > 0 {
                  "0 or \{allowed}"
                } else {
                  "0"
                },
                count.to_string(),
              ),
            ),
            fix=Some({
              line: i + 1,
              column: line.length() - count + 1,
              delete_count: count,
              insert_text: "",
            }),
          )
        }
      }
    }
    "MD010" => {
      let include_code = option_bool(options, "code_blocks", true)
      let ignored = option_strings(options, "ignore_code_languages").map(
        lowercase,
      )
      let excluded : Array[(Int32, Int32, Int32, Int32)] = []
      for code in tokens_of(doc, ["codeFenced", "codeIndented", "codeText"]) {
        if include_code && (code.kind != "codeFenced" || ignored.is_empty()) {
          continue
        }
        if code.kind == "codeFenced" {
          let infos : Array[Token] = []
          for fence in block_children(code, ["codeFencedFence"]) {
            infos.append(block_children(fence, ["codeFencedFenceInfo"]))
          }
          if !ignored.is_empty() &&
            !infos.all(t => ignored.contains(lowercase(t.text))) {
            continue
          }
          excluded.push(
            (code.start.line + 1, 0, block_end(code) - 1, 2147483647),
          )
        } else if code.kind == "codeIndented" {
          // The semantic content begins after indentation, but the indentation
          // itself is part of the code block and must also be excluded.
          excluded.push((code.start.line, 0, block_end(code), 2147483647))
        } else {
          excluded.push(
            (
              code.start.line,
              code.start.column,
              block_end(code),
              code.end.column,
            ),
          )
        }
      }
      let spaces = @cmp.maximum(0, option_int(options, "spaces_per_tab", 1))
      for i in 0..<doc.lines.length() {
        let line = doc.lines[i]
        let mut pos = 0
        while pos < line.length() {
          if line[pos] != 9 {
            pos += 1
            continue
          }
          let start = pos
          while pos < line.length() && line[pos] == 9 {
            pos += 1
          }
          if excluded.any(range => {
              let (first_line, first_col, last_line, last_col) = range
              i + 1 >= first_line &&
              i + 1 <= last_line &&
              (i + 1 != first_line || pos >= first_col) &&
              (i + 1 != last_line || start + 1 <= last_col)
            }) {
            continue
          }
          block_emit(
            out,
            rule,
            i + 1,
            column=start + 1,
            length=pos - start,
            detail=Some("Column: \{start + 1}"),
            fix=Some({
              line: i + 1,
              column: start + 1,
              delete_count: pos - start,
              insert_text: String::make(
                (pos - start) * @cmp.minimum(spaces, 1024),
                ' ',
              ),
            }),
          )
        }
      }
    }
    "MD012" => {
      let maximum = @cmp.maximum(0, option_int(options, "maximum", 1))
      let code = block_code_mask(doc)
      let mut count = 0
      for i in 0..<doc.lines.length() {
        if i < doc.front_matter_lines.length() {
          count = 0
          continue
        }
        count = if !code[i + 1] && doc.lines[i].trim().is_empty() {
          count + 1
        } else {
          0
        }
        if count > maximum {
          block_emit(
            out,
            rule,
            i + 1,
            detail=Some(block_detail(maximum.to_string(), count.to_string())),
            fix=Some({
              line: i + 1,
              column: 1,
              delete_count: -1,
              insert_text: "",
            }),
          )
        }
      }
    }
    "MD013" => {
      let normal = option_int(options, "line_length", 80)
      let heading_max = option_int(options, "heading_line_length", normal)
      let code_max = option_int(options, "code_block_line_length", normal)
      let strict = option_bool(options, "strict", false)
      let stern = option_bool(options, "stern", false)
      let code = block_code_mask(doc)
      let heading_mask = Array::make(doc.lines.length() + 1, false)
      let table_mask = Array::make(doc.lines.length() + 1, false)
      let definition_mask = Array::make(doc.lines.length() + 1, false)
      for t in headings {
        block_mark(heading_mask, t.start.line, block_end(t))
      }
      for t in tokens_of(doc, ["table"]) {
        block_mark(table_mask, t.start.line, block_end(t))
      }
      for t in tokens_of(doc, ["definition"]) {
        block_mark(definition_mask, t.start.line, block_end(t))
      }
      let data_lines = Array::make(doc.lines.length() + 1, false)
      let link_lines = Array::make(doc.lines.length() + 1, false)
      for paragraph in tokens_of(doc, ["paragraph"]) {
        for t in block_children(paragraph, ["data"]) {
          block_mark(data_lines, t.start.line, block_end(t))
        }
      }
      for t in tokens_of(doc, ["link", "image", "autolink", "literalAutolink"]) {
        block_mark(link_lines, t.start.line, block_end(t))
      }
      for i in 0..<doc.lines.length() {
        let line = doc.lines[i]
        let n = i + 1
        let limit = if heading_mask[n] {
          heading_max
        } else if code[n] {
          code_max
        } else {
          normal
        }
        if limit <= 0 ||
          definition_mask[n] ||
          (code[n] && !option_bool(options, "code_blocks", true)) ||
          (heading_mask[n] && !option_bool(options, "headings", true)) ||
          (table_mask[n] && !option_bool(options, "tables", true)) {
          continue
        }
        let mut checked = line.length()
        if !strict && !stern {
          let mut start = line.length()
          while start > 0 && !block_space(line[start - 1]) {
            start -= 1
          }
          checked = start + 1
        }
        let exempt = !strict &&
          (
            (stern && regex_matches("^(?:[#>\\s]*\\s)?\\S*$", line)) ||
            (link_lines[n] && !data_lines[n])
          )
        if checked > limit && line.length() > limit && !exempt {
          block_emit(
            out,
            rule,
            n,
            column=limit + 1,
            length=line.length() - limit,
            detail=Some(
              block_detail(limit.to_string(), line.length().to_string()),
            ),
          )
        }
      }
    }
    "MD014" =>
      for code in tokens_of(doc, ["codeFenced", "codeIndented"]) {
        let values = block_children(code, ["codeFlowValue"]).filter(t => {
          !t.text.is_empty()
        })
        if values.is_empty() ||
          !values.all(t => regex_matches("^\\s*\\$\\s+", t.text)) {
          continue
        }
        for t in values {
          let mut p = 0
          while p < t.text.length() && block_space(t.text[p]) {
            p += 1
          }
          let start = p
          p += 1
          while p < t.text.length() && block_space(t.text[p]) {
            p += 1
          }
          block_emit(
            out,
            rule,
            t.start.line,
            column=t.start.column + start,
            length=p - start,
            context=Some(block_context(t.text)),
            fix=Some({
              line: t.start.line,
              column: t.start.column + start,
              delete_count: p - start,
              insert_text: "",
            }),
          )
        }
      }
    "MD018" | "MD020" => {
      let excluded = block_code_mask(doc)
      for t in tokens_of(doc, ["htmlFlow", "mathFlow"]) {
        block_mark(excluded, t.start.line, block_end(t))
      }
      for i in 0..<doc.lines.length() {
        if excluded[i + 1] {
          continue
        }
        let line = doc.lines[i]
        if rule == "MD018" {
          if regex_matches("^#+[^# \\t]", line) &&
            !regex_matches("#\\s*$", line) &&
            !line.has_prefix("#️⃣") {
            let mut hashes = 0
            while hashes < line.length() && line[hashes] == 35 {
              hashes += 1
            }
            block_emit(
              out,
              rule,
              i + 1,
              length=hashes + 1,
              context=Some(block_context(line.trim().to_owned())),
              fix=Some({
                line: i + 1,
                column: hashes + 1,
                delete_count: 0,
                insert_text: " ",
              }),
            )
          }
        } else {
          let trimmed = line.trim_end().to_owned()
          let mut left = 0
          while left < trimmed.length() && trimmed[left] == 35 {
            left += 1
          }
          let mut right = trimmed.length()
          while right > left && trimmed[right - 1] == 35 {
            right -= 1
          }
          if left == 0 || right == trimmed.length() {
            continue
          }
          let mut escaped = false
          if right > left &&
            trimmed[right - 1] == 92 &&
            trimmed.length() - right >= 2 {
            escaped = true
            right -= 1
          }
          let mut a = left
          while a < right && block_space(trimmed[a]) {
            a += 1
          }
          let mut b = right
          while b > a && block_space(trimmed[b - 1]) {
            b -= 1
          }
          let content = block_slice(trimmed, a, b)
          if content.is_empty() ||
            content.contains("#") ||
            content.has_suffix("\\") {
            continue
          }
          let bad_left = a == left
          let bad_right = b == right || escaped
          if bad_left || bad_right {
            let close = block_slice(
              trimmed,
              if escaped {
                right + 2
              } else {
                right
              },
              trimmed.length(),
            )
            let replacement = block_slice(trimmed, 0, left) +
              " " +
              content +
              " " +
              (if escaped { "\\# " } else { "" }) +
              close
            let column = if bad_left {
              1
            } else {
              trimmed.length() - close.length()
            }
            block_emit(
              out,
              rule,
              i + 1,
              column~,
              length=if bad_left { left + 1 } else { close.length() + 1 },
              context=Some(
                block_context(
                  line.trim().to_owned(),
                  end=bad_right,
                  both=bad_left && bad_right,
                ),
              ),
              fix=Some({
                line: i + 1,
                column: 1,
                delete_count: line.length(),
                insert_text: replacement,
              }),
            )
          }
        }
      }
    }
    "MD019" | "MD021" =>
      for heading in headings {
        let sequences = block_children(heading, ["atxHeadingSequence"])
        let closed = sequences.length() > 1
        if sequences.is_empty() ||
          (rule == "MD019" && closed) ||
          (rule == "MD021" && !closed) {
          continue
        }
        let line = block_line(doc, heading.start.line)
        for index in 0..<sequences.length() {
          let sequence = sequences[index]
          let mut a = if index == 0 {
            sequence.end.column - 1
          } else {
            sequence.start.column - 1
          }
          let mut b = a
          if index == 0 {
            while b < line.length() && block_space(line[b]) {
              b += 1
            }
          } else {
            while a > 0 && block_space(line[a - 1]) {
              a -= 1
            }
          }
          if b - a > 1 {
            let column = a + 2
            block_emit(
              out,
              rule,
              heading.start.line,
              column~,
              length=b - a - 1,
              context=Some(
                block_context(heading.text.trim().to_owned(), end=index > 0),
              ),
              fix=Some({
                line: heading.start.line,
                column,
                delete_count: b - a - 1,
                insert_text: "",
              }),
            )
          }
        }
      }
    "MD022" =>
      for heading in headings {
        let level = block_heading_level(heading)
        let include_front = option_bool(options, "include_front_matter", false)
        for side in 0..<2 {
          let expected = block_option_level(
            options,
            if side == 0 {
              "lines_above"
            } else {
              "lines_below"
            },
            level,
            1,
          )
          if expected < 0 {
            continue
          }
          let mut count = 0
          for n in 1..<=expected {
            let line = if side == 0 {
              heading.start.line - n
            } else {
              block_end(heading) + n
            }
            let text = if include_front &&
              line > 0 &&
              line <= doc.front_matter_lines.length() {
              doc.front_matter_lines[line - 1]
            } else {
              block_line(doc, line)
            }
            if !block_blank(text) {
              break
            }
            count += 1
          }
          if count < expected {
            let at = if side == 0 {
              heading.start.line
            } else {
              block_end(heading) + 1
            }
            let prefix_line = if side == 0 {
              heading.start.line - 1
            } else {
              at
            }
            block_emit(
              out,
              rule,
              heading.start.line,
              detail=Some(
                block_detail(
                  expected.to_string(),
                  count.to_string(),
                  suffix=if side == 0 { "Above" } else { "Below" },
                ),
              ),
              context=Some(
                block_line(doc, heading.start.line).trim().to_owned(),
              ),
              fix=Some({
                line: at,
                column: 1,
                delete_count: 0,
                insert_text: block_prefix(doc, prefix_line).repeat(
                  expected - count,
                ),
              }),
            )
          }
        }
      }
    "MD023" => {
      let relevant = tokens_of(doc, [
        "atxHeading", "setextHeading", "linePrefix",
      ])
      for i in 0..<(relevant.length() - 1) {
        let prefix = relevant[i]
        let heading = relevant[i + 1]
        if prefix.kind == "linePrefix" &&
          heading.kind != "linePrefix" &&
          prefix.start.line == heading.start.line {
          block_emit(
            out,
            rule,
            prefix.start.line,
            column=prefix.start.column,
            length=prefix.text.length(),
            context=Some(block_context(block_line(doc, prefix.start.line))),
            fix=Some({
              line: prefix.start.line,
              column: prefix.start.column,
              delete_count: prefix.text.length(),
              insert_text: "",
            }),
          )
        }
      }
    }
    "MD024" => {
      let siblings = option_bool(options, "siblings_only", false)
      let seen : Array[Map[String, Bool]] = []
      for _ in 0..<7 {
        seen.push(Map([]))
      }
      for heading in headings {
        let level = if siblings { block_heading_level(heading) } else { 0 }
        if siblings {
          for deeper in (level + 1)..<7 {
            seen[deeper].clear()
          }
        }
        let text = block_heading_text(heading)
        if seen[level].contains(text) {
          block_emit(
            out,
            rule,
            heading.start.line,
            context=Some(block_context(text)),
          )
        }
        seen[level][text] = true
      }
    }
    "MD025" => {
      let level = option_int(options, "level", 1)
      let matching = headings.filter(t => {
        block_heading_level(t) == level && !block_docfx(t)
      })
      if !matching.is_empty() {
        let front_title = block_front_title(doc, options)
        let first_index = doc.tokens
          .search_by(t => t.id == matching[0].id)
          .unwrap_or(@cmp.maximum(0, doc.tokens.length() - 1))
        let mut enabled = front_title
        if !enabled {
          enabled = true
          for i in 0..<first_index {
            if !block_non_content(doc.tokens[i].kind) &&
              !block_html_comment(doc.tokens[i]) {
              enabled = false
              break
            }
          }
        }
        if enabled {
          for i in (if front_title { 0 } else { 1 })..<matching.length() {
            block_emit(
              out,
              rule,
              matching[i].start.line,
              context=Some(block_context(block_heading_text(matching[i]))),
            )
          }
        }
      }
    }
    "MD026" => {
      let punctuation = option_string(
        options, "punctuation", ".,;:!。，；：！",
      )
      for heading in headings {
        for
          text in block_children(heading, [
            "atxHeadingText", "setextHeadingText",
          ]) {
          let raw = text.text
          if raw.is_empty() ||
            regex_matches(
              "&(?:#\\d+|#[xX][\\da-fA-F]+|[a-zA-Z]{2,31}|blk\\d{2}|emsp1[34]|frac\\d{2}|sup\\d|there4);$",
              raw,
            ) ||
            regex_matches(
              ":(?:[abmovx]|[-+]1|100|1234|(?:1st|2nd|3rd)_place_medal|8ball|clock\\d{1,4}|e-mail|non-potable_water|o2|t-rex|u5272|u5408|u55b6|u6307|u6708|u6709|u6e80|u7121|u7533|u7981|u7a7a|[a-z]{2,15}2?|[a-z]{1,14}(?:_[a-z\\d]{1,16})+):$",
              raw,
            ) {
            continue
          }
          let mut end = raw.length()
          let mut start = end
          while start > 0 &&
                punctuation.contains(block_slice(raw, start - 1, start)) {
            start -= 1
          }
          if start == end {
            continue
          }
          while start > 0 && block_space(raw[start - 1]) {
            start -= 1
          }
          let last_newline = raw.rev_find("\n")
          let base = match last_newline {
            Some(n) => n + 1
            None => 0
          }
          let column = if base > 0 {
            start - base + 1
          } else {
            text.start.column + start
          }
          end -= start
          block_emit(
            out,
            rule,
            block_end(text),
            column~,
            length=end,
            detail=Some(
              "Punctuation: '" + block_slice(raw, start, start + end) + "'",
            ),
            fix=Some({
              line: block_end(text),
              column,
              delete_count: end,
              insert_text: "",
            }),
          )
        }
      }
    }
    "MD027" => {
      let include_lists = option_bool(options, "list_items", true)
      let code = block_code_mask(doc)
      for quote in tokens_of(doc, ["blockQuotePrefix"]) {
        let line_number = quote.start.line
        if line_number < 1 || line_number >= code.length() || code[line_number] {
          continue
        }
        let line = block_line(doc, line_number)
        let marker = quote.start.column - 1
        if marker < 0 || marker >= line.length() || line[marker] != 62 {
          continue
        }
        let mut end = marker + 1
        while end < line.length() && block_space(line[end]) {
          end += 1
        }
        let spaces = end - marker - 1
        if spaces <= 1 {
          continue
        }
        let list_marker = match
          prefix_item_span(block_slice(line, end, line.length())) {
          Some((_, start, _, _)) => start == 0
          None => false
        }
        if list_marker && spaces >= 4 {
          continue
        }
        // Micromark exposes only indentation beyond the active list item's
        // content column as linePrefix. Reconstruct that ownership from list
        // item prefixes so blockquote continuation indentation is not reported.
        let mut current_list = -1
        let mut in_list = false
        for list in lists {
          if line_number < list.start.line || line_number > block_end(list) {
            continue
          }
          in_list = true
          for prefix in block_list_prefixes(list) {
            if prefix.start.line == line_number &&
              prefix.start.column - 1 == end {
              current_list = list.id
            }
          }
        }
        if !include_lists && in_list {
          continue
        }
        let mut allowed = 1
        for list in lists {
          if spaces == 2 {
            continue
          }
          if list.id == current_list ||
            line_number < list.start.line ||
            line_number > block_end(list) {
            continue
          }
          let mut active : Token? = None
          for prefix in block_list_prefixes(list) {
            if prefix.start.line <= line_number {
              active = Some(prefix)
            } else {
              break
            }
          }
          match active {
            Some(prefix) => {
              let indent = prefix.end.column - marker - 2
              if indent > allowed {
                allowed = indent
              }
            }
            None => ()
          }
        }
        if spaces <= allowed {
          continue
        }
        let start = marker + 1 + allowed
        let length = spaces - allowed
        block_emit(
          out,
          rule,
          line_number,
          column=start + 1,
          length~,
          context=Some(block_context(line)),
          fix=Some({
            line: line_number,
            column: start + 1,
            delete_count: length,
            insert_text: "",
          }),
        )
      }
    }
    "MD028" =>
      for quote in tokens_of(doc, ["blockQuote"]) {
        let siblings = if quote.parent_id >= 0 {
          doc.flat_tokens[quote.parent_id].children
        } else {
          doc.tokens
        }
        let index = siblings.search_by(t => t.id == quote.id)
        if index is Some(i) {
          let blanks : Array[Int32] = []
          for j in (i + 1)..<siblings.length() {
            let t = siblings[j]
            if t.kind == "lineEndingBlank" {
              blanks.push(t.start.line)
            } else if t.kind == "blockQuote" {
              for line in blanks {
                block_emit(out, rule, line)
              }
              break
            } else if !["lineEnding", "listItemIndent", "linePrefix"].contains(
                t.kind,
              ) {
              break
            }
          }
        }
      }
    "MD029" =>
      for list in lists {
        if list.kind != "listOrdered" {
          continue
        }
        let prefixes = block_list_prefixes(list)
        if prefixes.is_empty() {
          continue
        }
        let values = prefixes.map(p => block_children(p, ["listItemValue"]))
        if values.any(v => v.is_empty()) {
          continue
        }
        let first = block_number(values[0][0].text)
        let auto_ordered = values.length() > 1 &&
          (block_number(values[1][0].text) != 1 || first == 0)
        let configured = option_string(options, "style", "one_or_ordered")
        let style = if ["one", "ordered", "zero"].contains(configured) {
          configured
        } else if auto_ordered {
          "ordered"
        } else {
          "one"
        }
        let mut expected = if style == "zero" ||
          (style == "ordered" && auto_ordered && first == 0) {
          0
        } else {
          1
        }
        let aligned = prefixes.all(p => p.end.column == prefixes[0].end.column)
        let zero_padded = values.length() > 1 &&
          values[0][0].text.has_prefix("0")
        for i in 0..<prefixes.length() {
          let prefix = prefixes[i]
          let value = values[i][0]
          let actual = block_number(value.text)
          if actual != expected {
            let digits = expected.to_string()
            let replacement = if aligned {
              String::make(
                @cmp.maximum(0, value.text.length() - digits.length()),
                if zero_padded {
                  '0'
                } else {
                  ' '
                },
              ) +
              digits
            } else {
              digits
            }
            let suffix = if style == "zero" {
              "Style: 0/0/0"
            } else if style == "ordered" {
              "Style: 1/2/3"
            } else {
              "Style: 1/1/1"
            }
            block_emit(
              out,
              rule,
              prefix.start.line,
              column=prefix.start.column,
              length=prefix.end.column - prefix.start.column,
              detail=Some(
                block_detail(expected.to_string(), actual.to_string(), suffix~),
              ),
              fix=Some({
                line: value.start.line,
                column: value.start.column,
                delete_count: value.text.length(),
                insert_text: replacement,
              }),
            )
          }
          if style == "ordered" {
            expected += 1
          }
        }
      }
    "MD030" =>
      for list in lists {
        let prefixes = block_list_prefixes(list)
        let single = block_end(list) - list.start.line + 1 == prefixes.length()
        let key = (if list.kind == "listOrdered" { "ol_" } else { "ul_" }) +
          (if single { "single" } else { "multi" })
        let expected = @cmp.maximum(0, option_int(options, key, 1))
        for prefix in prefixes {
          for whitespace in block_children(prefix, ["listItemPrefixWhitespace"]) {
            let actual = whitespace.end.column - whitespace.start.column
            if actual != expected {
              block_emit(
                out,
                rule,
                prefix.start.line,
                column=prefix.start.column,
                length=prefix.end.column - prefix.start.column,
                detail=Some(
                  block_detail(expected.to_string(), actual.to_string()),
                ),
                fix=Some({
                  line: whitespace.start.line,
                  column: whitespace.start.column,
                  delete_count: actual,
                  insert_text: String::make(@cmp.minimum(expected, 1024), ' '),
                }),
              )
            }
          }
        }
      }
    "MD031" =>
      for code in tokens_of(doc, ["codeFenced"]) {
        if !option_bool(options, "list_items", true) &&
          parent_of_type(doc, code, ["listOrdered", "listUnordered"]) is Some(_) {
          continue
        }
        for side in 0..<2 {
          let line = if side == 0 { code.start.line } else { block_end(code) }
          let adjacent = if side == 0 { line - 1 } else { line + 1 }
          if !block_blank(block_line(doc, adjacent)) &&
            (side == 0 || !block_blank(block_line(doc, line))) {
            let fix = match block_fence_prefix(block_line(doc, line)) {
              Some(prefix) =>
                Some({
                  line: if side == 0 {
                    line
                  } else {
                    line + 1
                  },
                  column: 1,
                  delete_count: 0,
                  insert_text: prefix,
                })
              None => None
            }
            block_emit(
              out,
              rule,
              line,
              context=Some(
                block_context(block_line(doc, line).trim().to_owned()),
              ),
              fix~,
            )
          }
        }
      }
    "MD032" =>
      for list in lists {
        if parent_of_type(doc, list, [
            "listOrdered", "listUnordered", "htmlFlow",
          ])
          is Some(_) {
          continue
        }
        let mut end = block_end(block_last_content(list))
        while end > list.start.line && block_blank(block_line(doc, end)) {
          end -= 1
        }
        for side in 0..<2 {
          let line = if side == 0 { list.start.line } else { end }
          if !block_blank(
              block_line(doc, if side == 0 { line - 1 } else { line + 1 }),
            ) {
            block_emit(
              out,
              rule,
              line,
              context=Some(
                block_context(block_line(doc, line).trim().to_owned()),
              ),
              fix=Some({
                line: if side == 0 {
                  line
                } else {
                  line + 1
                },
                column: 1,
                delete_count: 0,
                insert_text: block_prefix(doc, line),
              }),
            )
          }
        }
      }
    "MD035" => {
      let mut expected = option_string(options, "style", "consistent")
        .trim()
        .to_owned()
      for hr in tokens_of(doc, ["thematicBreak"]) {
        let actual = hr.text.trim().to_owned()
        if expected == "consistent" {
          expected = actual
        }
        if expected != actual {
          block_emit(
            out,
            rule,
            hr.start.line,
            detail=Some(block_detail(expected, actual)),
          )
        }
      }
    }
    "MD036" => {
      let punctuation = option_string(
        options, "punctuation", ".,;:!?。，；：！？",
      )
      for paragraph in tokens_of(doc, ["paragraph"]) {
        if paragraph.parent_id >= 0 &&
          doc.flat_tokens[paragraph.parent_id].kind != "content" {
          continue
        }
        let children = paragraph.children.filter(t => {
          t.kind != "htmlText" &&
          !(t.kind == "data" && t.text.trim().is_empty())
        })
        if children.length() != 1 ||
          !["emphasis", "strong"].contains(children[0].kind) {
          continue
        }
        let emphasis = children[0]
        let mut data = emphasis.children
        let texts = block_children(emphasis, ["emphasisText", "strongText"])
        if texts.length() == 1 {
          data = texts[0].children
        }
        if data.length() == 1 && data[0].kind == "data" {
          let text = data[0].text
          if !text.is_empty() &&
            !punctuation.contains(
              block_slice(text, text.length() - 1, text.length()),
            ) {
            block_emit(
              out,
              rule,
              paragraph.start.line,
              context=Some(block_context(text)),
            )
          }
        }
      }
      let code = block_code_mask(doc)
      for line in 1..<=doc.lines.length() {
        if code[line] || out.any(finding => finding.line == line) {
          continue
        }
        let raw = table_original_line(doc, line).trim().to_owned()
        if !raw.has_prefix("<!--") {
          continue
        }
        let body = match raw.find("-->") {
          Some(end) => block_slice(raw, end + 3, raw.length()).trim().to_owned()
          None => continue
        }
        let marker = if body.has_prefix("**") && body.has_suffix("**") {
          "**"
        } else if body.has_prefix("__") && body.has_suffix("__") {
          "__"
        } else if body.has_prefix("*") && body.has_suffix("*") {
          "*"
        } else if body.has_prefix("_") && body.has_suffix("_") {
          "_"
        } else {
          continue
        }
        let text = block_slice(
          body,
          marker.length(),
          body.length() - marker.length(),
        )
        if !text.is_empty() &&
          !punctuation.contains(
            block_slice(text, text.length() - 1, text.length()),
          ) {
          block_emit(out, rule, line, context=Some(block_context(text)))
        }
      }
    }
    "MD040" => {
      let allowed = option_strings(options, "allowed_languages")
      for code in tokens_of(doc, ["codeFenced"]) {
        let fences = block_children(code, ["codeFencedFence"])
        if fences.is_empty() {
          continue
        }
        let opening = fences[0]
        let info = block_children(opening, ["codeFencedFenceInfo"])
        if info.is_empty() {
          block_emit(
            out,
            rule,
            opening.start.line,
            context=Some(block_context(opening.text)),
          )
        } else if !allowed.is_empty() && !allowed.contains(info[0].text) {
          block_emit(
            out,
            rule,
            opening.start.line,
            detail=Some("\"" + info[0].text + "\" is not allowed"),
          )
        }
        if option_bool(options, "language_only", false) &&
          !block_children(opening, ["codeFencedFenceMeta"]).is_empty() {
          block_emit(
            out,
            rule,
            opening.start.line,
            detail=Some(
              "Info string contains more than language: \"" +
              opening.text +
              "\"",
            ),
          )
        }
      }
    }
    "MD041" => {
      if block_front_title(doc, options) {
        return out
      }
      let level = option_int(options, "level", 1)
      let allow = option_bool(options, "allow_preamble", false)
      for token in doc.tokens {
        if block_non_content(token.kind) || block_html_comment(token) {
          continue
        }
        let heading = ["atxHeading", "setextHeading"].contains(token.kind)
        let html_heading = token.kind == "htmlFlow" &&
          regex_matches("^\\s*<h[1-6](?:\\s|>)", token.text, ignore_case=true)
        if heading || html_heading {
          let valid = if heading {
            block_heading_level(token) == level
          } else {
            regex_matches(
              "^\\s*<h\{level}(?:\\s|>)",
              token.text,
              ignore_case=true,
            )
          }
          if !valid {
            block_emit(
              out,
              rule,
              token.start.line,
              context=Some(block_context(block_line(doc, token.start.line))),
            )
          }
          break
        } else if !allow {
          block_emit(
            out,
            rule,
            token.start.line,
            context=Some(block_context(block_line(doc, token.start.line))),
          )
          break
        }
      }
    }
    "MD043" => block_required_headings(doc, headings, options, out)
    "MD046" => {
      let mut expected = option_string(options, "style", "consistent")
      for token in tokens_of(doc, ["codeFenced", "codeIndented"]) {
        let actual = if token.kind == "codeFenced" {
          "fenced"
        } else {
          "indented"
        }
        if expected == "consistent" {
          expected = actual
        }
        if expected != actual {
          block_emit(
            out,
            rule,
            token.start.line,
            detail=Some(block_detail(expected, actual)),
          )
        }
      }
    }
    "MD047" =>
      if !doc.lines.is_empty() {
        let line = doc.lines[doc.lines.length() - 1]
        if !block_blank(line) {
          block_emit(
            out,
            rule,
            doc.lines.length(),
            column=line.length(),
            length=1,
            fix=Some({
              line: doc.lines.length(),
              column: line.length() + 1,
              delete_count: 0,
              insert_text: "\n",
            }),
          )
        }
      }
    "MD048" => {
      let mut expected = option_string(options, "style", "consistent")
      for code in tokens_of(doc, ["codeFenced"]) {
        let fences = block_children(code, ["codeFencedFence"])
        if fences.is_empty() {
          continue
        }
        let sequences = block_children(fences[0], ["codeFencedFenceSequence"])
        if sequences.is_empty() {
          continue
        }
        let actual = if sequences[0].text.has_prefix("~") {
          "tilde"
        } else {
          "backtick"
        }
        if expected == "consistent" {
          expected = actual
        }
        if expected != actual {
          block_emit(
            out,
            rule,
            code.start.line,
            detail=Some(block_detail(expected, actual)),
          )
        }
      }
    }
    _ => ()
  }
  out
}

///|
fn block_required_match(
  expected : String,
  actual : String,
  match_case : Bool,
) -> Bool {
  if expected.has_prefix("%") {
    let mut level = 0
    while level < expected.length() && expected[level] == 37 {
      level += 1
    }
    let mut actual_level = 0
    while actual_level < actual.length() && actual[actual_level] == 35 {
      actual_level += 1
    }
    let mut start = level
    while start < expected.length() && block_space(expected[start]) {
      start += 1
    }
    level == actual_level &&
    regex_matches(
      block_slice(expected, start, expected.length()),
      block_slice(actual, actual_level + 1, actual.length()),
      ignore_case=!match_case,
    )
  } else if match_case {
    expected == actual
  } else {
    lowercase(expected) == lowercase(actual)
  }
}

///|
fn block_required_headings(
  doc : Document,
  headings : Array[Token],
  options : @json.Json,
  out : Array[Finding],
) -> Unit {
  let configured = match options {
    Object(m) =>
      match m.get("headings") {
        Some(Array(_)) => true
        _ => false
      }
    _ => false
  }
  if !configured {
    return
  }
  let required = option_strings(options, "headings").map(s => {
    if regex_matches("^(?:[*+?]|\\^+|[#%]{1,6}\\s+\\S.*)$", s) {
      s
    } else {
      "[Invalid syntax]"
    }
  })
  let match_case = option_bool(options, "match_case", false)
  let mut index = 0
  let mut fallback = false
  let mut loops = 1000
  for heading in headings {
    let actual = String::make(block_heading_level(heading), '#') +
      " " +
      block_heading_text(heading)
    let mut expected = if index < required.length() {
      required[index]
    } else {
      "[No heading]"
    }
    index += 1
    if expected.has_prefix("^") {
      let marker = expected
      let mut next = index
      while next < required.length() && required[next].has_prefix("^") {
        next += 1
      }
      let following = if next < required.length() {
        required[next]
      } else {
        "[No heading]"
      }
      if block_required_match(following, actual, match_case) {
        expected = following
        index = next + 1
      } else {
        loops -= 1
        let mut found = false
        let mut j = index - 2
        while j >= 0 {
          if required[j] == marker {
            index = j + 2
            expected = if j + 1 < required.length() {
              required[j + 1]
            } else {
              "[No heading]"
            }
            found = true
            break
          }
          j -= 1
        }
        if !found {
          expected = following
          index = next + 1
        }
      }
    }
    if loops < 0 {
      block_emit(
        out,
        "MD043",
        heading.start.line,
        detail=Some("Too many loops"),
        context=Some("Limit: 1000"),
      )
      return
    }
    if expected == "*" {
      while index < required.length() && required[index].has_prefix("^") {
        index += 1
      }
      let following = if index < required.length() {
        required[index]
      } else {
        "[No heading]"
      }
      index += 1
      if !block_required_match(following, actual, match_case) {
        fallback = true
        index -= 1
      }
    } else if expected == "+" {
      fallback = true
    } else if expected == "?" {
      ()
    } else if block_required_match(expected, actual, match_case) {
      fallback = false
    } else if fallback {
      index -= 1
    } else {
      block_emit(
        out,
        "MD043",
        heading.start.line,
        detail=Some(block_detail(expected, actual)),
      )
      return
    }
  }
  for i in @cmp.maximum(0, index)..<required.length() {
    if required[i] != "*" && !required[i].has_prefix("^") {
      block_emit(
        out,
        "MD043",
        doc.lines.length(),
        detail=Some(block_detail(required[i], "[End of file]")),
      )
      return
    }
  }
}
