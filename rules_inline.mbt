// Ported from markdownlint v0.42.2, Copyright (c) David Anson, MIT.
// Source: https://github.com/DavidAnson/markdownlint/tree/v0.42.2/lib
// The parser/context and typed API are MoonBit-native; rule semantics and
// fix information follow the pinned reference. See the retained MIT notices.

///|
priv struct InlineMatch {
  start : Int32
  end : Int32
  groups : Array[String?]
}

///|
fn inline_slice(text : String, from : Int32, to : Int32) -> String {
  let a = from.max(0).min(text.length())
  let b = to.max(a).min(text.length())
  text.exact_view(start=a, end=b).to_owned()
}

///|
fn inline_matches(
  pattern : String,
  text : String,
  ignore_case~ : Bool = false,
) -> Array[InlineMatch] {
  let found = []
  let regex = @regexp.compile(
    pattern[:],
    flags=if ignore_case { "i"[:] } else { ""[:] },
  ) catch {
    _ => return found
  }
  let mut offset = 0
  while offset <= text.length() {
    let result = regex.execute(text.exact_view(start=offset))
    if !result.matched() {
      break
    }
    let matched = result.get(0).unwrap()
    let start = matched.start_offset()
    let end = start + matched.length()
    found.push({
      start,
      end,
      groups: result.results().map(v => v.map(s => s.to_owned())),
    })
    offset = if end > offset { end } else { offset + 1 }
  }
  found
}

///|
fn inline_group(m : InlineMatch, index : Int32) -> String {
  if index < m.groups.length() {
    m.groups[index].unwrap_or("")
  } else {
    ""
  }
}

///|
fn inline_space(code : Int32) -> Bool {
  code == 9 ||
  code == 10 ||
  code == 11 ||
  code == 12 ||
  code == 13 ||
  code == 32 ||
  code == 0xA0 ||
  code == 0x1680 ||
  (code >= 0x2000 && code <= 0x200A) ||
  code == 0x2028 ||
  code == 0x2029 ||
  code == 0x202F ||
  code == 0x205F ||
  code == 0x3000 ||
  code == 0xFEFF
}

///|
fn inline_trim_bounds(text : String) -> (Int32, Int32) {
  let mut a = 0
  let mut b = text.length()
  while a < b && inline_space(text[a].to_int()) {
    a += 1
  }
  while b > a && inline_space(text[b - 1].to_int()) {
    b -= 1
  }
  (a, b)
}

///|
fn inline_trim(text : String) -> String {
  let (a, b) = inline_trim_bounds(text)
  inline_slice(text, a, b)
}

///|
fn inline_normalize_label(text : String) -> String {
  let out = StringBuilder()
  let mut space = false
  let mut written = false
  for c in lowercase(inline_trim(text)) {
    if inline_space(c.to_int()) {
      space = true
    } else {
      if space && written {
        out.write_char(' ')
      }
      out.write_char(c)
      written = true
      space = false
    }
  }
  out.to_string()
}

///|
fn inline_line(doc : Document, line : Int32) -> String {
  if line > 0 && line <= doc.lines.length() {
    doc.lines[line - 1]
  } else {
    ""
  }
}

///|
fn inline_ellipsify(
  text : String,
  end~ : Bool = false,
  both~ : Bool = false,
) -> String {
  if text.length() <= 30 {
    text
  } else if both {
    inline_slice(text, 0, 15) +
    "..." +
    inline_slice(text, text.length() - 15, text.length())
  } else if end {
    "..." + inline_slice(text, text.length() - 30, text.length())
  } else {
    inline_slice(text, 0, 30) + "..."
  }
}

///|
fn inline_context(text : String, end~ : Bool = false) -> String {
  inline_ellipsify(
    text.replace_all(old="\r\n", new="\n").replace_all(old="\r", new="\n"),
    end~,
  )
}

///|
fn inline_add(
  out : Array[Finding],
  rule : String,
  line : Int32,
  column~ : Int32 = 1,
  length~ : Int32 = 0,
  detail? : String,
  context? : String,
  fix? : Fix,
) -> Unit {
  out.push({ rule, line, column, length, detail, context, fix, })
}

///|
fn inline_fix(
  line : Int32,
  column : Int32,
  count : Int32,
  insert~ : String = "",
) -> Fix {
  { line, column, delete_count: count, insert_text: insert, }
}

///|
fn inline_in_html(doc : Document, token : Token) -> Bool {
  token.kind == "htmlFlow" ||
  parent_of_type(doc, token, ["htmlFlow"]) is Some(_)
}

///|
fn inline_tokens(
  doc : Document,
  kinds : Array[String],
  html_flow~ : Bool = false,
) -> Array[Token] {
  tokens_of(doc, kinds).filter(t => html_flow || !inline_in_html(doc, t))
}

///|
fn inline_descendants(token : Token, kinds : Array[String]) -> Array[Token] {
  let result = []
  let pending = token.children.rev()
  while !pending.is_empty() {
    let next = pending.pop().unwrap()
    if kinds.contains(next.kind) {
      result.push(next)
    }
    pending.append(next.children.rev())
  }
  result
}

///|
fn inline_children(token : Token) -> Array[Token] {
  let children = []
  for child in token.children {
    if child.kind == "inline" || child.kind == "inlines" {
      children.append(inline_children(child))
    } else {
      children.push(child)
    }
  }
  children
}

///|
fn inline_path(token : Token, path : Array[Array[String]]) -> Array[Token] {
  let mut current = [token]
  for kinds in path {
    let next = []
    for parent in current {
      next.append(inline_children(parent).filter(t => kinds.contains(t.kind)))
    }
    // The cmark adapter can omit the semantic-only label wrapper.
    current = if next.is_empty() && kinds == ["label"] { current } else { next }
  }
  current
}

///|
fn inline_first(token : Token, kind : String) -> Token? {
  let found = inline_descendants(token, [kind])
  if found.is_empty() {
    None
  } else {
    Some(found[0])
  }
}

///|
fn inline_reference(token : Token) -> Token? {
  for child in inline_children(token) {
    if child.kind == "reference" || child.kind == "referenceCollapsed" {
      return Some(child)
    }
  }
  None
}

///|
fn inline_link_resource(token : Token) -> Token? {
  for child in inline_children(token) {
    if child.kind == "resource" {
      return Some(child)
    }
  }
  None
}

///|
fn inline_reference_string(token : Token) -> Token? {
  if token.kind == "referenceCollapsed" {
    None
  } else {
    inline_first(token, "referenceString")
  }
}

///|
fn inline_html_tag(token : Token) -> (String, Bool)? {
  let matches = inline_matches("^<([^!>][^/\\s>]*)", token.text)
  if token.kind != "htmlText" || matches.is_empty() {
    return None
  }
  let name = inline_group(matches[0], 1)
  let close = name.has_prefix("/")
  Some((if close { inline_slice(name, 1, name.length()) } else { name }, close))
}

///|
fn inline_html_attribute(text : String, name : String) -> String? {
  let matches = inline_matches(
    "\\s" + name + "\\s*=\\s*['\"]?([^'\"\\s>]*)",
    text,
    ignore_case=true,
  )
  if matches.is_empty() {
    None
  } else {
    Some(inline_group(matches[0], 1))
  }
}

///|
fn inline_first_line(text : String) -> String {
  let matches = inline_matches("[\\r\\n]", text)
  if matches.is_empty() {
    text
  } else {
    inline_slice(text, 0, matches[0].start)
  }
}

///|
fn inline_overlap(a : Token, from : Int32, to : Int32) -> Bool {
  // Upstream's FileRange overlap is inclusive at both ends.
  a.start.offset <= to && from <= a.end.offset
}

///|
fn inline_md011(doc : Document) -> Array[Finding] {
  let out = []
  let ignored = inline_tokens(
    doc,
    ["codeFenced", "codeIndented", "htmlFlow", "mathFlow"],
    html_flow=true,
  )
  let texts = inline_tokens(doc, ["codeText", "mathText"])
  for index, line in doc.lines {
    let number = index + 1
    if ignored.any(t => t.start.line <= number && number <= t.end.line) {
      continue
    }
    for
      m in inline_matches(
        "(^|[^\\\\])\\(([^()]+)\\)\\[([^\\]^][^\\]]*)\\]", line,
      ) {
      let prefix = inline_group(m, 1)
      let label = inline_group(m, 2)
      let destination = inline_group(m, 3)
      if (m.end < line.length() && line[m.end] == 40) ||
        label.has_suffix("\\") ||
        destination.has_suffix("\\") {
        continue
      }
      let column = m.start + prefix.length() + 1
      let length = m.end - m.start - prefix.length()
      let from = doc.line_offsets[index] + column - 1
      if texts.any(t => {
          if !inline_overlap(t, from, from + length - 1) {
            return false
          }
          if t.kind != "codeText" ||
            !inline_tokens(doc, ["tableLint"]).any(table => {
              table.start.line <= number && number <= table.end.line
            }) {
            return true
          }
          let mut pipe = false
          for j in 0..<t.text.length() {
            if t.text[j] == 124 && inline_unescaped_at(t.text, j) {
              pipe = true
              break
            }
          }
          !pipe
        }) {
        continue
      }
      inline_add(
        out,
        "MD011",
        number,
        column~,
        length~,
        detail=inline_slice(line, column - 1, column - 1 + length),
        fix=inline_fix(
          number,
          column,
          length,
          insert="[" + label + "](" + destination + ")",
        ),
      )
    }
  }
  out
}

///|
fn inline_md033(doc : Document, options : @json.Json) -> Array[Finding] {
  let out = []
  let allowed = option_strings(options, "allowed_elements").map(lowercase)
  let table_allowed = match options {
    Object(m) =>
      if m.contains("table_allowed_elements") {
        option_strings(options, "table_allowed_elements").map(lowercase)
      } else {
        allowed
      }
    _ => allowed
  }
  for token in inline_tokens(doc, ["htmlText"], html_flow=true) {
    match inline_html_tag(token) {
      Some((name, false)) => {
        let in_table = parent_of_type(doc, token, ["table"]) is Some(_)
        if !(if in_table { table_allowed } else { allowed }).contains(
            lowercase(name),
          ) {
          inline_add(
            out,
            "MD033",
            token.start.line,
            column=token.start.column,
            length=inline_first_line(token.text).length(),
            detail="Element: " + name,
          )
        }
      }
      _ => ()
    }
  }
  out
}

///|
fn inline_md034(doc : Document) -> Array[Finding] {
  let out = []
  let hidden = []
  for token in inline_tokens(doc, ["htmlText"]) {
    match inline_html_tag(token) {
      Some((name, false)) =>
        if token.parent_id >= 0 {
          let siblings = inline_children(doc.flat_tokens[token.parent_id])
          let mut count = 1
          let mut started = false
          for sibling in siblings {
            if sibling.id == token.id {
              started = true
              continue
            }
            if !started {
              continue
            }
            match inline_html_tag(sibling) {
              Some((other, close)) =>
                if name == other {
                  count += if close { -1 } else { 1 }
                  if count == 0 {
                    hidden.push((token.start.offset, sibling.end.offset))
                    break
                  }
                }
              _ => ()
            }
          }
        }
      _ => ()
    }
  }
  for token in inline_tokens(doc, ["literalAutolink"]) {
    if hidden.any(p => p.0 <= token.start.offset && token.end.offset <= p.1) {
      continue
    }
    let preceding = inline_slice(
      doc.source,
      token.start.offset - 1,
      token.start.offset,
    )
    let following = inline_slice(
      doc.source,
      token.end.offset,
      token.end.offset + 1,
    )
    if preceding == "<" && following == ">" {
      continue
    }
    let length = token.end.column - token.start.column
    inline_add(
      out,
      "MD034",
      token.start.line,
      column=token.start.column,
      length~,
      context=inline_context(token.text),
      fix=inline_fix(
        token.start.line,
        token.start.column,
        length,
        insert="<" + token.text + ">",
      ),
    )
  }
  for link in inline_tokens(doc, ["link"]) {
    if parent_of_type(doc, link, ["gfmFootnoteDefinition"]) is None {
      continue
    }
    let value = link.text
    if !(value.has_prefix("http://") ||
      value.has_prefix("https://") ||
      value.has_prefix("www.")) {
      continue
    }
    if out.any(finding => {
        finding.line == link.start.line && finding.column == link.start.column
      }) {
      continue
    }
    let length = link.end.column - link.start.column
    inline_add(
      out,
      "MD034",
      link.start.line,
      column=link.start.column,
      length~,
      context=inline_context(value),
      fix=inline_fix(
        link.start.line,
        link.start.column,
        length,
        insert="<" + value + ">",
      ),
    )
  }
  // The parser treats a bare destination in a footnote definition as block
  // content rather than a literalAutolink, so recover those URLs from the
  // source line while retaining the normal autolink scanner's punctuation
  // and boundary handling.
  let code = block_code_mask(doc)
  for line_number in 1..<=doc.lines.length() {
    let line = doc.lines[line_number - 1]
    if code[line_number] || !regex_matches("^\\s*\\[\\^[^\\]]+\\]:\\s+", line) {
      continue
    }
    let from = doc.line_offsets[line_number - 1]
    for span in auto_scan(doc.source, from, from + line.length()) {
      let preceding = inline_slice(doc.source, span.from - 1, span.from)
      let following = inline_slice(doc.source, span.to, span.to + 1)
      if preceding == "<" && following == ">" {
        continue
      }
      let explicit = inline_tokens(doc, ["link", "image"]).any(link => {
        link.start.offset <= span.from &&
        span.to <= link.end.offset &&
        !(link.start.offset == span.from && link.end.offset == span.to)
      })
      if explicit {
        continue
      }
      let position = inline_position(doc, span.from)
      if out.any(finding => {
          finding.line == position.line && finding.column == position.column
        }) {
        continue
      }
      let value = inline_slice(doc.source, span.from, span.to)
      inline_add(
        out,
        "MD034",
        position.line,
        column=position.column,
        length=span.to - span.from,
        context=inline_context(value),
        fix=inline_fix(
          position.line,
          position.column,
          span.to - span.from,
          insert="<" + value + ">",
        ),
      )
    }
  }
  out
}

///|
fn inline_md037(doc : Document) -> Array[Finding] {
  let out = []
  for token in doc.flat_tokens {
    let children = inline_children(token)
    if !children.any(t => t.kind == "data") {
      continue
    }
    for marker in ["_", "__", "___", "*", "**", "***"] {
      let bare = children.filter(t => {
        t.kind == "data" && t.text == marker && !inline_in_html(doc, t)
      })
      let mut i = 0
      while i + 1 < bare.length() {
        let start = bare[i]
        let finish = bare[i + 1]
        let line = inline_line(doc, start.start.line)
        let tail = inline_slice(line, start.end.column - 1, line.length())
        let matches = inline_matches("^\\s+\\S", tail)
        if !matches.is_empty() {
          let text = inline_group(matches[0], 0)
          let count = text.length() - 1
          inline_add(
            out,
            "MD037",
            start.start.line,
            column=start.end.column,
            length=count,
            context=marker + text,
            fix=inline_fix(start.start.line, start.end.column, count),
          )
        }
        let head = inline_slice(
          inline_line(doc, finish.start.line),
          0,
          finish.start.column - 1,
        )
        let matches = inline_matches("\\S\\s+$", head)
        if !matches.is_empty() {
          let text = inline_group(matches[0], 0)
          let count = text.length() - 1
          let column = finish.start.column - count
          inline_add(
            out,
            "MD037",
            finish.start.line,
            column~,
            length=count,
            context=text + marker,
            fix=inline_fix(finish.start.line, column, count),
          )
        }
        i += 2
      }
    }
  }
  out
}

///|
fn inline_md038(doc : Document) -> Array[Finding] {
  let out = []
  let codes = inline_tokens(doc, ["codeText"])
  for code in codes {
    let datas = inline_path(code, [["codeTextData"]])
    let paddings = inline_path(code, [["codeTextPadding"]])
    if datas.is_empty() {
      continue
    }
    let first = datas[0]
    let last = datas[datas.length() - 1]
    let before = inline_matches("^(\\s+)(\\S)", first.text)
    let after = inline_matches("(\\S)(\\s+)$", last.text)
    let start_backtick = !before.is_empty() && inline_group(before[0], 2) == "`"
    let end_backtick = !after.is_empty() && inline_group(after[0], 1) == "`"
    let start_count = (if before.is_empty() {
        0
      } else {
        inline_group(before[0], 1).length()
      }) -
      (if start_backtick && paddings.is_empty() { 1 } else { 0 })
    let end_count = (if after.is_empty() {
        0
      } else {
        inline_group(after[0], 2).length()
      }) -
      (if end_backtick && paddings.is_empty() { 1 } else { 0 })
    let remove_padding = start_count > 0 &&
      end_count > 0 &&
      !paddings.is_empty() &&
      !start_backtick &&
      !end_backtick
    if start_count > 0 {
      let position = if remove_padding {
        paddings[0].start
      } else {
        first.start
      }
      let length = start_count +
        (if remove_padding { paddings[0].text.length() } else { 0 })
      inline_add(
        out,
        "MD038",
        first.start.line,
        column=position.column,
        length~,
        context=inline_context(inline_codespan_context(code.text)),
        fix=inline_fix(first.start.line, position.column, length),
      )
    }
    if end_count > 0 {
      let padding = if paddings.is_empty() {
        last
      } else {
        paddings[paddings.length() - 1]
      }
      let position = if remove_padding { padding.end } else { last.end }
      let length = end_count +
        (if remove_padding { padding.text.length() } else { 0 })
      inline_add(
        out,
        "MD038",
        last.end.line,
        column=position.column - length,
        length~,
        context=inline_context(inline_codespan_context(code.text), end=true),
        fix=inline_fix(last.end.line, position.column - length, length),
      )
    }
  }
  let code_lines = block_code_mask(doc)
  let tables = inline_tokens(doc, ["tableLint"])
  for line_number in 1..<=doc.lines.length() {
    if code_lines[line_number] ||
      !tables.any(table => {
        table.start.line <= line_number && line_number <= table.end.line
      }) {
      continue
    }
    let line = table_original_line(doc, line_number)
    let line_offset = doc.line_offsets[line_number - 1]
    let mut i = 0
    while i < line.length() {
      if line[i] != 96 {
        i += 1
        continue
      }
      let mut opening_end = i + 1
      while opening_end < line.length() && line[opening_end] == 96 {
        opening_end += 1
      }
      let count = opening_end - i
      let mut close = opening_end
      while close < line.length() {
        if line[close] != 96 {
          close += 1
          continue
        }
        let mut close_end = close + 1
        while close_end < line.length() && line[close_end] == 96 {
          close_end += 1
        }
        if close_end - close == count {
          break
        }
        close = close_end
      }
      if close >= line.length() {
        i = opening_end
        continue
      }
      let from = line_offset + i
      let to = line_offset + close + count
      if !codes.any(code => inline_overlap(code, from, to)) {
        let mut end = close
        while end > opening_end && inline_space(line[end - 1].to_int()) {
          end -= 1
        }
        let end_count = close - end
        if end_count > 0 {
          inline_add(
            out,
            "MD038",
            line_number,
            column=end + 1,
            length=end_count,
            context=inline_context(
              inline_slice(line, i, close + count),
              end=true,
            ),
            fix=inline_fix(line_number, end + 1, end_count),
          )
        }
        let mut start = opening_end
        while start < close && inline_space(line[start].to_int()) {
          start += 1
        }
        let start_count = start - opening_end
        if start_count > 0 {
          inline_add(
            out,
            "MD038",
            line_number,
            column=opening_end + 1,
            length=start_count,
            context=inline_context(inline_slice(line, i, close + count)),
            fix=inline_fix(line_number, opening_end + 1, start_count),
          )
        }
      }
      i = close + count
    }
  }
  out
}

///|
fn inline_codespan_context(text : String) -> String {
  text
  .replace_all(old="\r\n", new=" ")
  .replace_all(old="\r", new=" ")
  .replace_all(old="\n", new=" ")
}

///|
fn inline_md039(doc : Document) -> Array[Finding] {
  let out = []
  for link in inline_tokens(doc, ["link"]) {
    let labels = inline_path(link, [["label"], ["labelText"]])
    for label in labels {
      let before = out.length()
      let (start, finish) = inline_trim_bounds(label.text)
      let matches = inline_matches("^[^\\S\\r\\n]+", label.text)
      if start > 0 {
        let length = if matches.is_empty() {
          0
        } else {
          inline_group(matches[0], 0).length()
        }
        let line = label.start.line + (if length == 0 { 1 } else { 0 })
        let context = inline_normalize_label_context(
          inline_label_source(doc, link, label),
        )
        inline_add(
          out,
          "MD039",
          line,
          column=if length > 0 { label.start.column } else { 1 },
          length~,
          context=inline_context(context),
          fix?=if length > 0 {
            Some(inline_fix(line, label.start.column, length))
          } else {
            None
          },
        )
      }
      let matches = inline_matches("[^\\S\\r\\n]+$", label.text)
      if finish < label.text.length() {
        let length = if matches.is_empty() {
          0
        } else {
          inline_group(matches[0], 0).length()
        }
        let line = label.end.line - (if length == 0 { 1 } else { 0 })
        let column = if length > 0 { label.end.column - length } else { 1 }
        inline_add(
          out,
          "MD039",
          line,
          column~,
          length~,
          context=inline_context(
            inline_normalize_label_context(
              inline_label_source(doc, link, label),
            ),
            end=true,
          ),
          fix?=if length > 0 {
            Some(inline_fix(line, column, length))
          } else {
            None
          },
        )
      }
      if inline_trim(label.text).is_empty() && out.length() == before + 1 {
        out.push(out[out.length() - 1])
      }
    }
  }
  out
}

///|
fn inline_math_ranges(doc : Document) -> Array[(Int32, Int32)] {
  let ranges : Array[(Int32, Int32)] = []
  for line_number in 1..<=doc.lines.length() {
    let line = table_original_line(doc, line_number)
    let offset = doc.line_offsets[line_number - 1]
    let mut i = 0
    while i < line.length() {
      if line[i] != 36 || !inline_unescaped_at(line, i) {
        i += 1
        continue
      }
      let mut opening_end = i + 1
      while opening_end < line.length() && line[opening_end] == 36 {
        opening_end += 1
      }
      let count = opening_end - i
      let mut close = opening_end
      while close < line.length() {
        if line[close] != 36 {
          close += 1
          continue
        }
        let mut close_end = close + 1
        while close_end < line.length() && line[close_end] == 36 {
          close_end += 1
        }
        if close_end - close == count {
          ranges.push((offset + i, offset + close_end))
          i = close_end
          break
        }
        close = close_end
      }
      if close >= line.length() {
        i = opening_end
      }
    }
  }
  ranges
}

///|
fn inline_in_math_range(ranges : Array[(Int32, Int32)], token : Token) -> Bool {
  ranges.any(range => {
    range.0 <= token.start.offset && token.end.offset <= range.1
  })
}

///|
fn inline_label_source(doc : Document, link : Token, label : Token) -> String {
  // The cmark adapter keeps labelText directly below its link; micromark's
  // semantic label wrapper additionally includes the square brackets.
  match parent_of_type(doc, label, ["label"]) {
    Some(parent) => parent.text
    None =>
      inline_slice(
        doc.source,
        link.start.offset + (if link.kind == "image" { 1 } else { 0 }),
        label.end.offset + 1,
      )
  }
}

///|
fn inline_normalize_label_context(text : String) -> String {
  let matches = inline_matches("\\s+", text)
  let out = StringBuilder()
  let mut last = 0
  for m in matches {
    out.write_string(inline_slice(text, last, m.start))
    out.write_char(' ')
    last = m.end
  }
  out.write_string(inline_slice(text, last, text.length()))
  out.to_string()
}

///|
fn inline_md045(doc : Document) -> Array[Finding] {
  let out = []
  for image in inline_tokens(doc, ["image"]) {
    if inline_path(image, [["label"], ["labelText"]]).any(t => t.text.is_empty()) {
      inline_add(
        out,
        "MD045",
        image.start.line,
        column=if image.start.line == image.end.line {
          image.start.column
        } else {
          1
        },
        length=if image.start.line == image.end.line {
          image.end.column - image.start.column
        } else {
          0
        },
      )
    }
  }
  for token in inline_tokens(doc, ["htmlText"], html_flow=true) {
    match inline_html_tag(token) {
      Some((name, false)) =>
        if lowercase(name) == "img" &&
          inline_html_attribute(token.text, "alt") is None &&
          lowercase(
            inline_html_attribute(token.text, "aria-hidden").unwrap_or(""),
          ) !=
          "true" {
          inline_add(
            out,
            "MD045",
            token.start.line,
            column=token.start.column,
            length=inline_first_line(token.text).length(),
          )
        }
      _ => ()
    }
  }
  out
}

///|
fn inline_word(code : Int32) -> Bool {
  (code >= 48 && code <= 57) ||
  (code >= 65 && code <= 90) ||
  (code >= 97 && code <= 122) ||
  code == 95
}

///|
fn inline_md049_050(
  doc : Document,
  rule : String,
  options : @json.Json,
) -> Array[Finding] {
  let out = []
  let mut style = option_string(options, "style", "consistent")
  if style.is_empty() {
    style = "consistent"
  }
  let kind = if rule == "MD049" { "emphasis" } else { "strong" }
  let sequence_kind = if rule == "MD049" {
    "emphasisSequence"
  } else {
    "strongSequence"
  }
  for token in inline_tokens(doc, [kind]) {
    let sequences = inline_path(token, [[sequence_kind]])
    if sequences.length() < 2 {
      continue
    }
    let first = sequences[0]
    let last = sequences[sequences.length() - 1]
    let actual = if first.text.has_prefix("*") {
      "asterisk"
    } else {
      "underscore"
    }
    if style == "consistent" {
      style = actual
    }
    if style == actual {
      continue
    }
    if style == "underscore" {
      let before = inline_line(doc, first.start.line)
      let after = inline_line(doc, last.end.line)
      if (
          first.start.column > 1 &&
          inline_word(before[first.start.column - 2].to_int())
        ) ||
        (
          last.end.column - 1 < after.length() &&
          inline_word(after[last.end.column - 1].to_int())
        ) {
        continue
      }
    }
    let mark = if style == "asterisk" { "*" } else { "_" }
    let mark = if rule == "MD050" { mark + mark } else { mark }
    for sequence in [first, last] {
      inline_add(
        out,
        rule,
        sequence.start.line,
        column=sequence.start.column,
        length=sequence.text.length(),
        detail="Expected: " + style + "; Actual: " + actual,
        fix=inline_fix(
          sequence.start.line,
          sequence.start.column,
          sequence.text.length(),
          insert=mark,
        ),
      )
    }
  }
  out
}

///|
priv struct InlineReferences {
  references : Map[String, Array[(Int32, Int32, Int32)]]
  shortcuts : Map[String, Array[(Int32, Int32, Int32)]]
  definitions : Map[String, (Int32, String)]
  duplicates : Array[(String, Int32)]
}

///|
fn inline_child_text(token : Token) -> String {
  if token.children.is_empty() {
    return token.text
  }
  token.children
  .filter(t => t.kind != "blockQuotePrefix")
  .map(t => t.text)
  .join("")
}

///|
fn inline_reference_label(text : String) -> String {
  let out = StringBuilder()
  let mut i = 0
  while i < text.length() {
    if text[i] == 10 || text[i] == 13 {
      out.write_char(' ')
      if text[i] == 13 && i + 1 < text.length() && text[i + 1] == 10 {
        i += 1
      }
      i += 1
      while i < text.length() && (text[i] == 32 || text[i] == 9) {
        i += 1
      }
      while i < text.length() && text[i] == 62 {
        i += 1
        if i < text.length() && (text[i] == 32 || text[i] == 9) {
          i += 1
        }
      }
    } else {
      out.write_char(text[i].to_int().unsafe_to_char())
      i += 1
    }
  }
  out.to_string()
}

///|
fn inline_reference_add(
  table : Map[String, Array[(Int32, Int32, Int32)]],
  key : String,
  location : (Int32, Int32, Int32),
) -> Unit {
  if key.is_empty() {
    return
  }
  let entries = table.get(key).unwrap_or([])
  if !entries.contains(location) {
    entries.push(location)
  }
  table[key] = entries
}

///|
fn inline_unescaped_at(text : String, index : Int32) -> Bool {
  let mut count = 0
  let mut i = index - 1
  while i >= 0 && text[i] == 92 {
    count += 1
    i -= 1
  }
  count % 2 == 0
}

///|
fn inline_label_close(text : String, from : Int32) -> Int32 {
  let mut depth = 0
  let mut i = from
  while i < text.length() {
    if text[i] == 92 {
      i += 2
      continue
    }
    if text[i] == 10 || text[i] == 13 {
      let mut next = i + 1
      if text[i] == 13 && next < text.length() && text[next] == 10 {
        next += 1
      }
      let mut probe = next
      while probe < text.length() &&
            (text[probe] == 32 || text[probe] == 9 || text[probe] == 62) {
        probe += 1
      }
      if probe < text.length() && (text[probe] == 10 || text[probe] == 13) {
        return -1
      }
    }
    if text[i] == 91 {
      depth += 1
    } else if text[i] == 93 {
      if depth == 0 {
        return i
      }
      depth -= 1
    }
    i += 1
  }
  -1
}

///|
fn inline_reference_forbidden(
  doc : Document,
  from : Int32,
  _to : Int32,
) -> Bool {
  inline_tokens(
    doc,
    [
      "codeFenced", "codeIndented", "codeText", "htmlFlow", "htmlText", "mathFlow",
      "mathText", "definition",
    ],
    html_flow=true,
  ).any(token => token.start.offset <= from && from < token.end.offset)
}

///|
fn inline_reference_token_valid(doc : Document, token : Token) -> Bool {
  let source = doc.source
  let mut bracket = token.start.offset
  if bracket < token.end.offset && source[bracket] == 33 {
    bracket += 1
  }
  if bracket >= token.end.offset ||
    source[bracket] != 91 ||
    !inline_unescaped_at(source, bracket) {
    return false
  }
  let close = inline_label_close(source, bracket + 1)
  if close < 0 || close >= token.end.offset {
    return false
  }
  if token.kind == "undefinedReferenceShortcut" {
    return close + 1 == token.end.offset
  }
  if close + 1 >= token.end.offset ||
    source[close + 1] != 91 ||
    !inline_unescaped_at(source, close + 1) {
    return false
  }
  let reference_close = inline_label_close(source, close + 2)
  reference_close >= 0 && reference_close + 1 == token.end.offset
}

///|
fn inline_references(doc : Document) -> InlineReferences {
  let references : Map[String, Array[(Int32, Int32, Int32)]] = Map([])
  let shortcuts : Map[String, Array[(Int32, Int32, Int32)]] = Map([])
  let definitions : Map[String, (Int32, String)] = Map([])
  let duplicates = []
  for
    token in inline_tokens(doc, [
      "definitionLabelString", "gfmFootnoteDefinitionLabelString", "gfmFootnoteCall",
      "image", "link", "taskListCheck", "undefinedReferenceCollapsed", "undefinedReferenceFull",
      "undefinedReferenceShortcut",
    ]) {
    if token.kind == "definitionLabelString" ||
      token.kind == "gfmFootnoteDefinitionLabelString" {
      let prefix = if token.kind == "gfmFootnoteDefinitionLabelString" {
        "^"
      } else {
        ""
      }
      let raw = token.text.trim(chars="[]").to_owned()
      let raw = if prefix == "^" && raw.has_prefix("^") {
        inline_slice(raw, 1, raw.length())
      } else {
        raw
      }
      let key = inline_normalize_label(prefix + raw)
      if definitions.contains(key) {
        duplicates.push((key, token.start.line - 1))
      } else {
        let destination = match parent_of_type(doc, token, ["definition"]) {
          Some(parent) =>
            inline_first(parent, "definitionDestinationString")
            .map(t => t.text)
            .unwrap_or("")
          None => ""
        }
        definitions[key] = (token.start.line - 1, destination)
      }
      continue
    }
    let mut label = ""
    let mut shortcut = false
    if parent_of_type(doc, token, [
        "definition", "codeFenced", "codeIndented", "codeText", "htmlFlow", "htmlText",
        "mathFlow", "mathText",
      ])
      is Some(_) {
      continue
    }
    if token.kind.has_prefix("undefinedReference") &&
      !inline_reference_token_valid(doc, token) {
      continue
    }
    if token.kind.has_prefix("undefinedReference") {
      match parent_of_type(doc, token, ["gfmFootnoteDefinition"]) {
        Some(parent) => {
          let label_token = inline_first(
            parent, "gfmFootnoteDefinitionLabelString",
          )
          if label_token
            .map(label => {
              inline_overlap(label, token.start.offset, token.end.offset)
            })
            .unwrap_or(false) {
            continue
          }
        }
        None => ()
      }
    }
    if token.kind.has_prefix("undefinedReference") {
      label = match inline_first(token, "undefinedReference") {
        Some(label) => inline_child_text(label)
        None =>
          inline_first(token, "referenceString")
          .map(inline_child_text)
          .unwrap_or("")
      }
      label = inline_reference_label(label)
      shortcut = token.kind == "undefinedReferenceShortcut"
    } else if token.kind == "gfmFootnoteCall" {
      let raw = inline_first(token, "gfmFootnoteCallString")
        .map(t => t.text.trim(chars="[]^").to_owned())
        .unwrap_or("")
      label = "^" + raw
      shortcut = true
    } else if token.kind == "taskListCheck" {
      label = token.text.trim(chars="[] ").to_owned()
      shortcut = true
    } else {
      if inline_link_resource(token) is Some(_) {
        continue
      }
      let reference = inline_reference(token)
      shortcut = reference is None
      let labels = inline_path(token, [["label"], ["labelText"]])
      let text = if labels.is_empty() { "" } else { labels[0].text }
      label = inline_reference_label(
        reference.bind(inline_reference_string).map(t => t.text).unwrap_or(text),
      )
    }
    let key = inline_normalize_label(label)
    let table = if shortcut { shortcuts } else { references }
    inline_reference_add(
      table,
      key,
      (token.start.line - 1, token.start.column - 1, token.text.length()),
    )
  }
  // Some cmark inline nodes split a reference label around emphasis, code,
  // HTML, math, or a line ending. Recover full/collapsed reference ranges from
  // source while retaining AST ranges as the authority for excluded regions.
  let source = doc.source
  let mut i = 0
  while i < source.length() {
    if source[i] != 91 || !inline_unescaped_at(source, i) {
      i += 1
      continue
    }
    let close = inline_label_close(source, i + 1)
    if close < 0 ||
      close + 1 >= source.length() ||
      source[close + 1] != 91 ||
      !inline_unescaped_at(source, close + 1) {
      i += 1
      continue
    }
    let reference_close = inline_label_close(source, close + 2)
    if reference_close < 0 {
      i += 1
      continue
    }
    let start = if i > 0 &&
      source[i - 1] == 33 &&
      inline_unescaped_at(source, i - 1) {
      i - 1
    } else {
      i
    }
    let finish = reference_close + 1
    if inline_reference_forbidden(doc, start, finish) {
      i = finish
      continue
    }
    let first = syn_slice(source, i + 1, close)
    let second = syn_slice(source, close + 2, reference_close)
    let label = inline_reference_label(
      if second.is_empty() {
        first
      } else {
        second
      },
    )
    let key = inline_normalize_label(label)
    let position = inline_position(doc, start)
    inline_reference_add(
      references,
      key,
      (position.line - 1, position.column - 1, finish - start),
    )
    i = finish
  }
  // cmark treats a footnote definition as a container rather than a link
  // definition. Ensure its label still participates in MD052/MD053 lookup.
  let excluded = block_code_mask(doc)
  for line_number in 1..<=doc.lines.length() {
    if excluded[line_number] {
      continue
    }
    let line = inline_line(doc, line_number)
    let matches = inline_matches("^ {0,3}\\[([^\\]]*[^\\\\])\\]:", line)
    if matches.is_empty() {
      continue
    }
    let label = inline_group(matches[0], 1)
    let key = inline_normalize_label(label)
    if !definitions.contains(key) {
      definitions[key] = (
        line_number - 1,
        inline_trim(inline_slice(line, matches[0].end, line.length())),
      )
    }
  }
  { references, shortcuts, definitions, duplicates, }
}

///|
fn inline_md042(doc : Document) -> Array[Finding] {
  let out = []
  let references = inline_references(doc)
  for link in inline_tokens(doc, ["link"]) {
    let labels = inline_path(link, [["label"], ["labelText"]])
    let reference = inline_reference(link)
    let resource = inline_link_resource(link)
    let reference_text = reference.bind(inline_reference_string)
    let destination = resource.bind(t => {
      inline_first(t, "resourceDestinationString")
    })
    let mut error = false
    if !labels.is_empty() &&
      (
        (reference is None && resource is None) ||
        (reference is Some(_) && reference_text is None)
      ) {
      error = references.definitions
        .get(inline_normalize_label(labels[0].text))
        .map(p => p.1 == "#")
        .unwrap_or(false)
    } else if reference_text is Some(r) && destination is None {
      error = references.definitions
        .get(inline_normalize_label(r.text))
        .map(p => p.1 == "#")
        .unwrap_or(false)
    } else if reference_text is None && destination is Some(d) {
      error = inline_trim(d.text).is_empty() || inline_trim(d.text) == "#"
    } else if reference_text is None && destination is None {
      error = true
    }
    if error {
      inline_add(
        out,
        "MD042",
        link.start.line,
        column=link.start.column,
        length=link.end.column - link.start.column,
        context=inline_context(link.text),
      )
    }
  }
  out
}

///|
fn inline_regex_escape(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    if "\\^$.*+?()[]{}|".contains(c.to_string()) {
      out.write_char('\\')
    }
    out.write_char(c)
  }
  out.to_string()
}

///|
fn inline_md044(doc : Document, options : @json.Json) -> Array[Finding] {
  let out = []
  let names = option_strings(options, "names").filter(s => !s.is_empty())
  names.sort_by((a, b) => {
    let length = b.length().compare(a.length())
    if length != 0 {
      return length
    }
    let folded = lowercase(a).compare(lowercase(b))
    if folded != 0 {
      folded
    } else {
      b.compare(a)
    }
  })
  if names.is_empty() {
    return out
  }
  let kinds = ["data"]
  if option_bool(options, "code_blocks", true) {
    kinds.append(["codeFlowValue", "codeTextData"])
  }
  if option_bool(options, "html_elements", true) {
    kinds.append(["htmlFlowData", "htmlTextData"])
  }
  let ignored = ["codeFencedFence", "definition", "reference", "resource"]
  let content = doc.flat_tokens.filter(t => {
    kinds.contains(t.kind) && parent_of_type(doc, t, ignored) is None
  })
  let exclusions : Array[(Int32, Int32)] = []
  let scanned : Map[Int32, Array[(Int32, Int32)]] = Map([])
  for name in names {
    for token in content {
      let autolinks = match scanned.get(token.id) {
        Some(links) => links
        None => {
          let links = inline_tokens(parse(token.text), ["literalAutolink"]).map(t => {
              (
                token.start.offset + t.start.offset,
                token.start.offset + t.end.offset,
              )
            },
          )
          scanned[token.id] = links
          links
        }
      }
      for
        m in inline_matches(
          inline_regex_escape(name),
          token.text,
          ignore_case=true,
        ) {
        let actual = inline_group(m, 0)
        let mut left = m.start
        let mut right = m.end
        if inline_word(name[0].to_int()) {
          while left > 0 && token.text[left - 1] == 95 {
            left -= 1
          }
          if left > 0 && inline_word(token.text[left - 1].to_int()) {
            continue
          }
        }
        if inline_word(name[name.length() - 1].to_int()) {
          while right < token.text.length() && token.text[right] == 95 {
            right += 1
          }
          if right < token.text.length() &&
            inline_word(token.text[right].to_int()) {
            continue
          }
        }
        let from = token.start.offset + m.start
        let to = from + actual.length() - 1
        let overlap = exclusions.any(p => p.0 <= to && from <= p.1)
        if !names.contains(actual) &&
          !overlap &&
          !autolinks.any(p => p.0 <= to && from <= p.1) {
          let position = inline_position(doc, from)
          let column = position.column
          inline_add(
            out,
            "MD044",
            position.line,
            column~,
            length=actual.length(),
            detail="Expected: " + name + "; Actual: " + actual,
            fix=inline_fix(position.line, column, actual.length(), insert=name),
          )
        }
        exclusions.push((from, to))
      }
    }
  }
  out
}

///|
fn inline_position(doc : Document, offset : Int32) -> Position {
  let mut a = 0
  let mut b = doc.line_offsets.length()
  while a + 1 < b {
    let mid = (a + b) / 2
    if doc.line_offsets[mid] <= offset {
      a = mid
    } else {
      b = mid
    }
  }
  { line: a + 1, column: offset - doc.line_offsets[a] + 1, offset, }
}

///|
fn inline_encode_component(text : String) -> String {
  let well_formed = StringBuilder()
  for c in text {
    if c.to_int() >= 0xD800 && c.to_int() <= 0xDFFF {
      well_formed.write_char('\uFFFD')
    } else {
      well_formed.write_char(c)
    }
  }
  let out = StringBuilder()
  let hex = "0123456789ABCDEF"
  for byte in @utf8.encode(well_formed.to_string()[:]) {
    let n = byte.to_int()
    if (n >= 48 && n <= 57) ||
      (n >= 65 && n <= 90) ||
      (n >= 97 && n <= 122) ||
      "-_.!~*'()".contains(n.unsafe_to_char().to_string()) {
      out.write_char(n.unsafe_to_char())
    } else {
      out.write_char('%')
      out.write_char(hex[n / 16].to_int().unsafe_to_char())
      out.write_char(hex[n % 16].to_int().unsafe_to_char())
    }
  }
  out.to_string()
}

///|
fn inline_heading_fragment(heading : Token) -> String {
  let out = StringBuilder()
  let pending = heading.children.rev()
  while !pending.is_empty() {
    let token = pending.pop().unwrap()
    if ["characterEscapeValue", "codeTextData", "data", "mathTextData"].contains(
        token.kind,
      ) {
      out.write_string(token.text)
    }
    if !["image", "reference", "resource"].contains(token.kind) {
      pending.append(token.children.rev())
    }
  }
  let filtered = StringBuilder()
  for c in lowercase(out.to_string()) {
    if @ucd.general_category(c)
      is (Lu | Ll | Lt | Lm | Lo | Mn | Mc | Me | Nd | Nl | No | Pc) ||
      c == '-' {
      filtered.write_char(c)
    } else if c == ' ' {
      filtered.write_char('-')
    }
  }
  "#" + inline_encode_component(filtered.to_string())
}

///|
fn inline_unescape_destination(token : Token) -> String {
  let parts = inline_descendants(token, ["characterEscapeValue", "data"])
  if parts.is_empty() {
    inline_remove_backslash_escapes(token.text)
  } else {
    parts.map(t => t.text).join("")
  }
}

///|
fn inline_md051(doc : Document, options : @json.Json) -> Array[Finding] {
  let out = []
  let ignore_case = option_bool(options, "ignore_case", false)
  let pattern = option_string(options, "ignored_pattern", "")
  let fragments : Map[String, Int32] = Map([])
  fragments["#top"] = 0
  for heading in inline_tokens(doc, ["atxHeadingText", "setextHeadingText"]) {
    let fragment = inline_heading_fragment(heading)
    if fragment == "#" {
      continue
    }
    let count = fragments.get(fragment).unwrap_or(0)
    if count > 0 {
      fragments[fragment + "-" + count.to_string()] = 0
    }
    fragments[fragment] = count + 1
    for
      m in inline_matches("\\{(#[a-z\\d]+(?:[-_]+[a-z\\d]+)*)\\}", heading.text) {
      let key = inline_group(m, 1)
      if !fragments.contains(key) {
        fragments[key] = 1
      }
    }
  }
  for html in inline_tokens(doc, ["htmlText"], html_flow=true) {
    match inline_html_tag(html) {
      Some((name, false)) => {
        let anchor = match inline_html_attribute(html.text, "id") {
          Some(value) => Some(value)
          None =>
            if lowercase(name) == "a" {
              inline_html_attribute(html.text, "name")
            } else {
              None
            }
        }
        match anchor {
          Some(a) => fragments["#" + a] = 0
          None => ()
        }
      }
      _ => ()
    }
  }
  let math_ranges = inline_math_ranges(doc)
  for link in inline_tokens(doc, ["link", "definition"]) {
    if inline_in_math_range(math_ranges, link) {
      continue
    }
    let destinations = inline_descendants(link, [
      if link.kind == "link" {
        "resourceDestinationString"
      } else {
        "definitionDestinationString"
      },
    ])
    let docfx = parent_of_type(doc, link, ["atxHeadingText"])
      .map(t => inline_children(t).length() == 1)
      .unwrap_or(false)
    for destination in destinations {
      let text = inline_unescape_destination(destination)
      if docfx && text.has_prefix("#tab/") {
        continue
      }
      if text.length() <= 1 || !text.has_prefix("#") {
        continue
      }
      let tail = inline_slice(text, 1, text.length())
      let encoded = "#" + inline_encode_component(tail)
      if fragments.contains(encoded) ||
        regex_matches("^#(?:L\\d+(?:C\\d+)?-L\\d+(?:C\\d+)?|L\\d+)$", encoded) ||
        regex_matches(if pattern.is_empty() { "^$" } else { pattern }, tail) {
        continue
      }
      let lower = lowercase(text)
      let mut mixed : String? = None
      for key in fragments.keys() {
        if lowercase(key) == lower {
          mixed = Some(key)
          break
        }
      }
      let single_line = link.start.line == link.end.line
      let context = if single_line { Some(link.text) } else { None }
      let column = if single_line { link.start.column } else { 1 }
      let length = if single_line {
        link.end.column - link.start.column
      } else {
        0
      }
      match mixed {
        Some(expected) =>
          if !ignore_case && expected != text {
            inline_add(
              out,
              "MD051",
              link.start.line,
              column~,
              length~,
              context?,
              detail="Expected: " + expected + "; Actual: " + text,
              fix?=if single_line {
                Some(
                  inline_fix(
                    link.start.line,
                    destination.start.column,
                    destination.end.column - destination.start.column,
                    insert=expected,
                  ),
                )
              } else {
                None
              },
            )
          }
        None =>
          inline_add(out, "MD051", link.start.line, column~, length~, context?)
      }
    }
  }
  out
}

///|
fn inline_default_strings(
  options : @json.Json,
  key : String,
  fallback : Array[String],
) -> Array[String] {
  match options {
    Object(m) =>
      if m.contains(key) {
        option_strings(options, key)
      } else {
        fallback
      }
    _ => fallback
  }
}

///|
fn inline_md052(doc : Document, options : @json.Json) -> Array[Finding] {
  let out = []
  let ignored = inline_default_strings(options, "ignored_labels", ["x"])
  let data = inline_references(doc)
  let dictionaries = if option_bool(options, "shortcut_syntax", false) {
    [data.references, data.shortcuts]
  } else {
    [data.references]
  }
  for dictionary in dictionaries {
    for label, locations in dictionary {
      if data.definitions.contains(label) || ignored.contains(label) {
        continue
      }
      for location in locations {
        let context = inline_slice(
          inline_line(doc, location.0 + 1),
          location.1,
          location.1 + location.2,
        )
        inline_add(
          out,
          "MD052",
          location.0 + 1,
          column=location.1 + 1,
          length=context.length(),
          context~,
          detail="Missing link or image reference definition: \"" + label + "\"",
        )
      }
    }
  }
  out
}

///|
fn inline_md053(doc : Document, options : @json.Json) -> Array[Finding] {
  let out = []
  let ignored = inline_default_strings(options, "ignored_definitions", ["//"])
  let data = inline_references(doc)
  let unwanted = []
  for label, definition in data.definitions {
    if !ignored.contains(label) &&
      !data.references.contains(label) &&
      !data.shortcuts.contains(label) {
      unwanted.push((label, definition.0, "Unused"))
    }
  }
  for duplicate in data.duplicates {
    if !ignored.contains(duplicate.0) {
      unwanted.push((duplicate.0, duplicate.1, "Duplicate"))
    }
  }
  for (label, index, category) in unwanted {
    let line = inline_line(doc, index + 1)
    let prefix = inline_matches("^ {0,3}\\[([^\\]]*[^\\\\])\\]:", line)
    let rest = if prefix.is_empty() {
      line
    } else {
      inline_slice(line, prefix[0].end, line.length())
    }
    inline_add(
      out,
      "MD053",
      index + 1,
      column=1,
      length=line.length(),
      detail=category + " link or image reference definition: \"" + label + "\"",
      context=inline_ellipsify(line),
      fix?=if !inline_trim(rest).is_empty() {
        Some(inline_fix(index + 1, 1, -1))
      } else {
        None
      },
    )
  }
  out
}

///|
fn inline_autolinkable(destination : String) -> Bool {
  is_absolute_url(destination) &&
  !destination.contains(" ") &&
  !destination.contains("<") &&
  !destination.contains(">")
}

///|
fn inline_escape_characters(text : String, characters : String) -> String {
  let out = StringBuilder()
  for c in text {
    if characters.contains(c.to_string()) {
      out.write_char('\\')
    }
    out.write_char(c)
  }
  out.to_string()
}

///|
fn inline_remove_backslash_escapes(text : String) -> String {
  let out = StringBuilder()
  let mut i = 0
  while i < text.length() {
    if text[i] == 92 &&
      i + 1 < text.length() &&
      "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".contains(
        inline_slice(text, i + 1, i + 2),
      ) {
      i += 1
    }
    out.write_string(inline_slice(text, i, i + 1))
    i += 1
  }
  out.to_string()
}

///|
fn inline_md054(doc : Document, options : @json.Json) -> Array[Finding] {
  let out = []
  let autolink = option_bool(options, "autolink", true)
  let inline_style = option_bool(options, "inline", true)
  let full = option_bool(options, "full", true)
  let collapsed = option_bool(options, "collapsed", true)
  let shortcut = option_bool(options, "shortcut", true)
  let url_inline = option_bool(options, "url_inline", true)
  if autolink && inline_style && full && collapsed && shortcut && url_inline {
    return out
  }
  let definitions = inline_references(doc).definitions
  for link in inline_tokens(doc, ["autolink", "image", "link"]) {
    let image = link.kind == "image"
    let mut label = ""
    let mut destination = ""
    let mut error = false
    if link.kind == "autolink" {
      let destinations = inline_descendants(link, [
        "autolinkEmail", "autolinkProtocol",
      ])
      destination = if destinations.is_empty() {
        ""
      } else {
        destinations[0].text
      }
      label = destination
      error = !autolink && !destination.is_empty()
    } else {
      let labels = inline_path(link, [["label"], ["labelText"]])
      label = if labels.is_empty() { "" } else { labels[0].text }
      let resource = inline_link_resource(link)
      destination = resource
        .bind(t => inline_first(t, "resourceDestinationString"))
        .map(t => t.text)
        .unwrap_or("")
      if !destination.is_empty() {
        let title = resource
          .bind(t => inline_first(t, "resourceTitleString"))
          .map(t => t.text)
          .unwrap_or("")
        error = !inline_style ||
          (
            !url_inline &&
            autolink &&
            !image &&
            title.is_empty() &&
            label == destination &&
            inline_autolinkable(destination)
          )
      } else {
        let reference = inline_reference(link)
        let reference_string = reference.bind(inline_reference_string)
        let key = inline_normalize_label(
          reference_string.map(t => t.text).unwrap_or(label),
        )
        destination = definitions.get(key).map(d => d.1).unwrap_or("")
        error = !destination.is_empty() &&
          (if reference is None {
            !shortcut
          } else if reference_string is None {
            !collapsed
          } else {
            !full
          })
      }
    }
    if !error {
      continue
    }
    let single = link.start.line == link.end.line
    let mut fix : Fix? = None
    if single {
      let can_inline = inline_style && !label.is_empty()
      let can_autolink = autolink && !image && inline_autolinkable(destination)
      let insert = if can_inline && (url_inline || !can_autolink) {
        (if image { "!" } else { "" }) +
        "[" +
        inline_escape_characters(label, "[]") +
        "](" +
        inline_escape_characters(destination, "()") +
        ")"
      } else if can_autolink {
        "<" + inline_remove_backslash_escapes(destination) + ">"
      } else {
        ""
      }
      if !insert.is_empty() {
        fix = Some(
          inline_fix(
            link.start.line,
            link.start.column,
            link.end.column - link.start.column,
            insert~,
          ),
        )
      }
    }
    inline_add(
      out,
      "MD054",
      link.start.line,
      column=if single { link.start.column } else { 1 },
      length=if single { link.end.column - link.start.column } else { 0 },
      context=inline_context(inline_first_line(link.text)),
      fix?,
    )
  }
  out
}

///|
fn inline_cells(row : Token) -> Array[Token] {
  row.children.filter(t => {
    ["tableData", "tableHeader", "tableDelimiter"].contains(t.kind)
  })
}

///|
fn inline_md055(doc : Document, options : @json.Json) -> Array[Finding] {
  let out = []
  let style = option_string(options, "style", "consistent")
  let mut expected = if style.is_empty() { "consistent" } else { style }
  let mut expected_leading = expected != "no_leading_or_trailing" &&
    expected != "trailing_only"
  let mut expected_trailing = expected != "no_leading_or_trailing" &&
    expected != "leading_only"
  let mut table = -1
  for row in inline_tokens(doc, ["tableLintDelimiterRow", "tableLintRow"]) {
    let owner = parent_of_type(doc, row, ["tableLint"])
      .map(t => t.id)
      .unwrap_or(-1)
    if style == "per_table" && owner != table {
      expected = "consistent"
      table = owner
    }
    let cells = inline_cells(row)
    if cells.is_empty() {
      continue
    }
    let first = cells[0]
    let last = cells[cells.length() - 1]
    let starts = first.children.filter(t => {
      !["linePrefix", "whitespace"].contains(t.kind)
    })
    let ends = last.children.filter(t => {
      !["linePrefix", "whitespace"].contains(t.kind)
    })
    let actual_leading = !starts.is_empty() &&
      starts[0].kind == "tableCellDivider"
    let actual_trailing = !ends.is_empty() &&
      ends[ends.length() - 1].kind == "tableCellDivider"
    let actual = if actual_leading {
      if actual_trailing {
        "leading_and_trailing"
      } else {
        "leading_only"
      }
    } else if actual_trailing {
      "trailing_only"
    } else {
      "no_leading_or_trailing"
    }
    if expected == "consistent" {
      expected = actual
      expected_leading = actual_leading
      expected_trailing = actual_trailing
    }
    if actual_leading != expected_leading {
      let divider = first.children.filter(t => t.kind == "tableCellDivider")
      let content = first.children.filter(t => t.kind == "tableContent")
      let column = if actual_leading && !divider.is_empty() {
        divider[0].start.column
      } else if row.kind == "tableLintDelimiterRow" {
        row.start.column
      } else if !content.is_empty() {
        content[0].start.column
      } else {
        first.start.column
      }
      inline_add(
        out,
        "MD055",
        first.start.line,
        column~,
        length=1,
        detail="Expected: " +
          expected +
          "; Actual: " +
          actual +
          "; " +
          (if expected_leading { "Missing" } else { "Unexpected" }) +
          " leading pipe",
      )
    }
    if actual_trailing != expected_trailing {
      let divider = last.children.filter(t => t.kind == "tableCellDivider")
      let column = if actual_trailing && !divider.is_empty() {
        divider[divider.length() - 1].start.column
      } else {
        row.end.column - 1
      }
      inline_add(
        out,
        "MD055",
        last.end.line,
        column~,
        length=1,
        detail="Expected: " +
          expected +
          "; Actual: " +
          actual +
          "; " +
          (if expected_trailing { "Missing" } else { "Unexpected" }) +
          " trailing pipe",
      )
    }
  }
  out
}

///|
fn inline_md056(doc : Document) -> Array[Finding] {
  let out = []
  let mut expected = 0
  let mut table = -1
  for row in inline_tokens(doc, ["tableLintDelimiterRow", "tableLintRow"]) {
    let owner = parent_of_type(doc, row, ["tableLint"])
      .map(t => t.id)
      .unwrap_or(-1)
    if table != owner {
      expected = 0
      table = owner
    }
    let cells = inline_cells(row)
    let actual = cells.length()
    if expected == 0 {
      expected = actual
    }
    if actual < expected {
      inline_add(
        out,
        "MD056",
        row.end.line,
        column=row.end.column - 1,
        length=1,
        detail="Expected: " +
          expected.to_string() +
          "; Actual: " +
          actual.to_string() +
          "; Too few cells, row will be missing data",
      )
    } else if actual > expected {
      let column = cells[expected].start.column
      inline_add(
        out,
        "MD056",
        row.end.line,
        column~,
        length=row.end.column - column,
        detail="Expected: " +
          expected.to_string() +
          "; Actual: " +
          actual.to_string() +
          "; Too many cells, extra data will be missing",
      )
    }
  }
  out
}

///|
fn inline_index(text : String, pattern : String) -> Int32 {
  if pattern.length() > text.length() {
    return -1
  }
  for i in 0..<=(text.length() - pattern.length()) {
    if inline_slice(text, i, i + pattern.length()) == pattern {
      return i
    }
  }
  -1
}

///|
fn inline_blank(text : String) -> Bool {
  let mut remaining = text
  while true {
    let start = inline_index(remaining, "<!--")
    let end = inline_index(remaining, "-->")
    if end >= 0 && (start < 0 || end < start) {
      remaining = inline_slice(remaining, end + 3, remaining.length())
    } else if start >= 0 && end >= 0 {
      remaining = inline_slice(remaining, 0, start) +
        inline_slice(remaining, end + 3, remaining.length())
    } else if start >= 0 {
      remaining = inline_slice(remaining, 0, start)
    } else {
      break
    }
  }
  inline_trim(remaining.replace_all(old=">", new="")).is_empty()
}

///|
fn inline_quote_prefix(doc : Document, line : Int32) -> String {
  let prefix = inline_tokens(doc, ["blockQuotePrefix", "linePrefix"])
    .filter(t => t.start.line == line)
    .map(t => t.text)
    .join("")
  let (_, end) = inline_trim_bounds(prefix)
  inline_slice(prefix, 0, end) + "\n"
}

///|
fn inline_md058(doc : Document) -> Array[Finding] {
  let out = []
  for table in inline_tokens(doc, ["tableLint"]) {
    let first = table.start.line
    let last = table.end.line
    if !inline_blank(inline_line(doc, first - 1)) {
      inline_add(
        out,
        "MD058",
        first,
        context=inline_context(inline_trim(inline_line(doc, first))),
        fix=inline_fix(first, 1, 0, insert=inline_quote_prefix(doc, first)),
      )
    }
    if !inline_blank(inline_line(doc, last + 1)) {
      inline_add(
        out,
        "MD058",
        last,
        context=inline_context(inline_trim(inline_line(doc, last))),
        fix=inline_fix(last + 1, 1, 0, insert=inline_quote_prefix(doc, last)),
      )
    }
  }
  out
}

///|
fn inline_normalize_prohibited(text : String) -> String {
  let out = StringBuilder()
  let mut space = false
  let mut written = false
  for c in text {
    let code = c.to_int()
    if inline_word(code) && code != 95 {
      if space && written {
        out.write_char(' ')
      }
      out.write_string(lowercase(c.to_string()))
      written = true
      space = false
    } else {
      space = true
    }
  }
  out.to_string()
}

///|
fn inline_md059(doc : Document, options : @json.Json) -> Array[Finding] {
  let out = []
  let prohibited = inline_default_strings(options, "prohibited_texts", [
    "click here", "here", "link", "more",
  ]).map(inline_normalize_prohibited)
  if prohibited.is_empty() {
    return out
  }
  let math_ranges = inline_math_ranges(doc)
  for link in inline_tokens(doc, ["link"]) {
    if inline_in_math_range(math_ranges, link) {
      continue
    }
    let labels = inline_path(link, [["label"], ["labelText"]])
    for label in labels {
      if inline_children(label).any(t => {
          t.kind == "codeText" || t.kind == "htmlText"
        }) {
        continue
      }
      if prohibited.contains(inline_normalize_prohibited(label.text)) {
        inline_add(
          out,
          "MD059",
          label.start.line,
          column=if label.start.line == label.end.line {
            label.start.column
          } else {
            1
          },
          length=if label.start.line == label.end.line {
            label.end.column - label.start.column
          } else {
            0
          },
          context=inline_context(
            inline_normalize_label_context(
              inline_label_source(doc, link, label),
            ),
          ),
        )
      }
    }
  }
  out
}

///|
fn inline_table_add(
  out : Array[Finding],
  doc : Document,
  line : Int32,
  column : Int32,
  detail : String,
  fix? : Fix,
) -> Unit {
  let fix = match fix {
    Some(value) =>
      if value.insert_text == " " &&
        regex_matches(
          "^[>\\s]*[-+*]$",
          inline_slice(inline_line(doc, line), 0, value.column - 1),
        ) {
        None
      } else {
        Some(value)
      }
    None => None
  }
  inline_add(out, "MD060", line, column~, length=1, detail~, fix?)
}

///|
fn inline_divider_columns(doc : Document, row : Token) -> Array[(Int32, Int32)] {
  inline_descendants(row, ["tableCellDivider"]).map(t => {
    (
      t.start.column,
      display_width(
        inline_slice(inline_line(doc, row.start.line), 0, t.start.column - 1),
      ),
    )
  })
}

///|
fn inline_aligned(
  doc : Document,
  rows : Array[Token],
  detail : String,
) -> Array[Finding] {
  let out = []
  if rows.is_empty() {
    return out
  }
  let header = inline_divider_columns(doc, rows[0])
  for i in 1..<rows.length() {
    let remaining = header.map(c => c.1)
    for divider in inline_divider_columns(doc, rows[i]) {
      if remaining.is_empty() {
        continue
      }
      let mut index = -1
      for j, width in remaining {
        if width == divider.1 {
          index = j
          break
        }
      }
      if index >= 0 {
        remaining.remove(index) |> ignore
      } else {
        inline_table_add(out, doc, rows[i].start.line, divider.0, detail)
      }
    }
  }
  out
}

///|
fn inline_md060(doc : Document, options : @json.Json) -> Array[Finding] {
  let out = []
  let style = option_string(options, "style", "any")
  let style = if style.is_empty() { "any" } else { style }
  let aligned = style == "any" || style == "aligned"
  let compact = style == "any" || style == "compact"
  let tight = style == "any" || style == "tight"
  for table in inline_tokens(doc, ["tableLint"]) {
    let rows = inline_descendants(table, [
      "tableLintDelimiterRow", "tableLintRow",
    ])
    let aligned_errors = if aligned {
      inline_aligned(
        doc, rows, "Table pipe does not align with header for style \"aligned\"",
      )
    } else {
      []
    }
    let compact_errors = []
    let tight_errors = []
    if (compact || tight) && !(aligned && aligned_errors.is_empty()) {
      if option_bool(options, "aligned_delimiter", false) {
        let first_rows = if rows.length() > 2 {
          [rows[0], rows[1]]
        } else {
          rows
        }
        let errors = inline_aligned(
          doc, first_rows, "Table pipe does not align with header for option \"aligned_delimiter\"",
        )
        compact_errors.append(errors)
        tight_errors.append(errors)
      }
      for row in rows {
        let tokens = inline_descendants(row, [
          "tableCellDivider", "tableContent", "whitespace",
        ])
        for i, token in tokens {
          if token.kind != "tableCellDivider" {
            continue
          }
          let line = token.start.line
          let column = token.start.column
          if i > 0 {
            let previous = tokens[i - 1]
            if previous.kind == "whitespace" {
              if previous.text.length() != 1 {
                inline_table_add(
                  compact_errors,
                  doc,
                  line,
                  column,
                  "Table pipe has extra space to the left for style \"compact\"",
                  fix=inline_fix(
                    line,
                    previous.start.column,
                    previous.text.length() - 1,
                  ),
                )
              }
              inline_table_add(
                tight_errors,
                doc,
                line,
                column,
                "Table pipe has space to the left for style \"tight\"",
                fix=inline_fix(
                  line,
                  previous.start.column,
                  previous.text.length(),
                ),
              )
            } else if previous.kind != "tableContent" ||
              !previous.text.is_empty() {
              inline_table_add(
                compact_errors,
                doc,
                line,
                column,
                "Table pipe is missing space to the left for style \"compact\"",
                fix=inline_fix(line, previous.end.column, 0, insert=" "),
              )
            }
          }
          if i + 1 < tokens.length() {
            let next = tokens[i + 1]
            if next.kind == "whitespace" {
              if next.end.column != row.end.column {
                if next.text.length() != 1 {
                  inline_table_add(
                    compact_errors,
                    doc,
                    line,
                    column,
                    "Table pipe has extra space to the right for style \"compact\"",
                    fix=inline_fix(
                      line,
                      next.start.column,
                      next.text.length() - 1,
                    ),
                  )
                }
                inline_table_add(
                  tight_errors,
                  doc,
                  line,
                  column,
                  "Table pipe has space to the right for style \"tight\"",
                  fix=inline_fix(line, next.start.column, next.text.length()),
                )
              }
            } else if next.kind != "tableContent" || !next.text.is_empty() {
              inline_table_add(
                compact_errors,
                doc,
                line,
                column,
                "Table pipe is missing space to the right for style \"compact\"",
                fix=inline_fix(line, next.start.column, 0, insert=" "),
              )
            }
          }
        }
      }
    }
    let mut chosen = aligned_errors
    if compact && (!aligned || compact_errors.length() < chosen.length()) {
      chosen = compact_errors
    }
    if tight &&
      (tight_errors.length() < chosen.length() || (!aligned && !compact)) {
      chosen = tight_errors
    }
    out.append(chosen)
  }
  out
}

///|
fn rules_inline(
  doc : Document,
  rule : String,
  options : @json.Json,
) -> Array[Finding] {
  match rule {
    "MD011" => inline_md011(doc)
    "MD033" => inline_md033(doc, options)
    "MD034" => inline_md034(doc)
    "MD037" => inline_md037(doc)
    "MD038" => inline_md038(doc)
    "MD039" => inline_md039(doc)
    "MD042" => inline_md042(doc)
    "MD044" => inline_md044(doc, options)
    "MD045" => inline_md045(doc)
    "MD049" | "MD050" => inline_md049_050(doc, rule, options)
    "MD051" => inline_md051(doc, options)
    "MD052" => inline_md052(doc, options)
    "MD053" => inline_md053(doc, options)
    "MD054" => inline_md054(doc, options)
    "MD055" => inline_md055(doc, options)
    "MD056" => inline_md056(doc)
    "MD058" => inline_md058(doc)
    "MD059" => inline_md059(doc, options)
    "MD060" => inline_md060(doc, options)
    _ => []
  }
}
