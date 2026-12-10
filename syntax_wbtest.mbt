///|
fn syntax_first(doc : Document, kind : String) -> Token {
  for token in doc.flat_tokens {
    if token.kind == kind {
      return token
    }
  }
  abort("missing syntax token: " + kind)
}

///|
test "syntax preserves original UTF16 CRLF offsets and source slices" {
  let doc = parse("# 😄 *你好*\r\n\r\ntext ` code `\r\n")
  assert_eq(doc.lines.length(), 4)
  assert_eq(syntax_first(doc, "atxHeadingSequence").text, "#")
  assert_eq(syntax_first(doc, "emphasis").text, "*你好*")
  assert_eq(syntax_first(doc, "emphasis").start.column, 6)
  assert_eq(syntax_first(doc, "codeTextData").text, "code")
  for token in doc.flat_tokens {
    assert_eq(
      token.text,
      syn_slice(doc.source, token.start.offset, token.end.offset),
    )
    assert_eq(doc.flat_tokens[token.id].kind, token.kind)
    for child in token.children {
      assert_eq(child.parent_id, token.id)
    }
  }
}

///|
test "syntax AST context excludes apparent syntax inside code" {
  let doc = parse("```md\n# fake\n- fake *strong* [x](a)\n```\n\n# real\n")
  assert_eq(tokens_of(doc, ["atxHeading"]).length(), 1)
  assert_eq(tokens_of(doc, ["link", "emphasis", "listUnordered"]).length(), 0)
  assert_eq(tokens_of(doc, ["codeFlowValue"]).length(), 2)
  assert_eq(syntax_first(doc, "codeFencedFenceInfo").text, "md")
  assert_eq(tokens_of(doc, ["codeFencedFence"]).length(), 2)
}

///|
test "syntax nested list and blockquote preserve container context" {
  let doc = parse("> - # A\n>   continuation\n>   - nested\n")
  assert_eq(tokens_of(doc, ["blockQuote"]).length(), 1)
  assert_eq(tokens_of(doc, ["listUnordered"]).length(), 2)
  assert_eq(tokens_of(doc, ["blockQuotePrefix"]).length(), 3)
  let heading = syntax_first(doc, "atxHeading")
  assert_true(parent_of_type(doc, heading, ["listUnordered"]) is Some(_))
  assert_eq(syntax_first(doc, "blockQuote").end.line, 3)
}

///|
test "syntax GFM table rows retain raw extra cells and escaped pipes" {
  let doc = parse("| a | b |\n|---|---|\n| c\\|d | e | extra |\n")
  assert_eq(tokens_of(doc, ["table"]).length(), 1)
  assert_eq(tokens_of(doc, ["tableLint"]).length(), 1)
  assert_eq(
    tokens_of(doc, ["tableHeader"])
    .filter(t => parent_of_type(doc, t, ["table"]) is Some(_))
    .length(),
    2,
  )
  assert_eq(
    tokens_of(doc, ["tableDelimiter"])
    .filter(t => parent_of_type(doc, t, ["table"]) is Some(_))
    .length(),
    2,
  )
  assert_eq(
    tokens_of(doc, ["tableData"])
    .filter(t => parent_of_type(doc, t, ["table"]) is Some(_))
    .length(),
    3,
  )
}

///|
test "syntax front matter is masked while diagnostics keep original rows" {
  let doc = parse("---\ntitle: '# false'\n---\n# true\n")
  assert_eq(doc.front_matter_lines.length(), 3)
  assert_eq(doc.lines[1], "")
  assert_eq(syntax_first(doc, "atxHeading").start.line, 4)
}

///|
test "syntax links distinguish destinations labels HTML and code" {
  let doc = parse(
    "[label](path \"title\") ![alt](image.png) <https://example.com> <b id=\"a\">x</b>\n",
  )
  assert_eq(tokens_of(doc, ["link"]).length(), 1)
  assert_eq(tokens_of(doc, ["image"]).length(), 1)
  assert_eq(syntax_first(doc, "resourceDestinationString").text, "path")
  assert_eq(tokens_of(doc, ["htmlText"]).length(), 2)
  assert_eq(tokens_of(doc, ["autolink"]).length(), 1)
}

///|
test "syntax undefined references retain candidates without parsing code as links" {
  let doc = parse("[bad][missing] [collapsed][] [shortcut] ` [code][not] `\n")
  assert_eq(tokens_of(doc, ["undefinedReferenceFull"]).length(), 1)
  assert_eq(tokens_of(doc, ["undefinedReferenceCollapsed"]).length(), 1)
  assert_eq(tokens_of(doc, ["undefinedReferenceShortcut"]).length(), 1)
  assert_eq(syntax_first(doc, "undefinedReferenceFull").text, "[bad][missing]")
  assert_eq(
    syntax_first(doc, "undefinedReferenceCollapsed").text,
    "[collapsed][]",
  )
  assert_eq(syntax_first(doc, "undefinedReferenceShortcut").text, "[shortcut]")
}

///|
test "syntax footnotes and table inline syntax remain structural" {
  let doc = parse("A[^n]\n\n[^n]: note\n\n| *x* | [a](b) |\n|---|---|\n")
  assert_eq(tokens_of(doc, ["gfmFootnoteDefinition"]).length(), 1)
  assert_eq(tokens_of(doc, ["gfmFootnoteCall"]).length(), 1)
  assert_eq(
    tokens_of(doc, ["tableContent"])
    .filter(t => parent_of_type(doc, t, ["table"]) is Some(_))
    .length(),
    4,
  )
  let emphasis = syntax_first(doc, "emphasis")
  assert_true(parent_of_type(doc, emphasis, ["tableContent"]) is Some(_))
  let row = syntax_first(doc, "tableRow")
  assert_eq(row.children.length(), 2)
  assert_eq(row.children[0].children[0].kind, "tableCellDivider")
}

///|
test "syntax duplicate reference definitions remain available to lint" {
  let doc = parse("[same]: first\n[same]: second\n\n[same]\n")
  assert_eq(tokens_of(doc, ["definition"]).length(), 2)
}

///|
test "syntax comment masking preserves source and follows block inline validity" {
  let source = "<!-- 😄 text  \r\n next -->\r\nx<!-->bad-->y\r\n"
  let doc = parse(source)
  assert_eq(doc.source, source)
  assert_eq(doc.lines[0], "<!-- .. ......")
  assert_eq(doc.lines[1], " .... -->")
  assert_eq(doc.lines[2], "x<!-->bad-->y")
  assert_eq(
    syn_clear_comments("<!--text--><!--text-->"),
    "<!--....--><!--....-->",
  )
  assert_eq(syn_clear_comments("<!--unclosed"), "<!--unclosed")
  assert_eq(syn_clear_comments("| <!--\nx--> |"), "| <!--\nx--> |")
}

///|
test "syntax closing heading sequences extend the parser semantic span" {
  let doc = parse("##  Hello  ##\n")
  assert_eq(tokens_of(doc, ["atxHeadingSequence"]).length(), 2)
  assert_eq(syntax_first(doc, "atxHeading").text, "##  Hello  ##")
}

///|
test "syntax escapes and valid entities split text without inventing entities" {
  let doc = parse("# A\\* &amp; &bogus; &#65;\n\n[a](#a\\*)\n")
  assert_eq(tokens_of(doc, ["characterEscapeValue"]).length(), 2)
  assert_eq(tokens_of(doc, ["characterReference"]).length(), 2)
  assert_true(tokens_of(doc, ["data"]).any(t => t.text.contains("&bogus;")))
  assert_eq(syntax_first(doc, "resourceDestinationString").children.length(), 2)
}

///|
test "syntax HTML flow reproduces inline tag tokens for rules" {
  let doc = parse("<h1>Title</h1>\n\n<style> x\n</style>\n\ntext <em>x</em>\n")
  assert_eq(tokens_of(doc, ["htmlFlow"]).length(), 2)
  assert_eq(tokens_of(doc, ["htmlText"]).map(t => t.text), [
    "<h1>", "</h1>", "<style>", "</style>", "<em>", "</em>",
  ])
  let inline = tokens_of(doc, ["htmlText"]).filter(t => {
    parent_of_type(doc, t, ["htmlFlow"]) is None
  })
  assert_eq(inline.map(t => t.text), ["<em>", "</em>"])
}

///|
test "syntax math tokens preserve fences sequences padding and line data" {
  let doc = parse("$$\nx+y\n$$\n\n$ x $ and $$y$$\n")
  assert_eq(tokens_of(doc, ["mathFlowFenceSequence"]).map(t => t.text), [
    "$$", "$$",
  ])
  assert_eq(tokens_of(doc, ["mathFlowValue"]).map(t => t.text), ["x+y"])
  assert_eq(tokens_of(doc, ["mathTextSequence"]).map(t => t.text), [
    "$", "$", "$$", "$$",
  ])
  assert_eq(tokens_of(doc, ["mathTextPadding"]).length(), 2)
  assert_eq(tokens_of(doc, ["mathTextData"]).map(t => t.text), ["x", "y"])
}
