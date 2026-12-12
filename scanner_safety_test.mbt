///|
test "plain mixed-script paths and identifiers stay intact beside editable prose" {
  for
    name in [
      "docs/第2章/说明.md", "docs/第2章/示例github文件.md", "./第2章/𠮷github.md",
      "第2章.md", "github中文.example.org", "字段github_id", "user2编号",
      "目录/第3版/说明", "docs/第2章/示例github文件.md:23", "用户github-api",
    ] {
    let source = "📝 \{name}，用github发布3份。"
    let expected = "📝 \{name}，用 GitHub 发布 3 份。"
    assert_eq(@moonprose.fix_prose(name), name)
    assert_eq(@moonprose.fix_spacing(name), name)
    assert_true(@moonprose.check_terminology(name).is_empty())
    assert_eq(@moonprose.fix_prose(source), expected)
    assert_eq(@moonprose.fix_prose(expected), expected)
    let hits = @moonprose.check_prose(source)
    assert_eq(hits.length(), 5)
    assert_eq(hits[0].start, name.length() + 5)
  }
  let text = "变量 user2编号 和 字段github_id。"
  assert_eq(@moonprose.fix_prose(text), text)
  assert_eq(
    @moonprose.fix_prose("用github.结束，版本2发布。"),
    "用 GitHub.结束，版本 2 发布。",
  )
}

///|
test "details can contain Markdown paragraphs but pre and comments are opaque" {
  let details = "<details>\n\n中文github\n\n</details>\n"
  assert_eq(
    @moonprose.fix_prose(details),
    "<details>\n\n中文 GitHub\n\n</details>\n",
  )
  for
    block in ["<pre>\n\n中文github\n\n</pre>", "<!--\n\n中文github\n\n-->"] {
    assert_eq(@moonprose.fix_prose(block), block)
  }
}

///|
test "spacing and terminology leave protected Markdown intact" {
  let protected_markup = [
    "- a\n  - 中文English github\n  使用github开发", "| 中文English | github |\n| --- | --- |\n| 使用github开发 | 中文Node20 |",
    "中文English | github\n--- | ---\n使用github开发 | 中文Node20", "| 中文English | github |",
    "> 中文English\n> 使用github开发\n>\n> 中文Node20", "# 中文English github",
    "使用github开发\n===", "中文\\*English github", "中文\\[a\\] github",
    "`中文English github`", "```md\n中文English github\n\n使用github开发\n```",
    "~~~md\n中文English github\n\n使用github开发\n~~~", "    中文English github",
    "  中文English github", "[中文English github](./中文English)", "![中文English github](./中文English.png)",
    "[中文English github][repo]\n\n[repo]: ./中文English", "<https://example.org/中文English/github>",
    "https://example.org/中文English/github", "[[中文English github|使用github开发]]",
    "$中文English github$", "$$中文English github$$", "$$\n中文English github\n\n使用github开发\n$$",
    "<span title=\"中文English github\">使用github开发</span>", "<div>\n中文English github\n</div>",
    "<!--\n中文English github\n\n使用github开发\n-->",
  ]
  for markup in protected_markup {
    let source = markup + "\n\n正文github开发"
    assert_eq(@moonprose.fix_prose(source), markup + "\n\n正文 GitHub 开发")
  }
}

///|
test "leading YAML and TOML metadata stay intact with BOM and CRLF" {
  for delimiter in ["---", "+++"] {
    for ending in ["\n", "\r\n", "\r"] {
      for bom in ["", "\u{FEFF}"] {
        let metadata = "\{bom}\{delimiter} \{ending}title: 中文English github\{ending}\{ending}使用github开发\{ending}\{delimiter}\t\{ending}"
        assert_eq(
          @moonprose.fix_prose(metadata + "正文github开发"),
          metadata + "正文 GitHub 开发",
        )
      }
    }
  }
}

///|
test "unclosed frontmatter prevents all edits" {
  for
    source in [
      "---\ntitle: 中文English\n\n使用github开发", "+++\r\ntitle = \"中文English\"\r\n\r\n使用github开发",
      "\u{FEFF}+++\rtitle = \"中文English\"\r\r使用github开发",
    ] {
    assert_true(@moonprose.prose_ranges(source).is_empty())
    assert_eq(@moonprose.fix_prose(source), source)
  }
}

///|
test "opt-in plain ATX headings preserve default scope and precise UTF-16 offsets" {
  let source = "# 📝用github发布 ##\r\n\r\n## 说明Node20"
  assert_true(@moonprose.check_prose(source).is_empty())
  let issues = @moonprose.check_prose_with(source, headings=true)
  inspect(issues.length(), content="4")
  let term = issues[1]
  assert_eq(term.line, 1)
  assert_eq(term.column, 6)
  assert_eq(source[term.start:term.end].to_owned(), "github")
  let selected = @moonprose.check_prose_with(source, headings=true, allowed_lines=[
    3,
  ])
  assert_eq(selected.length(), 1)
  assert_eq(selected[0].line, 3)
  assert_eq(@moonprose.fix_prose(source), source)
}

///|
test "heading mode skips nested, ambiguous and styled Markdown headings" {
  for
    source in [
      "> # 中文github", "    # 中文github", "- # 中文github", "~~~md\n# 中文github\n~~~",
      "中文github\n===", "# `中文github`", "# 中文github [链接](./a.md)",
      "# 中文github **重点**", "# 中文github $x$", "# 中文github <b>", "# 中文\\github",
      "# 中文github | 示例", "---\ntitle: 中文github\n---",
    ] {
    assert_true(@moonprose.check_prose_with(source, headings=true).is_empty())
  }
}

///|
test "a first-line thematic break does not disable the document" {
  // `------` and `----` are thematic breaks and `---foo` is plain text; none of
  // them may be mistaken for frontmatter, which would skip the whole file.
  for source in ["------", "----", "---foo"] {
    let body = "\{source}\n\n正文github开发\n"
    assert_eq(@moonprose.fix_prose(body), "\{source}\n\n正文 GitHub 开发\n")
  }
  assert_true(@moonprose.prose_ranges("---\ntitle: x\n").is_empty())
  assert_eq(
    @moonprose.fix_prose("---\ntitle: x\n---\n\n正文github\n"),
    "---\ntitle: x\n---\n\n正文 GitHub\n",
  )
}
