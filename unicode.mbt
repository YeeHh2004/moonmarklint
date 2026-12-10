///|
fn regex_pattern_valid(pattern : String) -> Bool {
  try {
    ignore(@regexp.compile(pattern[:]))
    true
  } catch {
    _ => false
  }
}

///|
/// Internal callers validate configured patterns before evaluating rules.
fn regex_matches(
  pattern : String,
  text : String,
  ignore_case~ : Bool = false,
) -> Bool {
  try {
    let re = @regexp.compile(
      pattern[:],
      flags=if ignore_case { "i"[:] } else { ""[:] },
    )
    re.execute(text[:]).matched()
  } catch {
    _ => false
  }
}

///|
fn lowercase(text : String) -> String {
  let chars = text.to_array()
  let out = StringBuilder()
  for i, ch in chars {
    if ch == 'Σ' {
      let mut before = false
      let mut j = i - 1
      while j >= 0 {
        let c = chars[j]
        if @ucd.is_lowercase(c) || @ucd.is_uppercase(c) {
          before = true
          break
        }
        if @ucd.general_category(c) is (Mn | Me | Cf | Lm | Sk) {
          j = j - 1
        } else {
          break
        }
      }
      let mut after = false
      j = i + 1
      while j < chars.length() {
        let c = chars[j]
        if @ucd.is_lowercase(c) || @ucd.is_uppercase(c) {
          after = true
          break
        }
        if @ucd.general_category(c) is (Mn | Me | Cf | Lm | Sk) {
          j = j + 1
        } else {
          break
        }
      }
      out.write_string(if before && !after { "ς" } else { "σ" })
    } else {
      out.write_string(@ucd.to_lowercase(ch))
    }
  }
  out.to_string()
}

///|
fn is_absolute_url(text : String) -> Bool {
  @url.Url::try_parse(text[:]) is Some(_)
}

///|
fn width_visible(c : Char) -> Bool {
  !@ucd.is_default_ignorable_code_point(c) &&
  !(@ucd.general_category(c) is (Cc | Cf | Mn | Me | Cs))
}

///|
fn width_east(c : Char) -> Int32 {
  if @ucd.east_asian_width(c) is (F | W) {
    2
  } else {
    1
  }
}

///|
fn width_hangul(c : Char, category : Int32) -> Bool {
  let n = c.to_int()
  match category {
    0 => (n >= 0x1100 && n <= 0x115f) || (n >= 0xa960 && n <= 0xa97c)
    1 => (n >= 0x1160 && n <= 0x11a7) || (n >= 0xd7b0 && n <= 0xd7c6)
    _ => (n >= 0x11a8 && n <= 0x11ff) || (n >= 0xd7cb && n <= 0xd7fb)
  }
}

///|
/// Terminal cell width: grapheme clusters, emoji, combining marks, EAW and Hangul.
fn display_width(text : String) -> Int32 {
  // ECMA-48 CSI/OSC escape sequences contribute no displayed cells.
  let cleaned = StringBuilder()
  let mut index = 0
  let mut from = 0
  while index < text.length() {
    if text[index] == 0x1b || text[index] == 0x9b {
      cleaned.write_string(syn_slice(text, from, index))
      let csi = text[index] == 0x9b
      index = index + 1
      if csi || (index < text.length() && text[index] == 0x5b) {
        if !csi {
          index = index + 1
        }
        while index < text.length() {
          let c = text[index]
          index = index + 1
          if c >= 0x40 && c <= 0x7e {
            break
          }
        }
      } else if index < text.length() && text[index] == 0x5d {
        index = index + 1
        while index < text.length() {
          if text[index] == 7 {
            index = index + 1
            break
          }
          if text[index] == 0x1b &&
            index + 1 < text.length() &&
            text[index + 1] == 0x5c {
            index = index + 2
            break
          }
          index = index + 1
        }
      }
      from = index
    } else {
      index = index + 1
    }
  }
  cleaned.write_string(syn_slice(text, from, text.length()))
  let source = cleaned.to_string()
  let mut width = 0
  for cluster in @segment.graphemes(source[:]).iter() {
    let all = cluster.to_owned().to_array()
    let visible = all.filter(width_visible)
    if visible.is_empty() {
      continue
    }
    let first = visible[0]
    let pictographs = all.filter(@ucd.is_extended_pictographic).length()
    let emoji = @ucd.is_emoji_presentation(first) ||
      (all.contains('\u{fe0f}') && @ucd.has_emoji_variation_sequence(first)) ||
      (all.contains('\u{200d}') && pictographs >= 2) ||
      (
        all.contains('\u{20e3}') &&
        (first == '#' || first == '*' || (first >= '0' && first <= '9'))
      )
    if emoji {
      width = width + 2
      continue
    }
    if width_hangul(first, 0) ||
      width_hangul(first, 1) ||
      width_hangul(first, 2) {
      let mut n = 0
      while n < visible.length() {
        if width_hangul(visible[n], 0) &&
          n + 1 < visible.length() &&
          width_hangul(visible[n + 1], 1) {
          width = width + 2
          n = n + 2
          if n < visible.length() && width_hangul(visible[n], 2) {
            n = n + 1
          }
        } else {
          width = width + width_east(visible[n])
          n = n + 1
        }
      }
    } else {
      width = width + width_east(first)
      for c in visible[1:] {
        if @ucd.general_category(c) is Mc ||
          (c >= '\u{ff00}' && c <= '\u{ffef}') {
          width = width + width_east(c)
        }
      }
    }
  }
  width
}
