///|
/// Preferred newline: ties favor LF, then CRLF, then CR, like markdownlint.
fn fix_newline(source : String) -> String {
  let mut lf = 0
  let mut cr = 0
  let mut crlf = 0
  let mut i = 0
  while i < source.length() {
    if source[i] == 13 {
      if i + 1 < source.length() && source[i + 1] == 10 {
        crlf = crlf + 1
        i = i + 1
      } else {
        cr = cr + 1
      }
    } else if source[i] == 10 {
      lf = lf + 1
    }
    i = i + 1
  }
  if lf >= crlf && lf >= cr {
    "\n"
  } else if crlf >= cr {
    "\r\n"
  } else {
    "\r"
  }
}

///|
fn fix_lines(source : String) -> Array[String] {
  let lines = []
  let mut from = 0
  let mut i = 0
  while i < source.length() {
    if source[i] == 10 || source[i] == 13 {
      lines.push(syn_slice(source, from, i))
      if source[i] == 13 && i + 1 < source.length() && source[i + 1] == 10 {
        i = i + 1
      }
      from = i + 1
    }
    i = i + 1
  }
  lines.push(syn_slice(source, from, source.length()))
  lines
}

///|
/// Apply frozen-reference fix ordering, duplicate collapse and overlap policy.
/// Returned edits describe the full source replacement because mixed newlines
/// are normalized to the preferred newline by the reference algorithm.
pub fn apply_fixes(
  source : String,
  findings : Array[Finding],
) -> Result[FixResult, LintError] {
  let original_source = source
  let bom = source.has_prefix("\u{feff}")
  let source = if bom { syn_slice(source, 1, source.length()) } else { source }
  let lines = fix_lines(source)
  let newline = fix_newline(source)
  let fixes : Array[Fix] = []
  for f in findings {
    if f.fix is Some(original) {
      let fix = {
        ..original,
        line: if original.line == 0 {
          f.line
        } else {
          original.line
        },
        column: if original.column == 0 {
          1
        } else {
          original.column
        },
      }
      if fix.line < 1 ||
        fix.line > lines.length() ||
        fix.column < 1 ||
        fix.column > lines[fix.line - 1].length() + 1 ||
        fix.delete_count < -1 ||
        (
          fix.delete_count >= 0 &&
          fix.delete_count > lines[fix.line - 1].length() - fix.column + 1
        ) {
        return Err(InvalidFix("fix is outside its source line"))
      }
      if fix.delete_count >= 0 {
        let line = lines[fix.line - 1]
        let start = fix.column - 1
        if !fix_boundary(line, start) ||
          !fix_boundary(line, start + fix.delete_count) {
          return Err(InvalidFix("fix splits a UTF-16 surrogate pair"))
        }
      }
      fixes.push(fix)
    }
  }
  let total = fixes.length()
  let indexed = fixes.mapi((i, f) => (i, f))
  indexed.sort_by((a, b) => {
    let a = a.1
    let b = b.1
    if a.line != b.line {
      b.line - a.line
    } else if (a.delete_count == -1) != (b.delete_count == -1) {
      if a.delete_count == -1 {
        1
      } else {
        -1
      }
    } else if a.column != b.column {
      b.column - a.column
    } else {
      b.insert_text.length() - a.insert_text.length()
    }
  })
  let unique : Array[Fix] = []
  for pair in indexed {
    if unique.last() != Some(pair.1) {
      unique.push(pair.1)
    }
  }
  // Merge an insertion with the adjacent deletion at the identical point.
  let collapsed : Array[Fix] = []
  for f in unique {
    if collapsed.last() is Some(previous) &&
      previous.line == f.line &&
      previous.column == f.column &&
      f.insert_text == "" &&
      f.delete_count > 0 &&
      previous.insert_text != "" &&
      previous.delete_count == 0 {
      ignore(collapsed.pop())
      collapsed.push({ ..f, insert_text: previous.insert_text, })
    } else {
      collapsed.push(f)
    }
  }
  let edited : Array[String?] = lines.map(s => Some(s))
  let mut last_line = -1
  let mut last_column = -1
  let mut applied = 0
  for f in collapsed {
    let index = f.column - 1
    if f.line != last_line ||
      f.delete_count == -1 ||
      index + f.delete_count <=
      last_column - (if f.delete_count > 0 { 0 } else { 1 }) {
      if f.delete_count == -1 {
        edited[f.line - 1] = None
        applied = applied + 1
      } else if edited[f.line - 1] is Some(line) {
        let insertion = f.insert_text.replace_all(old="\n", new=newline[:])
        let value = syn_slice(line, 0, index) +
          insertion +
          syn_slice(line, index + f.delete_count, line.length())
        edited[f.line - 1] = Some(value)
        applied = applied + 1
      }
    }
    last_line = f.line
    last_column = index
  }
  let result = (if bom { "\u{feff}" } else { "" }) +
    edited.filter_map(s => s).join(newline)
  let edits = if result == original_source {
    []
  } else {
    [{ offset: 0, length: original_source.length(), content: result, }]
  }
  Ok({ source: result, edits, applied, skipped: total - applied, })
}

///|
fn fix_boundary(source : String, offset : Int32) -> Bool {
  !(offset > 0 &&
  offset < source.length() &&
  source[offset - 1] >= 0xd800 &&
  source[offset - 1] <= 0xdbff &&
  source[offset] >= 0xdc00 &&
  source[offset] <= 0xdfff)
}

///|
/// Apply an atomic batch of original UTF-16 offsets. Overlaps and stale snapshots
/// return an error before changing anything; adjacent edits are permitted.
pub fn apply_edits(
  source : String,
  edits : Array[TextEdit],
  expected_source? : String,
) -> Result[String, LintError] {
  if expected_source is Some(expected) && expected != source {
    return Err(Conflict("source snapshot changed"))
  }
  let indexed = edits.mapi((i, edit) => (i, edit))
  for (_, edit) in indexed {
    if edit.offset < 0 ||
      edit.length < 0 ||
      edit.offset > source.length() ||
      edit.length > source.length() - edit.offset {
      return Err(InvalidFix("edit is outside source bounds"))
    }
    if !fix_boundary(source, edit.offset) ||
      !fix_boundary(source, edit.offset + edit.length) {
      return Err(InvalidFix("edit splits a UTF-16 surrogate pair"))
    }
  }
  indexed.sort_by((a, b) => {
    if a.1.offset != b.1.offset {
      a.1.offset - b.1.offset
    } else {
      a.0 - b.0
    }
  })
  let out = StringBuilder()
  let mut cursor = 0
  let mut last_insertion = -1
  for (_, edit) in indexed {
    if edit.offset < cursor || edit.offset == last_insertion {
      return Err(Conflict("edits overlap or insert at the same position"))
    }
    out.write_string(syn_slice(source, cursor, edit.offset))
    out.write_string(edit.content)
    cursor = edit.offset + edit.length
    last_insertion = if edit.length == 0 { edit.offset } else { -1 }
  }
  out.write_string(syn_slice(source, cursor, source.length()))
  Ok(out.to_string())
}
