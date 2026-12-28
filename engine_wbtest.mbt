///|
fn finding(
  rule : String,
  line : Int32,
  column~ : Int32 = 1,
  length~ : Int32 = 0,
  detail? : String,
  context? : String,
  fix? : Fix,
) -> Finding {
  { rule, line, column, length, detail, context, fix, }
}

///|
fn engine_test_rule() -> Rule {
  {
    info: {
      id: "TST001",
      aliases: ["no-todo"],
      tags: ["policy"],
      description: "No TODO markers",
    },
    check: fn(doc, _options) {
      let out = []
      for i, line in doc.lines {
        if line.contains("TODO") {
          out.push(finding("TST001", i + 1))
        }
      }
      out
    },
  }
}

///|
test "engine custom rules aliases tags and config precedence" {
  let config = @json.parse("{\"default\":false,\"policy\":true}")
  assert_eq(
    lint("TODO\n", config~, custom_rules=[engine_test_rule()]).unwrap().length(),
    1,
  )
  let config = @json.parse(
    "{\"default\":false,\"policy\":true,\"no-todo\":false}",
  )
  assert_eq(
    lint("TODO\n", config~, custom_rules=[engine_test_rule()]).unwrap().length(),
    0,
  )
  assert_true(lint("", config=@json.Json::array([])) is Err(InvalidConfig(_)))
  assert_true(
    lint("", custom_rules=[engine_test_rule(), engine_test_rule()])
    is Err(InvalidConfig(_)),
  )
}

///|
test "engine directive file next line capture restore" {
  let source = "<!-- markdownlint-disable-file -->\nTODO\n<!-- markdownlint-enable no-todo -->\nTODO\n<!-- markdownlint-capture -->\n<!-- markdownlint-disable -->\nTODO\n<!-- markdownlint-restore -->\nTODO\n<!-- markdownlint-disable-next-line TST001 -->\nTODO\nTODO <!-- markdownlint-disable-line policy -->\nTODO\n"
  let results = lint(source, config=@json.parse("{\"default\":false}"), custom_rules=[
    engine_test_rule(),
  ]).unwrap()
  assert_eq(results.map(f => f.line), [4, 9, 13])
}

///|
test "engine configure file and disabled inline control" {
  let source = "<!-- markdownlint-configure-file {\"default\":false,\"no-todo\":true} -->\nTODO\n"
  assert_eq(
    lint(source, custom_rules=[engine_test_rule()]).unwrap().map(f => f.rule),
    ["TST001"],
  )
  assert_eq(
    lint(
      "TODO <!-- markdownlint-disable-line -->\n",
      config=@json.parse("{\"default\":false,\"TST001\":true}"),
      custom_rules=[engine_test_rule()],
      no_inline_config=true,
    )
    .unwrap()
    .length(),
    1,
  )
}

///|
test "custom diagnostics allow end insertions but reject past-end and overflowing ranges" {
  let config = @json.parse("{\"default\":false,\"TST001\":true}")
  for (column, length) in [(5, 0), (2, 2147483647), (2147483647, 2)] {
    let rule = {
      ..engine_test_rule(),
      check: fn(_, _) { [finding("TST001", 1, column~, length~)] },
    }
    assert_true(
      lint("abc", config~, custom_rules=[rule]) is Err(InvalidFinding(_)),
    )
  }
  let end_rule = {
    ..engine_test_rule(),
    check: fn(_, _) { [finding("TST001", 1, column=4)] },
  }
  assert_eq(lint("abc", config~, custom_rules=[end_rule]).unwrap().length(), 1)
}
