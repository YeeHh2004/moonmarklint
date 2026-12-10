///|
/// The ecosystem parser follows the stricter historical GFM table delimiter
/// rule. markdownlint 0.42.2/micromark also recognizes one- and two-hyphen
/// delimiters and a table that interrupts a paragraph. Recover only tables the
/// AST did not already produce; semantic inline tokens remain owned by the AST.
priv struct TableLine {
  from : Int32
  to : Int32
}

///|
fn table_original_line(doc : Document, line : Int32) -> String {
  if line < 1 || line > doc.lines.length() {
    return ""
  }
  let from = doc.line_offsets[line - 1]
  syn_slice(doc.source, from, from + doc.lines[line - 1].length())
}

///|
fn table_line_bounds(doc : Document, line : Int32) -> TableLine {
  let raw = table_original_line(doc, line)
  let offset = doc.line_offsets[line - 1]
  let mut start = 0
  // Strip quote containers, retaining their whitespace as separate prefix
  // syntax. Ordinary indentation stays in the row range for exact columns.
  let mut probe = 0
  while probe < raw.length() && probe < 3 && raw[probe] == 32 {
    probe += 1
  }
  while probe < raw.length() && raw[probe] == 62 {
    probe += 1
    if probe < raw.length() && (raw[probe] == 32 || raw[probe] == 9) {
      probe += 1
    }
    start = probe
    while probe < raw.length() && probe - start < 3 && raw[probe] == 32 {
      probe += 1
    }
  }
  { from: offset + start, to: offset + raw.length(), }
}

///|
fn table_pipes(source : String, from : Int32, to : Int32) -> Array[Int32] {
  let result = []
  let mut i = from
  while i < to {
    if source[i] == 92 {
      let mut slashes = 1
      let mut j = i - 1
      while j >= from && source[j] == 92 {
        slashes += 1
        j -= 1
      }
      if slashes % 2 == 1 {
        i += 2
        continue
      }
    }
    if source[i] == 124 {
      result.push(i)
    }
    i += 1
  }
  result
}

///|
fn table_cell_bounds(
  source : String,
  from : Int32,
  to : Int32,
) -> Array[(Int32, Int32, Bool, Bool)] {
  let pipes = table_pipes(source, from, to)
  if pipes.is_empty() {
    return [(from, to, false, false)]
  }
  let starts = [from]
  starts.append(pipes.map(p => p + 1))
  let ends = pipes.copy()
  ends.push(to)
  let result = []
  for i in 0..<starts.length() {
    let a = starts[i]
    let b = ends[i]
    let empty_edge = (i == 0 || i == starts.length() - 1) &&
      syn_slice(source, a, b).trim().is_empty()
    if empty_edge {
      continue
    }
    let leading = i > 0
    let trailing = i + 2 == starts.length() &&
      syn_slice(source, starts[starts.length() - 1], to).trim().is_empty()
    result.push((a, b, leading, trailing))
  }
  result
}

///|
fn table_delimiter_cell(source : String, from : Int32, to : Int32) -> Bool {
  let value = syn_slice(source, from, to).trim().to_owned()
  if value.is_empty() {
    return false
  }
  let mut a = 0
  let mut b = value.length()
  if value[a] == 58 {
    a += 1
  }
  if b > a && value[b - 1] == 58 {
    b -= 1
  }
  if a >= b {
    return false
  }
  for i in a..<b {
    if value[i] != 45 {
      return false
    }
  }
  true
}

///|
fn table_delimiter(doc : Document, line : Int32) -> Bool {
  let bounds = table_line_bounds(doc, line)
  if table_pipes(doc.source, bounds.from, bounds.to).is_empty() {
    return false
  }
  let cells = table_cell_bounds(doc.source, bounds.from, bounds.to)
  !cells.is_empty() &&
  cells.all(cell => table_delimiter_cell(doc.source, cell.0, cell.1))
}

///|
fn table_starts_block(text : String) -> Bool {
  let value = text.trim_start().to_owned()
  if value.is_empty() {
    return true
  }
  if value.has_prefix(">") ||
    value.has_prefix("#") ||
    value.has_prefix("```") ||
    value.has_prefix("~~~") ||
    value.has_prefix(":::") {
    return true
  }
  if value.has_prefix("- ") || value.has_prefix("* ") || value.has_prefix("+ ") {
    return true
  }
  let mut i = 0
  while i < value.length() && value[i] >= 48 && value[i] <= 57 {
    i += 1
  }
  i > 0 &&
  i + 1 < value.length() &&
  (value[i] == 46 || value[i] == 41) &&
  (value[i + 1] == 32 || value[i + 1] == 9)
}

///|
fn table_build(doc : Document, header_line : Int32, last_line : Int32) -> Token {
  let header = table_line_bounds(doc, header_line)
  let last = table_line_bounds(doc, last_line)
  let builder = SyntaxBuilder::{
    source: doc.source,
    lines: doc.lines,
    offsets: doc.line_offsets,
    flat: [],
    missing: [],
  }
  let id = builder.reserve("tableLint", header.from, last.to, -1)
  let children = [table_lint_row(builder, header, "tableHeader", id)]
  children.push(
    table_lint_row(
      builder,
      table_line_bounds(doc, header_line + 1),
      "tableDelimiter",
      id,
    ),
  )
  for line in (header_line + 2)..<=last_line {
    children.push(
      table_lint_row(builder, table_line_bounds(doc, line), "tableData", id),
    )
  }
  builder.finish(id, children)
}

///|
fn table_lint_row(
  builder : SyntaxBuilder,
  line : TableLine,
  kind : String,
  parent : Int32,
) -> Token {
  let row_kind = if kind == "tableDelimiter" {
    "tableLintDelimiterRow"
  } else {
    "tableLintRow"
  }
  let row_id = builder.reserve(row_kind, line.from, line.to, parent)
  let cells = []
  for
    (a, b, leading, trailing) in table_cell_bounds(
      builder.source,
      line.from,
      line.to,
    ) {
    let cell_from = if leading { a - 1 } else { a }
    let cell_to = if trailing { b + 1 } else { b }
    let cell_id = builder.reserve(kind, cell_from, cell_to, row_id)
    let children = []
    if leading {
      children.push(builder.leaf("tableCellDivider", a - 1, a, cell_id))
    }
    let mut left = a
    let mut right = b
    while left < right && syn_space(builder.source[left]) {
      left += 1
    }
    while right > left && syn_space(builder.source[right - 1]) {
      right -= 1
    }
    if a < left {
      children.push(builder.leaf("whitespace", a, left, cell_id))
    }
    children.push(builder.leaf("tableContent", left, right, cell_id))
    if right < b {
      children.push(builder.leaf("whitespace", right, b, cell_id))
    }
    if trailing {
      children.push(builder.leaf("tableCellDivider", b, b + 1, cell_id))
    }
    cells.push(builder.finish(cell_id, children))
  }
  builder.finish(row_id, cells)
}

///|
fn table_container_prefix(doc : Document, line : Int32) -> String {
  let bounds = table_line_bounds(doc, line)
  syn_slice(doc.source, doc.line_offsets[line - 1], bounds.from)
}

///|
fn table_forbidden_line(doc : Document, line : Int32) -> Bool {
  tokens_of(doc, ["codeFenced", "codeIndented", "mathFlow", "htmlFlow"]).any(token => {
    token.start.line <= line && line <= token.end.line
  })
}

///|
fn syntax_postprocess_tables(doc : Document) -> Document {
  let additions : Array[Token] = []
  let mut line = 2
  while line <= doc.lines.length() {
    if table_forbidden_line(doc, line) || !table_delimiter(doc, line) {
      line += 1
      continue
    }
    let header = table_line_bounds(doc, line - 1)
    let delimiter = table_line_bounds(doc, line)
    let header_cells = table_cell_bounds(doc.source, header.from, header.to)
    let delimiter_cells = table_cell_bounds(
      doc.source,
      delimiter.from,
      delimiter.to,
    )
    let prefix = table_container_prefix(doc, line)
    let header_text = syn_slice(doc.source, header.from, header.to)
    if table_forbidden_line(doc, line - 1) ||
      table_container_prefix(doc, line - 1) != prefix ||
      table_starts_block(header_text) ||
      table_pipes(doc.source, header.from, header.to).is_empty() ||
      header_cells.length() != delimiter_cells.length() {
      line += 1
      continue
    }
    let mut last = line
    while last + 1 <= doc.lines.length() {
      let text = table_original_line(doc, last + 1)
      let bounds = table_line_bounds(doc, last + 1)
      let content = syn_slice(doc.source, bounds.from, bounds.to)
      if table_forbidden_line(doc, last + 1) ||
        table_container_prefix(doc, last + 1) != prefix ||
        text.trim().is_empty() ||
        table_starts_block(content) {
        break
      }
      last += 1
    }
    additions.push(table_build(doc, line - 1, last))
    line = last + 1
  }
  if additions.is_empty() {
    return doc
  }
  let roots = doc.tokens.copy()
  roots.append(additions)
  roots.sort_by((a, b) => {
    let order = a.start.offset.compare(b.start.offset)
    if order != 0 {
      order
    } else {
      a.kind.compare(b.kind)
    }
  })
  let flat_tokens : Array[Token] = []
  let tokens = roots.map(token => syn_reindex(token, -1, flat_tokens))
  { ..doc, tokens, flat_tokens, }
}
