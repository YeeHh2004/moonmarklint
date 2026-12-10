///|
/// Source-preserving adapter over the ecosystem CommonMark parser. The tree
/// decides context; scanners below only split syntax already recognized by it.
priv struct SyntaxBuilder {
  source : String
  lines : Array[String]
  offsets : Array[Int32]
  flat : Array[Token]
  missing : Array[(Int32, Int32)]
}

///|
fn syn_slice(s : String, from : Int32, to : Int32) -> String {
  let a = @cmp.maximum(0, @cmp.minimum(s.length(), from))
  let b = @cmp.maximum(a, @cmp.minimum(s.length(), to))
  s.clamped_view(start=a, end=b).to_owned()
}

///|
fn SyntaxBuilder::position(self : SyntaxBuilder, offset : Int32) -> Position {
  let offset = @cmp.maximum(0, @cmp.minimum(self.source.length(), offset))
  let mut lo = 0
  let mut hi = self.offsets.length()
  while lo + 1 < hi {
    let mid = (lo + hi) / 2
    if self.offsets[mid] <= offset {
      lo = mid
    } else {
      hi = mid
    }
  }
  { line: lo + 1, column: offset - self.offsets[lo] + 1, offset, }
}

///|
fn SyntaxBuilder::reserve(
  self : SyntaxBuilder,
  kind : String,
  from : Int32,
  to : Int32,
  parent : Int32,
) -> Int32 {
  let id = self.flat.length()
  let start = self.position(from)
  let end = self.position(@cmp.maximum(from, to))
  self.flat.push({
    id,
    parent_id: parent,
    kind,
    text: syn_slice(self.source, start.offset, end.offset),
    start,
    end,
    children: [],
  })
  id
}

///|
fn SyntaxBuilder::leaf(
  self : SyntaxBuilder,
  kind : String,
  from : Int32,
  to : Int32,
  parent : Int32,
) -> Token {
  self.flat[self.reserve(kind, from, to, parent)]
}

///|
fn SyntaxBuilder::finish(
  self : SyntaxBuilder,
  id : Int32,
  children : Array[Token],
  expand~ : Bool = false,
) -> Token {
  let old = self.flat[id]
  let mut from = old.start.offset
  let mut to = old.end.offset
  if expand {
    for child in children {
      from = @cmp.minimum(from, child.start.offset)
      to = @cmp.maximum(to, child.end.offset)
    }
  }
  children.sort_by((a, b) => a.start.offset.compare(b.start.offset))
  let token = {
    ..old,
    start: self.position(from),
    end: self.position(to),
    text: syn_slice(self.source, from, to),
    children,
  }
  self.flat[id] = token
  token
}

///|
fn syn_loc(loc : @cmark_base.TextLoc) -> (Int32, Int32) {
  let from = @cmp.maximum(0, loc.first_ccode)
  (from, @cmp.maximum(from, loc.last_ccode + 1))
}

///|
fn syn_space(c : UInt16) -> Bool {
  c == 32 || c == 9
}

///|
fn SyntaxBuilder::indent_end(
  self : SyntaxBuilder,
  from : Int32,
  width : Int32,
) -> Int32 {
  let end = self.line_end(self.position(from).line)
  let mut i = from
  let mut used = 0
  while i < end && used < width && syn_space(self.source[i]) {
    used += if self.source[i] == 9 {
      4 - (self.position(i).column - 1) % 4
    } else {
      1
    }
    i += 1
  }
  i
}

///|
fn SyntaxBuilder::line_end(self : SyntaxBuilder, line : Int32) -> Int32 {
  self.offsets[line - 1] + self.lines[line - 1].length()
}

///|
fn SyntaxBuilder::line_values(
  self : SyntaxBuilder,
  kind : String,
  from : Int32,
  to : Int32,
  parent : Int32,
) -> Array[Token] {
  let result = []
  let mut start = from
  let mut i = from
  while i < to {
    if self.source[i] == 10 || self.source[i] == 13 {
      if start < i {
        result.push(self.leaf(kind, start, i, parent))
      }
      let end = if self.source[i] == 13 &&
        i + 1 < to &&
        self.source[i + 1] == 10 {
        i + 2
      } else {
        i + 1
      }
      result.push(self.leaf("lineEnding", i, end, parent))
      i = end
      start = i
    } else {
      i += 1
    }
  }
  if start < to {
    result.push(self.leaf(kind, start, to, parent))
  }
  result
}

///|
fn SyntaxBuilder::heading(
  self : SyntaxBuilder,
  node : @cmark.Node[@cmark.BlockHeading],
  parent : Int32,
  quote_depth : Int32,
) -> Token {
  let (from, to) = syn_loc(node.meta.loc)
  let atx = match node.v.layout {
    @cmark.Atx(_) => true
    _ => false
  }
  let id = self.reserve(
    if atx {
      "atxHeading"
    } else {
      "setextHeading"
    },
    from,
    to,
    parent,
  )
  let children : Array[Token] = []
  if atx {
    let mut marker = from
    while marker < to && syn_space(self.source[marker]) {
      marker += 1
    }
    let mut end = marker
    while end < to && self.source[end] == 35 {
      end += 1
    }
    children.push(self.leaf("atxHeadingSequence", marker, end, id))
    let (a, b) = syn_loc(node.v.inline.meta().loc)
    let text_id = self.reserve("atxHeadingText", a, b, id)
    children.push(
      self.finish(text_id, self.inline_children(node.v.inline, text_id)),
    )
    // cmark's heading source location ends with the semantic text: layout
    // closing hashes live beyond it, so inspect the recognized heading line.
    let mut last = self.line_end(self.position(from).line)
    while last > end && syn_space(self.source[last - 1]) {
      last -= 1
    }
    let mut close = last
    while close > end && self.source[close - 1] == 35 {
      close -= 1
    }
    if close < last && close > end && syn_space(self.source[close - 1]) {
      children.push(self.leaf("atxHeadingSequence", close, last, id))
    }
  } else {
    let (a, b) = syn_loc(node.v.inline.meta().loc)
    let text_id = self.reserve("setextHeadingText", a, b, id)
    children.push(
      self.finish(text_id, self.inline_children(node.v.inline, text_id)),
    )
    match node.v.layout {
      @cmark.Setext(layout) => {
        let (a, b) = syn_loc(layout.underline_count.meta.loc)
        children.push(self.leaf("setextHeadingLineSequence", a, b, id))
      }
      _ => ()
    }
  }
  let _ = quote_depth
  self.finish(id, children, expand=true)
}

///|
fn SyntaxBuilder::code_block(
  self : SyntaxBuilder,
  node : @cmark.Node[@cmark.CodeBlock],
  parent : Int32,
) -> Token {
  let (from, to) = syn_loc(node.meta.loc)
  let fenced = match node.v.layout {
    @cmark.Fenced(_) => true
    _ => false
  }
  let id = self.reserve(
    if fenced {
      "codeFenced"
    } else {
      "codeIndented"
    },
    from,
    to,
    parent,
  )
  let children : Array[Token] = []
  match node.v.layout {
    @cmark.Fenced(layout) => {
      let (a, b) = syn_loc(layout.opening_fence.meta.loc)
      let fence_id = self.reserve(
        "codeFencedFence",
        a,
        self.line_end(self.position(a).line),
        id,
      )
      let fence_children = [
        self.leaf("codeFencedFenceSequence", a, b, fence_id),
      ]
      match node.v.info_string {
        Some(info) => {
          let (x, y) = syn_loc(info.meta.loc)
          let mut split = x
          while split < y && !syn_space(self.source[split]) {
            split += 1
          }
          if x < split {
            fence_children.push(
              self.leaf("codeFencedFenceInfo", x, split, fence_id),
            )
          }
          let mut meta = split
          while meta < y && syn_space(self.source[meta]) {
            meta += 1
          }
          if meta < y {
            fence_children.push(
              self.leaf("codeFencedFenceMeta", meta, y, fence_id),
            )
          }
        }
        None => ()
      }
      children.push(self.finish(fence_id, fence_children))
      for code in node.v.code.iter() {
        let (x, y) = syn_loc(code.meta.loc)
        children.push(self.leaf("codeFlowValue", x, y, id))
      }
      match layout.closing_fence {
        Some(close) => {
          let (x, y) = syn_loc(close.meta.loc)
          let close_id = self.reserve("codeFencedFence", x, y, id)
          children.push(
            self.finish(close_id, [
              self.leaf("codeFencedFenceSequence", x, y, close_id),
            ]),
          )
        }
        None => ()
      }
    }
    _ =>
      for code in node.v.code.iter() {
        let (a, b) = syn_loc(code.meta.loc)
        children.push(self.leaf("codeFlowValue", a, b, id))
      }
  }
  self.finish(id, children, expand=true)
}

///|
fn syn_html_name(source : String, offset : Int32, limit : Int32) -> String {
  let mut cursor = offset
  if cursor >= limit || source[cursor] != 60 {
    return ""
  }
  cursor += 1
  if cursor < limit && source[cursor] == 47 {
    cursor += 1
  }
  let start = cursor
  while cursor < limit {
    let c = source[cursor]
    if (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      (cursor > start && (c == 45 || (c >= 48 && c <= 57))) {
      cursor += 1
    } else {
      break
    }
  }
  if cursor == start {
    ""
  } else {
    lowercase(syn_slice(source, start, cursor))
  }
}

///|
fn syn_html_block_start(source : String, from : Int32, to : Int32) -> Bool {
  let mut start = from
  while start < to && syn_space(source[start]) {
    start += 1
  }
  if start >= to || source[start] != 60 {
    return false
  }
  let prefix = syn_slice(source, start, @cmp.minimum(to, start + 10)).to_upper()
  if prefix.has_prefix("<!--") ||
    prefix.has_prefix("<?") ||
    prefix.has_prefix("<![CDATA[") ||
    (
      prefix.has_prefix("<!") &&
      prefix.length() > 2 &&
      prefix[2] >= 65 &&
      prefix[2] <= 90
    ) {
    return true
  }
  let name = syn_html_name(source, start, to)
  if name == "" {
    return false
  }
  let block_names = [
    "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption",
    "center", "col", "colgroup", "dd", "details", "dialog", "dir", "div", "dl", "dt",
    "fieldset", "figcaption", "figure", "footer", "form", "frame", "frameset", "h1",
    "h2", "h3", "h4", "h5", "h6", "head", "header", "hr", "html", "iframe", "legend",
    "li", "link", "main", "menu", "menuitem", "nav", "noframes", "ol", "optgroup",
    "option", "p", "param", "search", "section", "summary", "table", "tbody", "td",
    "tfoot", "th", "thead", "title", "tr", "track", "ul", "pre", "script", "style",
    "textarea",
  ]
  if block_names.contains(name) {
    return true
  }
  // CommonMark type 7: a complete open/close tag by itself on the first line.
  let mut line_end = start
  while line_end < to && source[line_end] != 10 && source[line_end] != 13 {
    line_end += 1
  }
  let mut close = line_end
  while close > start && syn_space(source[close - 1]) {
    close -= 1
  }
  close > start &&
  source[close - 1] == 62 &&
  syn_html_tag_end(source, start, close) == close
}

///|
/// Return the exclusive end of a syntactically complete HTML construct.
fn syn_html_tag_end(source : String, from : Int32, to : Int32) -> Int32 {
  if from >= to || source[from] != 60 {
    return from
  }
  if from + 4 <= to && source[from:from + 4] == "<!--" {
    let close = syn_find(source, "-->", from + 4)
    return if close >= 0 && close + 3 <= to { close + 3 } else { from }
  }
  if from + 9 <= to && source[from:from + 9].to_upper() == "<![CDATA[" {
    let close = syn_find(source, "]]>", from + 9)
    return if close >= 0 && close + 3 <= to { close + 3 } else { from }
  }
  if from + 2 <= to && source[from:from + 2] == "<?" {
    let close = syn_find(source, "?>", from + 2)
    return if close >= 0 && close + 2 <= to { close + 2 } else { from }
  }
  let mut quote : UInt16 = 0
  let mut cursor = from + 1
  while cursor < to {
    let c = source[cursor]
    if quote != 0 {
      if c == quote {
        quote = 0
      }
    } else if c == 34 || c == 39 {
      quote = c
    } else if c == 62 {
      return cursor + 1
    }
    cursor += 1
  }
  from
}

///|
fn SyntaxBuilder::html_inline(
  self : SyntaxBuilder,
  from : Int32,
  to : Int32,
  parent : Int32,
) -> Array[Token] {
  let children = []
  let mut copied = from
  let mut cursor = from
  while cursor < to {
    if self.source[cursor] != 60 {
      cursor += 1
      continue
    }
    let prefix = syn_slice(self.source, cursor, @cmp.minimum(to, cursor + 10)).to_upper()
    let special = prefix.has_prefix("<!--") ||
      prefix.has_prefix("<?") ||
      prefix.has_prefix("<![CDATA[") ||
      (
        prefix.has_prefix("<!") &&
        prefix.length() > 2 &&
        prefix[2] >= 65 &&
        prefix[2] <= 90
      )
    let name = syn_html_name(self.source, cursor, to)
    let mut after_name = cursor + 1
    if after_name < to && self.source[after_name] == 47 {
      after_name += 1
    }
    after_name += name.length()
    let valid_name = name != "" &&
      after_name < to &&
      (
        syn_space(self.source[after_name]) ||
        self.source[after_name] == 47 ||
        self.source[after_name] == 62
      )
    if !special && !valid_name {
      cursor += 1
      continue
    }
    let end = syn_html_tag_end(self.source, cursor, to)
    if end <= cursor {
      cursor += 1
      continue
    }
    if copied < cursor {
      children.append(self.line_values("data", copied, cursor, parent))
    }
    let id = self.reserve("htmlText", cursor, end, parent)
    children.push(self.finish(id, [self.leaf("htmlTextData", cursor, end, id)]))
    cursor = end
    copied = cursor
  }
  if copied < to {
    children.append(self.line_values("data", copied, to, parent))
  }
  children
}

///|
fn SyntaxBuilder::html_flow(
  self : SyntaxBuilder,
  from : Int32,
  to : Int32,
  parent : Int32,
) -> Token {
  let id = self.reserve("htmlFlow", from, to, parent)
  let content_id = self.reserve("content", from, to, id)
  let paragraph_id = self.reserve("paragraph", from, to, content_id)
  let paragraph = self.finish(
    paragraph_id,
    self.html_inline(from, to, paragraph_id),
  )
  let content = self.finish(content_id, [paragraph])
  self.finish(id, [content])
}

///|
fn SyntaxBuilder::display_math_flow(
  self : SyntaxBuilder,
  from : Int32,
  to : Int32,
  parent : Int32,
) -> Token {
  let id = self.reserve("mathFlow", from, to, parent)
  let mut open_end = from
  while open_end < to && self.source[open_end] == 36 {
    open_end += 1
  }
  let open_id = self.reserve("mathFlowFence", from, open_end, id)
  let children = [
    self.finish(open_id, [
      self.leaf("mathFlowFenceSequence", from, open_end, open_id),
    ]),
  ]
  let mut closing_line = to
  while closing_line > from &&
        self.source[closing_line - 1] != 10 &&
        self.source[closing_line - 1] != 13 {
    closing_line -= 1
  }
  let mut close = closing_line
  while close < to && syn_space(self.source[close]) {
    close += 1
  }
  if open_end < close {
    children.append(self.line_values("mathFlowValue", open_end, close, id))
  }
  let mut close_end = close
  while close_end < to && self.source[close_end] == 36 {
    close_end += 1
  }
  let close_id = self.reserve("mathFlowFence", close, close_end, id)
  children.push(
    self.finish(close_id, [
      self.leaf("mathFlowFenceSequence", close, close_end, close_id),
    ]),
  )
  self.finish(id, children)
}

///|
fn SyntaxBuilder::is_display_math_flow(
  self : SyntaxBuilder,
  from : Int32,
  to : Int32,
) -> Bool {
  if from + 2 > to || self.source[from:from + 2] != "$$" {
    return false
  }
  let line = self.position(from).line
  let end = self.line_end(line)
  if !syn_slice(self.source, from + 2, end).trim().is_empty() || end >= to {
    return false
  }
  let mut last = to
  while last > from && syn_space(self.source[last - 1]) {
    last -= 1
  }
  last >= from + 2 &&
  self.source[last - 2:last] == "$$" &&
  self.position(last - 2).line > line
}

///|
fn SyntaxBuilder::block(
  self : SyntaxBuilder,
  block : @cmark.Block,
  parent : Int32,
  quote_depth : Int32,
) -> Array[Token] {
  let (from, to) = syn_loc(block.meta().loc)
  match block {
    @cmark.Blocks(node) => {
      let result = []
      for child in node.v.iter() {
        result.append(self.block(child, parent, quote_depth))
      }
      result
    }
    @cmark.BlankLine(_) => [self.leaf("lineEndingBlank", from, to, parent)]
    @cmark.Heading(node) => {
      let heading = self.heading(node, parent, quote_depth)
      let mut a = heading.start.offset
      let line_start = self.offsets[heading.start.line - 1]
      while a > line_start && syn_space(self.source[a - 1]) {
        a -= 1
      }
      if a < heading.start.offset {
        [self.leaf("linePrefix", a, heading.start.offset, parent), heading]
      } else {
        [heading]
      }
    }
    @cmark.CodeBlock(node) => [self.code_block(node, parent)]
    @cmark.ExtMathBlock(node) => {
      let id = self.reserve("mathFlow", from, to, parent)
      let children = []
      let mut cursor = from
      match node.v.layout {
        @cmark.Fenced(layout) => {
          let (a, b) = syn_loc(layout.opening_fence.meta.loc)
          let fence_id = self.reserve(
            "mathFlowFence",
            a,
            self.line_end(self.position(a).line),
            id,
          )
          children.push(
            self.finish(fence_id, [
              self.leaf("mathFlowFenceSequence", a, b, fence_id),
            ]),
          )
          cursor = self.line_end(self.position(a).line)
        }
        _ => ()
      }
      for code in node.v.code.iter() {
        let (a, b) = syn_loc(code.meta.loc)
        if cursor < a {
          children.append(self.line_values("mathFlowValue", cursor, a, id))
        }
        if a < b {
          children.push(self.leaf("mathFlowValue", a, b, id))
        }
        cursor = b
      }
      match node.v.layout {
        @cmark.Fenced(layout) =>
          match layout.closing_fence {
            Some(close) => {
              let (a, b) = syn_loc(close.meta.loc)
              if cursor < a {
                children.append(
                  self.line_values("mathFlowValue", cursor, a, id),
                )
              }
              let fence_id = self.reserve("mathFlowFence", a, b, id)
              children.push(
                self.finish(fence_id, [
                  self.leaf("mathFlowFenceSequence", a, b, fence_id),
                ]),
              )
            }
            None =>
              if cursor < to {
                children.append(
                  self.line_values("mathFlowValue", cursor, to, id),
                )
              }
          }
        _ => ()
      }
      [self.finish(id, children, expand=true)]
    }
    @cmark.Paragraph(node) =>
      if self.is_display_math_flow(from, to) {
        [self.display_math_flow(from, to, parent)]
      } else if syn_html_block_start(self.source, from, to) {
        [self.html_flow(from, to, parent)]
      } else {
        let id = self.reserve("paragraph", from, to, parent)
        [self.finish(id, self.inline_children(node.v.inline, id), expand=true)]
      }
    @cmark.BlockQuote(node) => {
      let id = self.reserve("blockQuote", from, to, parent)
      let children = self.block(node.v.block, id, quote_depth + 1)
      let mut last = self.position(to).line
      for child in children {
        last = @cmp.maximum(last, child.end.line)
      }
      for line in self.position(from).line..<=last {
        let mut i = self.offsets[line - 1]
        let end = self.line_end(line)
        let mut seen = 0
        while i < end {
          let c = self.source[i]
          if c == 62 {
            if seen == quote_depth {
              let mut j = i + 1
              if j < end && syn_space(self.source[j]) {
                j += 1
              }
              let prefix_id = self.reserve("blockQuotePrefix", i, j, id)
              children.push(
                self.finish(prefix_id, [
                  self.leaf("blockQuoteMarker", i, i + 1, prefix_id),
                ]),
              )
              let mut whitespace = j
              while whitespace < end && syn_space(self.source[whitespace]) {
                whitespace += 1
              }
              if j < whitespace {
                children.push(self.leaf("linePrefix", j, whitespace, id))
              }
              break
            }
            seen += 1
          } else if !(syn_space(c) ||
            c == 45 ||
            c == 43 ||
            c == 42 ||
            c == 46 ||
            c == 41 ||
            (c >= 48 && c <= 57)) {
            break
          }
          i += 1
        }
      }
      children.sort_by((a, b) => a.start.offset.compare(b.start.offset))
      [self.finish(id, children, expand=true)]
    }
    @cmark.List(node) => {
      let ordered = match node.v.ty {
        @cmark_base.Ordered(_, _) => true
        _ => false
      }
      let id = self.reserve(
        if ordered {
          "listOrdered"
        } else {
          "listUnordered"
        },
        from,
        to,
        parent,
      )
      let children = []
      for item in node.v.items.iter() {
        let (a, b) = syn_loc(item.v.marker.meta.loc)
        let after = self.indent_end(b, item.v.after_marker)
        let prefix_id = self.reserve("listItemPrefix", a, after, id)
        let prefix_children = []
        if ordered && b > a {
          prefix_children.push(self.leaf("listItemValue", a, b - 1, prefix_id))
          prefix_children.push(self.leaf("listItemMarker", b - 1, b, prefix_id))
        } else {
          prefix_children.push(self.leaf("listItemMarker", a, b, prefix_id))
        }
        if after > b {
          prefix_children.push(
            self.leaf("listItemPrefixWhitespace", b, after, prefix_id),
          )
        }
        children.push(self.finish(prefix_id, prefix_children))
        match item.v.ext_task_marker {
          Some(task) => {
            let (x, y) = syn_loc(task.meta.loc)
            children.push(self.leaf("taskListCheck", x, y, id))
          }
          None => ()
        }
        children.append(self.block(item.v.block, id, quote_depth))
      }
      [self.finish(id, children, expand=true)]
    }
    @cmark.HtmlBlock(_) => [self.html_flow(from, to, parent)]
    @cmark.ThematicBreak(_) => [self.leaf("thematicBreak", from, to, parent)]
    @cmark.LinkRefDefinition(node) => [self.definition(node, parent)]
    @cmark.ExtTable(node) => [self.table(node, parent)]
    @cmark.ExtFootnoteDefinition(node) => {
      let id = self.reserve("gfmFootnoteDefinition", from, to, parent)
      let children = self.block(node.v.block, id, quote_depth)
      let (a, b) = syn_loc(node.v.label.meta.loc)
      children.push(
        self.leaf(
          "gfmFootnoteDefinitionLabelString",
          if a < b && self.source[a] == 94 {
            a + 1
          } else {
            a
          },
          b,
          id,
        ),
      )
      [self.finish(id, children, expand=true)]
    }
  }
}

///|
fn SyntaxBuilder::definition(
  self : SyntaxBuilder,
  node : @cmark.Node[@cmark.LinkDefinition],
  parent : Int32,
) -> Token {
  let (from, to) = syn_loc(node.meta.loc)
  let id = self.reserve("definition", from, to, parent)
  let children = []
  match node.v.label {
    Some(label) => {
      let (a, b) = syn_loc(label.meta.loc)
      children.push(self.leaf("definitionLabelString", a, b, id))
    }
    None => ()
  }
  match node.v.dest {
    Some(dest) => {
      let (a, b) = syn_loc(dest.meta.loc)
      children.push(self.leaf("definitionDestinationString", a, b, id))
    }
    None => ()
  }
  self.finish(id, children, expand=true)
}

///|
fn SyntaxBuilder::table(
  self : SyntaxBuilder,
  node : @cmark.Node[@cmark.Table],
  parent : Int32,
) -> Token {
  let (from, to) = syn_loc(node.meta.loc)
  let id = self.reserve("table", from, to, parent)
  let children = []
  for row in node.v.rows.iter() {
    let (a, b) = syn_loc(row.0.meta.loc)
    let kind = match row.0.v {
      @cmark.Header(_) => "tableHeader"
      @cmark.Sep(_) => "tableDelimiter"
      _ => "tableData"
    }
    let row_id = self.reserve(
      if kind == "tableDelimiter" {
        "tableDelimiterRow"
      } else {
        "tableRow"
      },
      a,
      b,
      id,
    )
    let cells = []
    let inline_cells : Array[@cmark.Inline] = match row.0.v {
      @cmark.Header(entries) | @cmark.Data(entries) =>
        entries.to_array().map(entry => entry.0)
      _ => []
    }
    // Pipes are interpreted only inside an AST-recognized GFM table. Escapes
    // suppress a pipe; backticks intentionally do not (the GFM table rule).
    let pipes : Array[Int32] = []
    let mut i = a
    while i < b {
      if self.source[i] == 92 {
        i += 2
        continue
      }
      if self.source[i] == 124 {
        pipes.push(i)
      }
      i += 1
    }
    let starts = [a]
    starts.append(pipes.map(p => p + 1))
    let ends = pipes.copy()
    ends.push(b)
    let mut cell_index = 0
    for index in 0..<starts.length() {
      let x = starts[index]
      let y = ends[index]
      let trimmed = syn_slice(self.source, x, y).trim()
      if (index == 0 || index == starts.length() - 1) &&
        trimmed.is_empty() &&
        pipes.length() > 0 {
        continue
      }
      let leading = index > 0
      let trailing = index + 2 == starts.length() &&
        syn_slice(self.source, starts[starts.length() - 1], b).trim().is_empty()
      let cell_id = self.reserve(
        kind,
        if leading {
          x - 1
        } else {
          x
        },
        if trailing {
          y + 1
        } else {
          y
        },
        row_id,
      )
      let cell_children = []
      if leading {
        cell_children.push(self.leaf("tableCellDivider", x - 1, x, cell_id))
      }
      let mut left = x
      let mut right = y
      while left < right && syn_space(self.source[left]) {
        left += 1
      }
      while right > left && syn_space(self.source[right - 1]) {
        right -= 1
      }
      if x < left {
        cell_children.push(self.leaf("whitespace", x, left, cell_id))
      }
      let content_id = self.reserve("tableContent", left, right, cell_id)
      let content_children = if kind == "tableDelimiter" {
        [self.leaf("tableDelimiterMarker", left, right, content_id)]
      } else if cell_index < inline_cells.length() {
        self.inline_children(inline_cells[cell_index], content_id)
      } else {
        [self.leaf("data", left, right, content_id)]
      }
      cell_children.push(self.finish(content_id, content_children))
      if right < y {
        cell_children.push(self.leaf("whitespace", right, y, cell_id))
      }
      if trailing {
        cell_children.push(self.leaf("tableCellDivider", y, y + 1, cell_id))
      }
      cells.push(self.finish(cell_id, cell_children))
      cell_index += 1
    }
    children.push(self.finish(row_id, cells))
  }
  self.finish(id, children)
}

///|
/// Parse CommonMark and GFM once; all token ranges address the original text.
pub fn parse(source : String) -> Document {
  let lines = []
  let offsets = [0]
  let mut start = 0
  let mut i = 0
  while i < source.length() {
    if source[i] == 10 || source[i] == 13 {
      lines.push(syn_slice(source, start, i))
      if source[i] == 13 && i + 1 < source.length() && source[i + 1] == 10 {
        i += 1
      }
      start = i + 1
      offsets.push(start)
    }
    i += 1
  }
  lines.push(syn_slice(source, start, source.length()))
  let front_matter_lines = []
  let first_line = lines[0].trim_end().to_owned()
  if lines.length() > 1 &&
    (first_line == "---" || first_line == "+++" || first_line == "{") {
    let marker = first_line
    for index in 1..<lines.length() {
      let close = lines[index].trim_end().to_owned()
      if (marker == "{" && close == "}") ||
        (marker != "{" && close == marker) ||
        (marker == "+++" && close == "...") {
        for j in 0..<=index {
          front_matter_lines.push(lines[j])
          lines[j] = ""
        }
        break
      }
    }
  }
  let masked = if front_matter_lines.is_empty() {
    source
  } else {
    let buf = StringBuilder()
    let boundary = if front_matter_lines.length() < offsets.length() {
      offsets[front_matter_lines.length()]
    } else {
      source.length()
    }
    for j in 0..<boundary {
      if source[j] == 10 {
        buf.write_char('\n')
      } else if source[j] == 13 {
        buf.write_char('\r')
      } else {
        buf.write_char(' ')
      }
    }
    buf.write_string(syn_slice(source, boundary, source.length()))
    buf.to_string()
  }
  let missing = []
  let doc = @cmark.Doc::from_string(
    layout=true,
    locs=true,
    strict=false,
    resolver=@cmark.LabelResolverFn(fn(context) {
      match context {
        @cmark.Ref(_, label, None) => {
          let span = syn_loc(label.meta.loc)
          if !missing.contains(span) {
            missing.push(span)
          }
        }
        _ => ()
      }
      @cmark.LabelContext::default_resolver(context)
    }),
    masked,
  )
  let builder = SyntaxBuilder::{ source, lines, offsets, flat: [], missing, }
  let roots = builder.block(doc.block, -1, 0)
  let cleared = syn_clear_comments(source)
  for index in front_matter_lines.length()..<lines.length() {
    lines[index] = syn_slice(
      cleared,
      offsets[index],
      offsets[index] + lines[index].length(),
    )
  }
  let flat_tokens = []
  let tokens = roots.map(token => syn_reindex(token, -1, flat_tokens))
  let prefixed = normalize_prefixes({
    source,
    lines,
    line_offsets: offsets,
    tokens,
    flat_tokens,
    front_matter_lines,
  })
  let tables = syntax_postprocess_tables(prefixed)
  syntax_postprocess_autolinks(tables)
}

///|
/// Source-ordered preorder guarantees parent ids precede children even where a
/// container's marker was adapted after visiting its semantic AST contents.
fn syn_reindex(token : Token, parent : Int32, flat : Array[Token]) -> Token {
  let id = flat.length()
  flat.push({ ..token, id, parent_id: parent, children: [], })
  let children = token.children.map(child => syn_reindex(child, id, flat))
  let result = { ..token, id, parent_id: parent, children, }
  flat[id] = result
  result
}

///|
fn syn_find(source : String, needle : String, from : Int32) -> Int32 {
  let mut i = @cmp.maximum(0, from)
  while i + needle.length() <= source.length() {
    let mut same = true
    for j in 0..<needle.length() {
      if source[i + j] != needle[j] {
        same = false
        break
      }
    }
    if same {
      return i
    }
    i += 1
  }
  -1
}

///|
/// Matches markdownlint's documented comment masking policy for line rules.
/// Markers remain visible, payload code units become dots, and newlines and
/// interior spaces retain their exact UTF-16 positions. No source is edited.
fn syn_clear_comments(source : String) -> String {
  let out = StringBuilder()
  let mut copied = 0
  let mut cursor = 0
  while cursor < source.length() {
    let open = syn_find(source, "<!--", cursor)
    if open < 0 {
      break
    }
    let close = syn_find(source, "-->", open + 2)
    if close < 0 {
      break
    }
    cursor = close + 3
    if close <= open + 4 {
      continue
    }
    let content = syn_slice(source, open + 4, close)
    let mut line_start = open
    while line_start > 0 && source[line_start - 1] != 10 {
      line_start -= 1
    }
    let prefix = syn_slice(source, line_start, open)
    let block = prefix.trim().is_empty()
    let mut pipe = 0
    while pipe < prefix.length() && prefix[pipe] == 32 {
      pipe += 1
    }
    let table = pipe < prefix.length() && prefix[pipe] == 124
    let invalid = (table && content.contains("\n")) ||
      content.has_prefix(">") ||
      content.has_prefix("->") ||
      content.has_suffix("-") ||
      content.contains("--")
    if !block && invalid {
      continue
    }
    out.write_string(syn_slice(source, copied, open + 4))
    let mut j = open + 4
    while j < close {
      let c = source[j]
      if c == 10 {
        out.write_char('\n')
        j += 1
      } else if c == 13 {
        out.write_char('\r')
        j += 1
      } else if c == 32 {
        let mut end = j
        while end < close && source[end] == 32 {
          end += 1
        }
        let trailing = end < close && (source[end] == 10 || source[end] == 13)
        for _ in j..<end {
          out.write_char(if trailing { '.' } else { ' ' })
        }
        j = end
      } else {
        out.write_char('.')
        j += 1
      }
    }
    copied = close
  }
  out.write_string(syn_slice(source, copied, source.length()))
  out.to_string()
}
