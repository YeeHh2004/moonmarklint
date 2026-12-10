///|
fn SyntaxBuilder::inline_children(
  self : SyntaxBuilder,
  inline : @cmark.Inline,
  parent : Int32,
) -> Array[Token] {
  match inline {
    @cmark.Text(node) => {
      let (from, to) = syn_loc(node.meta.loc)
      self.text_tokens(from, to, parent)
    }
    @cmark.Inlines(node) => {
      let children = []
      for child in node.v.iter() {
        children.append(self.inline_children(child, parent))
      }
      children
    }
    _ => [self.inline_token(inline, parent)]
  }
}

///|
fn SyntaxBuilder::inline_token(
  self : SyntaxBuilder,
  inline : @cmark.Inline,
  parent : Int32,
) -> Token {
  let (from, to) = syn_loc(inline.meta().loc)
  match inline {
    @cmark.Inlines(_) => {
      let id = self.reserve("inline", from, to, parent)
      self.finish(id, self.inline_children(inline, id))
    }
    @cmark.Text(_) => {
      let id = self.reserve("data", from, to, parent)
      self.finish(id, self.unresolved_references(from, to, id))
    }
    @cmark.Break(node) =>
      self.leaf(
        match node.v.ty {
          @cmark.Hard => "hardBreakTrailing"
          _ => "lineEnding"
        },
        from,
        to,
        parent,
      )
    @cmark.CodeSpan(node) => {
      let id = self.reserve("codeText", from, to, parent)
      let n = node.v.backticks
      let children = [self.leaf("codeTextSequence", from, from + n, id)]
      let mut a = from + n
      let mut b = @cmp.maximum(a, to - n)
      if a < b &&
        self.source[a] == 32 &&
        self.source[b - 1] == 32 &&
        !syn_slice(self.source, a, b).trim().is_empty() {
        children.push(self.leaf("codeTextPadding", a, a + 1, id))
        a += 1
        b -= 1
      }
      children.append(self.line_values("codeTextData", a, b, id))
      if b < to - n {
        children.push(self.leaf("codeTextPadding", b, to - n, id))
      }
      children.push(self.leaf("codeTextSequence", to - n, to, id))
      self.finish(id, children)
    }
    @cmark.Emphasis(node) | @cmark.StrongEmphasis(node) => {
      let strong = match inline {
        @cmark.StrongEmphasis(_) => true
        _ => false
      }
      let kind = if strong { "strong" } else { "emphasis" }
      let n = if strong { 2 } else { 1 }
      let id = self.reserve(kind, from, to, parent)
      let children = [self.leaf(kind + "Sequence", from, from + n, id)]
      let (a, b) = syn_loc(node.v.inline.meta().loc)
      let text_id = self.reserve(kind + "Text", a, b, id)
      children.push(
        self.finish(text_id, self.inline_children(node.v.inline, text_id)),
      )
      children.push(self.leaf(kind + "Sequence", to - n, to, id))
      self.finish(id, children)
    }
    @cmark.ExtStrikethrough(node) => {
      let id = self.reserve("strikethrough", from, to, parent)
      let children = [
        self.leaf("strikethroughSequence", from, @cmp.minimum(to, from + 2), id),
      ]
      children.append(self.inline_children(node.v.0, id))
      children.push(
        self.leaf("strikethroughSequence", @cmp.maximum(from, to - 2), to, id),
      )
      self.finish(id, children)
    }
    @cmark.Link(node) | @cmark.Image(node) =>
      self.link(
        node,
        match inline {
          @cmark.Image(_) => true
          _ => false
        },
        parent,
      )
    @cmark.Autolink(node) => {
      let id = self.reserve("autolink", from, to, parent)
      self.finish(id, [
        self.leaf(
          if node.v.is_email {
            "autolinkEmail"
          } else {
            "autolinkProtocol"
          },
          from + 1,
          @cmp.maximum(from + 1, to - 1),
          id,
        ),
      ])
    }
    @cmark.RawHtml(_) => {
      let id = self.reserve("htmlText", from, to, parent)
      self.finish(id, [self.leaf("htmlTextData", from, to, id)])
    }
    @cmark.ExtMathSpan(node) => {
      let n = if node.v.display { 2 } else { 1 }
      self.math_text(from, to, n, parent)
    }
  }
}

///|
fn SyntaxBuilder::math_text(
  self : SyntaxBuilder,
  from : Int32,
  to : Int32,
  n : Int32,
  parent : Int32,
) -> Token {
  let id = self.reserve("mathText", from, to, parent)
  let children = [
    self.leaf("mathTextSequence", from, @cmp.minimum(to, from + n), id),
  ]
  let mut a = @cmp.minimum(to, from + n)
  let mut b = @cmp.maximum(a, to - n)
  let padded = a < b &&
    (
      (self.source[a] == 32 || self.source[a] == 10 || self.source[a] == 13) &&
      (
        self.source[b - 1] == 32 ||
        self.source[b - 1] == 10 ||
        self.source[b - 1] == 13
      )
    ) &&
    !syn_slice(self.source, a, b).trim().is_empty()
  if padded {
    let first_end = if self.source[a] == 13 &&
      a + 1 < b &&
      self.source[a + 1] == 10 {
      a + 2
    } else {
      a + 1
    }
    children.push(self.leaf("mathTextPadding", a, first_end, id))
    a = first_end
    let last_start = if b >= 2 &&
      self.source[b - 2] == 13 &&
      self.source[b - 1] == 10 {
      b - 2
    } else {
      b - 1
    }
    b = last_start
  }
  children.append(self.line_values("mathTextData", a, b, id))
  if padded {
    children.push(self.leaf("mathTextPadding", b, @cmp.maximum(b, to - n), id))
  }
  children.push(
    self.leaf("mathTextSequence", @cmp.maximum(from + n, to - n), to, id),
  )
  self.finish(id, children)
}

///|
fn SyntaxBuilder::link(
  self : SyntaxBuilder,
  node : @cmark.Node[@cmark.InlineLink],
  image : Bool,
  parent : Int32,
) -> Token {
  let (from, to) = syn_loc(node.meta.loc)
  let footnote = match node.v.reference {
    @cmark.Ref(_, label, _) => label.key.has_prefix("^")
    _ => false
  }
  let id = self.reserve(
    if footnote {
      "gfmFootnoteCall"
    } else if image {
      "image"
    } else {
      "link"
    },
    from,
    to,
    parent,
  )
  let label_from = from + (if image { 2 } else { 1 })
  let label_to = syn_label_end(self.source, label_from, to)
  let children = []
  children.push(
    self.leaf(
      if image {
        "labelImageMarker"
      } else {
        "labelLink"
      },
      from,
      @cmp.minimum(to, from + (if image { 2 } else { 1 })),
      id,
    ),
  )
  let label_id = self.reserve("labelText", label_from, label_to, id)
  children.push(
    self.finish(label_id, self.inline_children(node.v.text, label_id)),
  )
  match node.v.reference {
    @cmark.Inline(def) => {
      let a = @cmp.minimum(to, label_to + 1)
      let b = to
      let resource_id = self.reserve("resource", a, b, id)
      let resource_children = []
      match def.v.dest {
        Some(dest) => {
          let (x, y) = syn_loc(dest.meta.loc)
          let dest_id = self.reserve("resourceDestination", x, y, resource_id)
          let string_id = self.reserve(
            "resourceDestinationString", x, y, dest_id,
          )
          resource_children.push(
            self.finish(dest_id, [
              self.finish(string_id, self.text_tokens(x, y, string_id)),
            ]),
          )
        }
        None => {
          let empty = @cmp.minimum(to, a + 1)
          resource_children.push(
            self.leaf("resourceDestinationString", empty, empty, resource_id),
          )
        }
      }
      match def.v.title {
        Some(title) =>
          for part in title.iter() {
            let (x, y) = syn_loc(part.node.meta.loc)
            resource_children.push(
              self.leaf("resourceTitleString", x, y, resource_id),
            )
          }
        None => ()
      }
      children.push(self.finish(resource_id, resource_children, expand=true))
    }
    @cmark.Ref(style, reference, _) => {
      let (a, b) = syn_loc(reference.meta.loc)
      let ref_kind = if footnote {
        "gfmFootnoteCallString"
      } else {
        match style {
          @cmark.Full => "reference"
          @cmark.Collapsed => "referenceCollapsed"
          _ => "referenceShortcut"
        }
      }
      let start = if footnote && a < b && self.source[a] == 94 {
        a + 1
      } else {
        a
      }
      let ref_id = self.reserve(ref_kind, start, b, id)
      children.push(
        self.finish(ref_id, [self.leaf("referenceString", start, b, ref_id)]),
      )
    }
  }
  self.finish(id, children, expand=true)
}

///|
fn syn_punctuation(code : UInt16) -> Bool {
  (code >= 33 && code <= 47) ||
  (code >= 58 && code <= 64) ||
  (code >= 91 && code <= 96) ||
  (code >= 123 && code <= 126)
}

///|
fn SyntaxBuilder::data(
  self : SyntaxBuilder,
  from : Int32,
  to : Int32,
  parent : Int32,
) -> Token {
  let id = self.reserve("data", from, to, parent)
  self.finish(id, self.unresolved_references(from, to, id))
}

///|
/// Split only an AST text/destination span. CommonMark's own entity decoder
/// verifies references, so unknown entity-shaped text remains ordinary data.
fn SyntaxBuilder::text_tokens(
  self : SyntaxBuilder,
  from : Int32,
  to : Int32,
  parent : Int32,
) -> Array[Token] {
  let result = []
  let split_bare_emphasis = parent < 0 ||
    !["emphasisText", "strongText"].contains(self.flat[parent].kind)
  let mut copied = from
  let mut i = from
  while i < to {
    if self.source[i] == 36 {
      let mut opening_end = i + 1
      while opening_end < to && self.source[opening_end] == 36 {
        opening_end += 1
      }
      let count = opening_end - i
      let mut search = opening_end
      let mut close = -1
      while search < to {
        if self.source[search] != 36 {
          search += 1
          continue
        }
        let mut end = search + 1
        while end < to && self.source[end] == 36 {
          end += 1
        }
        if end - search == count {
          close = search
          break
        }
        search = end
      }
      if close >= 0 {
        if copied < i {
          result.push(self.data(copied, i, parent))
        }
        result.push(self.math_text(i, close + count, count, parent))
        i = close + count
        copied = i
        continue
      }
    }
    if split_bare_emphasis && (self.source[i] == 42 || self.source[i] == 95) {
      if copied < i {
        result.push(self.data(copied, i, parent))
      }
      let mut end = i + 1
      while end < to && self.source[end] == self.source[i] {
        end += 1
      }
      result.push(self.data(i, end, parent))
      i = end
      copied = i
      continue
    }
    if self.source[i] == 92 && i + 1 < to && syn_punctuation(self.source[i + 1]) {
      if copied < i {
        result.push(self.data(copied, i, parent))
      }
      let id = self.reserve("characterEscape", i, i + 2, parent)
      result.push(
        self.finish(id, [
          self.leaf("escapeMarker", i, i + 1, id),
          self.leaf("characterEscapeValue", i + 1, i + 2, id),
        ]),
      )
      i += 2
      copied = i
      continue
    }
    if self.source[i] == 38 {
      let mut end = i + 1
      while end < to &&
            end <= i + 33 &&
            (
              (self.source[end] >= 48 && self.source[end] <= 57) ||
              (self.source[end] >= 65 && self.source[end] <= 90) ||
              (self.source[end] >= 97 && self.source[end] <= 122) ||
              self.source[end] == 35
            ) {
        end += 1
      }
      if end < to && self.source[end] == 59 && end > i + 1 {
        let raw = syn_slice(self.source, i, end + 1)
        let decoded = @cmark_char.utf_16_clean_unref(
          StringBuilder(),
          self.source,
          first=i,
          last=end,
        )
        if decoded != raw {
          if copied < i {
            result.push(self.data(copied, i, parent))
          }
          let id = self.reserve("characterReference", i, end + 1, parent)
          let children = [self.leaf("characterReferenceMarker", i, i + 1, id)]
          let mut value_start = i + 1
          if self.source[value_start] == 35 {
            children.push(
              self.leaf(
                "characterReferenceMarkerNumeric",
                value_start,
                value_start + 1,
                id,
              ),
            )
            value_start += 1
            if value_start < end &&
              (
                self.source[value_start] == 120 ||
                self.source[value_start] == 88
              ) {
              children.push(
                self.leaf(
                  "characterReferenceMarkerHexadecimal",
                  value_start,
                  value_start + 1,
                  id,
                ),
              )
              value_start += 1
            }
          }
          children.push(
            self.leaf("characterReferenceValue", value_start, end, id),
          )
          children.push(self.leaf("characterReferenceMarker", end, end + 1, id))
          result.push(self.finish(id, children))
          i = end + 1
          copied = i
          continue
        }
      }
    }
    i += 1
  }
  if copied < to {
    result.push(self.data(copied, to, parent))
  }
  result
}

///|
fn syn_label_end(source : String, from : Int32, to : Int32) -> Int32 {
  let mut i = from
  let mut depth = 0
  let mut backticks = 0
  while i < to {
    let c = source[i]
    if c == 92 && backticks == 0 {
      i += 2
      continue
    }
    if c == 96 {
      let mut end = i + 1
      while end < to && source[end] == 96 {
        end += 1
      }
      let count = end - i
      if backticks == 0 {
        backticks = count
      } else if count == backticks {
        backticks = 0
      }
      i = end
      continue
    }
    if backticks == 0 {
      if c == 91 {
        depth += 1
      }
      if c == 93 {
        if depth == 0 {
          return i
        }
        depth -= 1
      }
    }
    i += 1
  }
  to
}

///|
/// The CommonMark resolver reports candidates even when undefined references
/// become text. This preserves their syntactic provenance without treating
/// bracket-shaped text in code or HTML as links.
fn SyntaxBuilder::unresolved_references(
  self : SyntaxBuilder,
  from : Int32,
  to : Int32,
  parent : Int32,
) -> Array[Token] {
  let result = []
  for (a, b) in self.missing {
    if a < from || b > to || a < 1 || b >= self.source.length() {
      continue
    }
    let mut start = a - 1
    let mut end = b + 1
    let mut kind = "undefinedReferenceShortcut"
    if a >= 2 && self.source[a - 2] == 93 {
      kind = "undefinedReferenceFull"
      let mut depth = 0
      let mut cursor = a - 2
      while cursor >= 0 {
        if self.source[cursor] == 93 {
          depth += 1
        }
        if self.source[cursor] == 91 {
          depth -= 1
          if depth == 0 {
            start = cursor
            break
          }
        }
        cursor -= 1
      }
    } else if b + 2 < self.source.length() &&
      self.source[b + 1] == 91 &&
      self.source[b + 2] == 93 {
      kind = "undefinedReferenceCollapsed"
      end = b + 3
    }
    if start > 0 && self.source[start - 1] == 33 {
      start -= 1
    }
    let id = self.reserve(kind, start, end, parent)
    result.push(self.finish(id, [self.leaf("referenceString", a, b, id)]))
  }
  result
}
