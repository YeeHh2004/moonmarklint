///|
/// CommonMark container indentation is syntax, not surplus whitespace. Recover
/// its source spans from AST list markers and quote prefixes without reparsing
/// paragraph text as Markdown.
fn prefix_leaf(
  doc : Document,
  kind : String,
  parent : Int32,
  line : Int32,
  from : Int32,
  to : Int32,
) -> Token {
  let offset = doc.line_offsets[line - 1]
  {
    id: -1,
    parent_id: parent,
    kind,
    text: syn_slice(doc.source, offset + from, offset + to),
    start: { line, column: from + 1, offset: offset + from, },
    end: { line, column: to + 1, offset: offset + to, },
    children: [],
  }
}

///|
fn prefix_list_baseline(
  items : Array[Token],
  line : Int32,
  from : Int32,
) -> (Int32, Int32) {
  let mut baseline = 0
  let mut owner = -1
  for item in items {
    // The current item marker is not indentation for itself. A preceding
    // marker on this line ("- > quote") does establish container indentation.
    if item.start.line == line && item.start.column - 1 >= from {
      continue
    }
    if item.end.column - 1 > baseline {
      baseline = item.end.column - 1
      owner = item.parent_id
    }
  }
  (baseline, owner)
}

///|
fn prefix_add(additions : Map[Int32, Array[Token]], token : Token) -> Unit {
  if token.end.offset <= token.start.offset {
    return
  }
  match additions.get(token.parent_id) {
    Some(items) => items.push(token)
    None => additions[token.parent_id] = [token]
  }
}

///|
/// Recover a list item marker that CommonMark keeps as paragraph text but
/// micromark recognizes as an inconsistently-indented item. Recovery is
/// limited to the source range of an already parsed list of the same kind.
fn prefix_item_span(line : String) -> (String, Int32, Int32, Int32)? {
  let mut start = 0
  while start < line.length() && block_space(line[start]) {
    start += 1
  }
  if start >= line.length() {
    return None
  }
  let mut marker_end = start
  let mut kind = ""
  if [42, 43, 45].contains(line[start].to_int()) {
    marker_end = start + 1
    kind = "listUnordered"
  } else if line[start] >= 48 && line[start] <= 57 {
    while marker_end < line.length() &&
          marker_end - start < 9 &&
          line[marker_end] >= 48 &&
          line[marker_end] <= 57 {
      marker_end += 1
    }
    if marker_end == start ||
      marker_end >= line.length() ||
      !(line[marker_end] == 41 || line[marker_end] == 46) {
      return None
    }
    marker_end += 1
    kind = "listOrdered"
  } else {
    return None
  }
  let mut end = marker_end
  while end < line.length() && block_space(line[end]) {
    end += 1
  }
  if end == marker_end {
    return None
  }
  Some((kind, start, marker_end, end))
}

///|
fn prefix_recovered_item(
  doc : Document,
  list : Token,
  line : Int32,
  start : Int32,
  marker_end : Int32,
  end : Int32,
) -> Token {
  let prefix = prefix_leaf(doc, "listItemPrefix", list.id, line, start, end)
  let children = []
  if list.kind == "listOrdered" {
    children.push(
      prefix_leaf(doc, "listItemValue", prefix.id, line, start, marker_end - 1),
    )
    children.push(
      prefix_leaf(
        doc,
        "listItemMarker",
        prefix.id,
        line,
        marker_end - 1,
        marker_end,
      ),
    )
  } else {
    children.push(
      prefix_leaf(doc, "listItemMarker", prefix.id, line, start, marker_end),
    )
  }
  children.push(
    prefix_leaf(
      doc,
      "listItemPrefixWhitespace",
      prefix.id,
      line,
      marker_end,
      end,
    ),
  )
  { ..prefix, children, }
}

///|
fn prefix_rebuild(token : Token, additions : Map[Int32, Array[Token]]) -> Token {
  let children = token.children
    .filter(t => t.kind != "linePrefix" && t.kind != "listItemIndent")
    .map(t => prefix_rebuild(t, additions))
  match additions.get(token.id) {
    Some(extra) => children.append(extra)
    None => ()
  }
  children.sort_by((a, b) => a.start.offset.compare(b.start.offset))
  { ..token, children, }
}

///|
fn normalize_prefixes(doc : Document) -> Document {
  let lists = tokens_of(doc, ["listOrdered", "listUnordered"])
  let quotes = tokens_of(doc, ["blockQuotePrefix"])
  let quotes_by_line : Map[Int32, Array[Token]] = Map([])
  for quote in quotes {
    match quotes_by_line.get(quote.start.line) {
      Some(items) => items.push(quote)
      None => quotes_by_line[quote.start.line] = [quote]
    }
  }
  let items_by_line : Map[Int32, Array[Token]] = Map([])
  for list in lists {
    let prefixes = block_list_prefixes(list)
    if prefixes.is_empty() {
      continue
    }
    let mut index = 0
    for line in list.start.line..<=block_end(list) {
      while index + 1 < prefixes.length() &&
            prefixes[index + 1].start.line <= line {
        index += 1
      }
      match items_by_line.get(line) {
        Some(items) => items.push(prefixes[index])
        None => items_by_line[line] = [prefixes[index]]
      }
    }
  }
  let additions : Map[Int32, Array[Token]] = Map([])
  let code = Array::make(doc.lines.length() + 1, false)
  for token in tokens_of(doc, ["codeFenced", "codeIndented"]) {
    block_mark(code, token.start.line, block_end(token))
  }
  // cmark deliberately demotes some malformed item indentation to paragraph
  // text. Select the closest already-recognized containing list, which mirrors
  // micromark's ownership while keeping recovery bounded by parser context.
  let occupied : Map[Int32, Bool] = Map([])
  for prefix in tokens_of(doc, ["listItemPrefix"]) {
    occupied[prefix.start.line] = true
  }
  for line in 1..<=doc.lines.length() {
    if occupied.contains(line) || code[line] {
      continue
    }
    match prefix_item_span(block_line(doc, line)) {
      Some((kind, start, marker_end, end)) => {
        // Ordered markers greater than 1 cannot interrupt paragraph content;
        // micromark intentionally leaves those out of listItemPrefix as well.
        // The recovery is needed for malformed unordered indentation only.
        if kind != "listUnordered" {
          continue
        }
        let mut chosen : Token? = None
        let mut distance = 2147483647
        for list in lists {
          if list.kind != kind ||
            line < list.start.line ||
            line > block_end(list) {
            continue
          }
          let expected = list.start.column - 1
          let current = if start >= expected {
            start - expected
          } else {
            expected - start
          }
          if current < distance {
            chosen = Some(list)
            distance = current
          }
        }
        match chosen {
          Some(list) =>
            prefix_add(
              additions,
              prefix_recovered_item(doc, list, line, start, marker_end, end),
            )
          None => ()
        }
      }
      None => ()
    }
  }
  let candidates = tokens_of(doc, ["linePrefix"])
  // Preserve indentation before quote markers (including nested quotes). The
  // AST's quote semantic span does not include these layout characters.
  for quote in quotes {
    let line = quote.start.line
    let raw = block_line(doc, line)
    let mut from = quote.start.column - 1
    while from > 0 && block_space(raw[from - 1]) {
      from -= 1
    }
    let owner = if quote.parent_id >= 0 {
      doc.flat_tokens[quote.parent_id].parent_id
    } else {
      -1
    }
    if from < quote.start.column - 1 {
      candidates.push(
        prefix_leaf(
          doc,
          "linePrefix",
          owner,
          line,
          from,
          quote.start.column - 1,
        ),
      )
    }
  }
  for candidate in candidates {
    let line = candidate.start.line
    if line < 1 || line > doc.lines.length() {
      continue
    }
    let mut from = candidate.start.column - 1
    let to = candidate.end.column - 1
    let (list_indent, _) = prefix_list_baseline(
      items_by_line.get(line).unwrap_or([]),
      line,
      from,
    )
    from = @cmp.maximum(from, list_indent)
    for quote in quotes_by_line.get(line).unwrap_or([]) {
      if quote.start.column - 1 < to && quote.end.column - 1 > from {
        from = quote.end.column - 1
      }
    }
    if from >= to || code[line] {
      continue
    }
    prefix_add(
      additions,
      prefix_leaf(doc, "linePrefix", candidate.parent_id, line, from, to),
    )
  }
  // Empty continuation lines need explicit listItemIndent tokens. This lets
  // trailing-space rules distinguish an interior empty item line from the
  // trailing indentation after its final paragraph.
  for list in lists {
    for line in list.start.line..<=block_end(list) {
      let text = block_line(doc, line)
      if text.is_empty() || !text.trim().is_empty() {
        continue
      }
      prefix_add(
        additions,
        prefix_leaf(doc, "listItemIndent", list.id, line, 0, text.length()),
      )
    }
  }
  // Heading and quote layout can describe the same whitespace. Coalesce only
  // overlapping source spans with the same semantic parent and token kind.
  for _, items in additions {
    items.sort_by((a, b) => a.start.offset.compare(b.start.offset))
    let unique : Array[Token] = []
    for item in items {
      if !unique.is_empty() {
        let previous = unique[unique.length() - 1]
        if previous.kind == item.kind &&
          previous.start.line == item.start.line &&
          previous.end.offset >= item.start.offset {
          let end = @cmp.maximum(previous.end.column, item.end.column) - 1
          unique[unique.length() - 1] = prefix_leaf(
            doc,
            item.kind,
            item.parent_id,
            item.start.line,
            previous.start.column - 1,
            end,
          )
          continue
        }
      }
      unique.push(item)
    }
    items.clear()
    items.append(unique)
  }
  let roots = doc.tokens
    .filter(t => t.kind != "linePrefix" && t.kind != "listItemIndent")
    .map(t => prefix_rebuild(t, additions))
  match additions.get(-1) {
    Some(extra) => roots.append(extra)
    None => ()
  }
  roots.sort_by((a, b) => a.start.offset.compare(b.start.offset))
  let flat_tokens : Array[Token] = []
  let tokens = roots.map(token => syn_reindex(token, -1, flat_tokens))
  { ..doc, tokens, flat_tokens, }
}
