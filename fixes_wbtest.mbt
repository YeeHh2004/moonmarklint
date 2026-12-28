///|
fn fix_test_finding(fix : Fix) -> Finding {
  {
    rule: "TEST",
    line: fix.line,
    column: 1,
    length: 0,
    detail: None,
    context: None,
    fix: Some(fix),
  }
}

///|
test "fixes deduplicate collapse and handle CRLF" {
  let remove = fix_test_finding({
    line: 1,
    column: 2,
    delete_count: 2,
    insert_text: "",
  })
  let insert = fix_test_finding({
    line: 1,
    column: 2,
    delete_count: 0,
    insert_text: "X",
  })
  let result = apply_fixes("abcd\r\nnext\r\n", [remove, remove, insert]).unwrap()
  assert_eq(result.source, "aXd\r\nnext\r\n")
  assert_eq(result.applied, 1)
  assert_eq(result.skipped, 2)
  assert_eq(
    apply_edits("abcd\r\nnext\r\n", result.edits).unwrap(),
    result.source,
  )
}

///|
test "fixes delete entire line and preserve trailing newline" {
  let f = fix_test_finding({
    line: 2,
    column: 1,
    delete_count: -1,
    insert_text: "",
  })
  assert_eq(apply_fixes("a\nb\nc\n", [f]).unwrap().source, "a\nc\n")
  assert_eq(apply_fixes("a\r\nb\nc\r", []).unwrap().source, "a\nb\nc\n")
}

///|
test "fixes reject invalid batch atomically" {
  let f = fix_test_finding({
    line: 2,
    column: 1,
    delete_count: 0,
    insert_text: "x",
  })
  assert_true(apply_fixes("one line", [f]) is Err(InvalidFix(_)))
  assert_true(
    apply_edits("abc", [{ offset: 2, length: 2, content: "", }])
    is Err(InvalidFix(_)),
  )
  assert_true(apply_edits("abc", [], expected_source="old") is Err(Conflict(_)))
  assert_true(
    apply_edits("abc", [
      { offset: 0, length: 2, content: "X", },
      { offset: 1, length: 1, content: "Y", },
    ])
    is Err(Conflict(_)),
  )
  assert_eq(
    apply_edits("abc", [
      { offset: 0, length: 1, content: "X", },
      { offset: 1, length: 1, content: "Y", },
    ]).unwrap(),
    "XYc",
  )
}

///|
test "edits preserve surrogate pairs and insertion ordering" {
  assert_true(
    apply_edits("😀", [{ offset: 1, length: 0, content: "x", }])
    is Err(InvalidFix(_)),
  )
  assert_eq(
    apply_edits("😀", [{ offset: 0, length: 2, content: "中", }]).unwrap(),
    "中",
  )
  assert_true(
    apply_edits("abc", [
      { offset: 1, length: 0, content: "x", },
      { offset: 1, length: 0, content: "y", },
    ])
    is Err(Conflict(_)),
  )
}

///|
test "initial BOM is excluded from diagnostic columns and preserved by fixes" {
  let f = fix_test_finding({
    line: 1,
    column: 4,
    delete_count: 2,
    insert_text: "",
  })
  assert_eq(
    apply_fixes("\u{feff}abc  \n", [f]).unwrap().source,
    "\u{feff}abc\n",
  )
  assert_eq(lint("\u{feff}# Title\n").unwrap().length(), 0)
}

///|
test "line fixes cannot split a surrogate pair on either side" {
  let source = "\u{feff}Title\r\nA😀B\r\n"
  for (column, count) in [(3, 0), (2, 1), (3, 1)] {
    let bad = fix_test_finding({
      line: 2,
      column,
      delete_count: count,
      insert_text: "x",
    })
    assert_true(apply_fixes(source, [bad]) is Err(InvalidFix(_)))
  }
  let valid = fix_test_finding({
    line: 2,
    column: 2,
    delete_count: 2,
    insert_text: "中",
  })
  assert_eq(
    apply_fixes(source, [valid]).unwrap().source,
    "\u{feff}Title\r\nA中B\r\n",
  )
}
