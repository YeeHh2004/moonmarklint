///|
/// GFM autolink literals are syntax tokens, not a rule-specific regex. This
/// post-pass operates only on parser-recognized text nodes and therefore never
/// turns code, HTML, link labels, destinations, or definitions into links.
priv struct AutoSpan {
  from : Int32
  to : Int32
  kind : String
}

///|
fn auto_ascii_alpha(c : UInt16) -> Bool {
  (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
}

///|
fn auto_ascii_alnum(c : UInt16) -> Bool {
  auto_ascii_alpha(c) || (c >= 48 && c <= 57)
}

///|
fn auto_atext(c : UInt16) -> Bool {
  auto_ascii_alnum(c) || c == 43 || c == 45 || c == 46 || c == 95
}

///|
fn auto_unicode_space(c : UInt16) -> Bool {
  if c <= 0xd7ff || c >= 0xe000 {
    @ucd.is_white_space(c.to_int().unsafe_to_char())
  } else {
    false
  }
}

///|
fn auto_unicode_punctuation(c : UInt16) -> Bool {
  if c <= 0xd7ff || c >= 0xe000 {
    @ucd.general_category(c.to_int().unsafe_to_char()).group() == P
  } else {
    false
  }
}

///|
fn auto_end(c : UInt16) -> Bool {
  c == 10 || c == 13 || c == 32 || c == 9 || auto_unicode_space(c)
}

///|
fn auto_www_previous(c : UInt16?) -> Bool {
  match c {
    None => true
    Some(c) =>
      auto_end(c) ||
      c == 40 ||
      c == 42 ||
      c == 95 ||
      c == 91 ||
      c == 93 ||
      c == 126
  }
}

///|
fn auto_unbalanced_label(
  source : String,
  from : Int32,
  line_start : Int32,
) -> Bool {
  let mut depth = 0
  let mut i = line_start
  while i < from {
    if source[i] == 92 {
      i += 2
      continue
    }
    if source[i] == 91 {
      depth += 1
    } else if source[i] == 93 && depth > 0 {
      depth -= 1
    }
    i += 1
  }
  depth > 0
}

///|
fn auto_domain_end(source : String, start : Int32, limit : Int32) -> Int32 {
  let mut i = start
  let mut seen = false
  let mut underscore_last = false
  let mut underscore_previous = false
  while i < limit {
    let c = source[i]
    if c == 47 || c == 63 || c == 35 {
      break
    }
    if auto_end(c) ||
      (c != 45 && c != 46 && c != 95 && auto_unicode_punctuation(c)) {
      break
    }
    if c == 46 {
      underscore_previous = underscore_last
      underscore_last = false
    } else if c == 95 {
      underscore_last = true
    } else {
      seen = true
    }
    i += 1
  }
  // Dots/underscores at the end are punctuation trails, not domain content.
  while i > start && (source[i - 1] == 46 || source[i - 1] == 95) {
    i -= 1
  }
  if !seen || underscore_last || underscore_previous {
    -1
  } else {
    i
  }
}

///|
fn auto_entity_trail(source : String, amp : Int32, end : Int32) -> Bool {
  if amp + 2 >= end || source[amp] != 38 {
    return false
  }
  let mut i = amp + 1
  while i < end && auto_ascii_alpha(source[i]) {
    i += 1
  }
  i > amp + 1 && i < end && source[i] == 59
}

///|
fn auto_path_end(source : String, start : Int32, limit : Int32) -> Int32 {
  let mut i = start
  let mut open = 0
  let mut close = 0
  while i < limit && !auto_end(source[i]) && source[i] != 60 {
    if source[i] == 40 {
      open += 1
    }
    if source[i] == 41 {
      close += 1
    }
    i += 1
  }
  let mut end = i
  while end > start {
    let c = source[end - 1]
    if c == 41 && close <= open {
      break
    }
    if c == 93 && end < limit && source[end] != 40 && source[end] != 91 {
      break
    }
    if c == 38 {
      let mut amp = end - 1
      while amp > start && auto_ascii_alpha(source[amp - 1]) {
        amp -= 1
      }
      if amp > start &&
        source[amp - 1] == 38 &&
        auto_entity_trail(source, amp - 1, end) {
        end = amp - 1
        continue
      }
      break
    }
    if c == 33 ||
      c == 34 ||
      c == 39 ||
      c == 41 ||
      c == 42 ||
      c == 44 ||
      c == 46 ||
      c == 58 ||
      c == 59 ||
      c == 63 ||
      c == 95 ||
      c == 126 {
      if c == 41 {
        close -= 1
      }
      end -= 1
      continue
    }
    break
  }
  end
}

///|
fn auto_protocol(source : String, from : Int32, limit : Int32) -> Int32 {
  let previous = if from == 0 { None } else { Some(source[from - 1]) }
  if previous is Some(c) && auto_ascii_alpha(c) {
    return -1
  }
  let remaining = lowercase(
    syn_slice(source, from, @cmp.minimum(limit, from + 8)),
  )
  let prefix = if remaining.has_prefix("https://") {
    8
  } else if remaining.has_prefix("http://") {
    7
  } else {
    return -1
  }
  let domain = auto_domain_end(source, from + prefix, limit)
  if domain < 0 {
    return -1
  }
  auto_path_end(source, domain, limit)
}

///|
fn auto_www(source : String, from : Int32, limit : Int32) -> Int32 {
  let previous = if from == 0 { None } else { Some(source[from - 1]) }
  if !auto_www_previous(previous) ||
    from + 4 >= limit ||
    lowercase(syn_slice(source, from, from + 4)) != "www." {
    return -1
  }
  let domain = auto_domain_end(source, from + 4, limit)
  if domain < 0 {
    return -1
  }
  auto_path_end(source, domain, limit)
}

///|
fn auto_email(source : String, from : Int32, limit : Int32) -> Int32 {
  let previous = if from == 0 { None } else { Some(source[from - 1]) }
  if previous is Some(c) && (c == 47 || auto_atext(c)) {
    return -1
  }
  if !auto_atext(source[from]) {
    return -1
  }
  let mut i = from
  while i < limit && auto_atext(source[i]) {
    i += 1
  }
  if i >= limit || source[i] != 64 {
    return -1
  }
  i += 1
  let domain_start = i
  let mut dot = false
  let mut data = false
  while i < limit {
    let c = source[i]
    if c == 46 {
      if i + 1 >= limit || !auto_ascii_alnum(source[i + 1]) {
        break
      }
      dot = true
      i += 1
    } else if auto_ascii_alnum(c) || c == 45 || c == 95 {
      data = true
      i += 1
    } else {
      break
    }
  }
  if i == domain_start || !data || !dot || !auto_ascii_alpha(source[i - 1]) {
    -1
  } else {
    i
  }
}

///|
fn auto_scan(source : String, from : Int32, to : Int32) -> Array[AutoSpan] {
  let spans = []
  let mut line_start = from
  let mut i = from
  while i < to {
    if source[i] == 10 || source[i] == 13 {
      line_start = i + 1
      i += 1
      continue
    }
    if auto_unbalanced_label(source, i, line_start) {
      i += 1
      continue
    }
    let mut end = -1
    let mut kind = ""
    if source[i] == 72 || source[i] == 104 {
      end = auto_protocol(source, i, to)
      if end > i {
        kind = "literalAutolinkHttp"
      }
    }
    if end < 0 && (source[i] == 87 || source[i] == 119) {
      end = auto_www(source, i, to)
      if end > i {
        kind = "literalAutolinkWww"
      }
    }
    if end < 0 && auto_atext(source[i]) {
      end = auto_email(source, i, to)
      if end > i {
        kind = "literalAutolinkEmail"
      }
    }
    if end > i {
      spans.push({ from: i, to: end, kind, })
      i = end
    } else {
      i += 1
    }
  }
  spans
}

///|
fn auto_token(
  doc : Document,
  kind : String,
  from : Int32,
  to : Int32,
  children~ : Array[Token] = [],
) -> Token {
  let builder = SyntaxBuilder::{
    source: doc.source,
    lines: doc.lines,
    offsets: doc.line_offsets,
    flat: [],
    missing: [],
  }
  let id = builder.reserve(kind, from, to, -1)
  builder.finish(id, children)
}

///|
fn auto_split_data(doc : Document, token : Token) -> Array[Token] {
  if !token.children.is_empty() {
    return [token]
  }
  let spans = auto_scan(doc.source, token.start.offset, token.end.offset)
  if spans.is_empty() {
    return [token]
  }
  let result = []
  let mut from = token.start.offset
  for span in spans {
    if from < span.from {
      result.push(auto_token(doc, "data", from, span.from))
    }
    let value = auto_token(doc, span.kind, span.from, span.to)
    result.push(
      auto_token(doc, "literalAutolink", span.from, span.to, children=[value]),
    )
    from = span.to
  }
  if from < token.end.offset {
    result.push(auto_token(doc, "data", from, token.end.offset))
  }
  result
}

///|
fn auto_rebuild(doc : Document, token : Token, forbidden : Bool) -> Token {
  let forbidden = forbidden ||
    [
      "autolink", "literalAutolink", "link", "image", "definition", "resource", "codeText",
      "codeFenced", "codeIndented", "htmlText", "htmlFlow", "mathText", "mathFlow",
    ].contains(token.kind)
  if forbidden || token.children.is_empty() {
    return token
  }
  let children = []
  for child in token.children {
    if child.kind == "data" {
      children.append(auto_split_data(doc, child))
    } else {
      children.push(auto_rebuild(doc, child, forbidden))
    }
  }
  { ..token, children, }
}

///|
fn syntax_postprocess_autolinks(doc : Document) -> Document {
  let roots = doc.tokens.map(token => auto_rebuild(doc, token, false))
  let flat_tokens : Array[Token] = []
  let tokens = roots.map(token => syn_reindex(token, -1, flat_tokens))
  { ..doc, tokens, flat_tokens, }
}
