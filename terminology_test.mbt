///|
test "repair casing in prose but not identifiers or markup" {
  let source = "用github和moonbit编写javascript。 `用github` [github](https://github.com)\n\n域名 github.com，路径 docs/github，包 github-cli，名称 github_api。\n"
  let expected = "用 GitHub 和 MoonBit 编写 JavaScript。 `用github` [github](https://github.com)\n\n域名 github.com，路径 docs/github，包 github-cli，名称 github_api。\n"
  inspect(@moonprose.fix_prose(source), content=expected)
  inspect(@moonprose.fix_prose(expected), content=expected)
  inspect(@moonprose.prose_diff(expected), content="")
}

///|
test "a casing-only problem has a real line and UTF-16 column" {
  let issues = @moonprose.check_terminology(
    "无问题\n\n📝 用 github 发布。\n",
  )
  inspect(issues.length(), content="1")
  inspect(issues[0].line, content="3")
  inspect(issues[0].column, content="6")
  inspect(issues[0].expected, content="GitHub")
}

///|
test "supplementary Han separates terms on either side at UTF-16 offsets" {
  let source = "正文\r\n\r\n𠮷github𠮷moonbit𠮷"
  let issues = @moonprose.check_terminology(source)
  assert_eq(
    issues.map(term => (term.start, term.end, term.line, term.column)),
    [(8, 14, 3, 3), (16, 23, 3, 11)],
  )
  assert_eq(
    @moonprose.fix_prose(source),
    "正文\r\n\r\n𠮷 GitHub 𠮷 MoonBit 𠮷",
  )
}

///|
test "team dictionary overrides casing and respects Markdown and line filters" {
  guard @moonprose.TermDictionary::parse(
      "\u{FEFF}# team terms\r\nOpenAI\r\nGithub\r\n",
    )
    is Ok(dictionary) else {
    fail("Expected a valid dictionary")
  }
  let source = "用 openai 和 GITHUB。\r\n\r\n旧 OPENAI。 `openai` [openai](https://openai.com)"
  assert_eq(
    @moonprose.fix_prose_with(source, dictionary~, allowed_lines=[1]),
    "用 OpenAI 和 Github。\r\n\r\n旧 OPENAI。 `openai` [openai](https://openai.com)",
  )
}

///|
test "team dictionary rejects unsafe and duplicate spellings" {
  for text in ["OpenAI\nopenai", "Open.AI", "Open AI", "5G"] {
    assert_true(@moonprose.TermDictionary::parse(text) is Err(_))
  }
}

///|
test "sentence punctuation ends a term while domains and paths stay whole" {
  for
    (source, expected) in [
      ("用github.结束", "用 GitHub.结束"),
      ("备注github:说明", "备注 GitHub:说明"),
      ("用\"github\"引用", "用\"GitHub\"引用"),
    ] {
    assert_eq(@moonprose.fix_prose(source), expected)
  }
  let guarded_names = [
    "域名github.com", "端口github:8080", "路径docs/github", "包github-cli",
    "名称github_api", "版本v1.0",
  ]
  for source in guarded_names {
    assert_eq(@moonprose.check_terminology(source).length(), 0)
  }
}
