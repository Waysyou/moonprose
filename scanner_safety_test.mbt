///|
test "inline ASCII compounds leave both edges and nearby prose editable" {
  for
    (source, expected) in [
      ("打开node.js文档", "打开 node.js 文档"),
      ("调用github_api接口", "调用 github_api 接口"),
      ("详见docs/中文说明", "详见 docs/中文说明"),
      ("使用a/b示例", "使用 a/b 示例"),
      ("请升级到v2.0.1", "请升级到 v2.0.1"),
      ("2.0版本", "2.0 版本"),
      ("使用github-cli发布", "使用 github-cli 发布"),
      (
        "打开node.js文档并用github发布3份。", "打开 node.js 文档并用 GitHub 发布 3 份。",
      ),
      (
        "用github发布3份再打开node.js文档", "用 GitHub 发布 3 份再打开 node.js 文档",
      ),
      (
        "查看版本2.0更新并用github发布。", "查看版本 2.0 更新并用 GitHub 发布。",
      ),
      (
        "使用node.js调用github_api接口", "使用 node.js 调用 github_api 接口",
      ),
      ("𠮷github.com𠮷moonbit", "𠮷 github.com 𠮷 MoonBit"),
    ] {
    let (result, report) = @moonprose.fix_prose_with_coverage(source)
    assert_eq(result, expected)
    assert_eq(report.prose_blocks, 1)
    assert_eq(@moonprose.fix_prose(result), result)
    assert_true(@moonprose.check_prose(result).is_empty())
  }
}

///|
test "compound boundaries stay stable across adjacent terms and repeated fixes" {
  for name in ["a/b", "github_api", "github-cli", "github.com", "v1.0.2"] {
    for han in ["用", "𠮷", "〇"] {
      let source = "📝\{han}\{name}与github发布3份。"
      let expected = "📝\{han} \{name} 与 GitHub 发布 3 份。"
      assert_eq(@moonprose.fix_prose(source), expected)
      assert_eq(@moonprose.fix_prose(expected), expected)
      assert_eq(@moonprose.check_terminology(source).length(), 1)
      assert_eq(@moonprose.check_spacing(source).length(), 6)
    }
  }
}

///|
test "names and punctuation alone cannot satisfy strict coverage" {
  for
    source in [
      "。", "！？……", "中文github_id。", "docs/第2章/说明.md。",
    ] {
    let report = @moonprose.check_prose_with_coverage(source)
    assert_eq(report.prose_blocks, 0)
    assert_true(report.diagnostics.is_empty())
    assert_true(report.skipped_reason is Some(_))
  }
  let source = "正常。\r\n\r\ndocs/第2章/示例github文件.md。\r\n\r\n调用github_api接口"
  let excluded = @moonprose.check_prose_with_coverage(source, allowed_lines=[3])
  assert_eq(
    excluded.skipped_reason,
    Some("no supported letters or digits outside protected names"),
  )
  let (fixed, report) = @moonprose.fix_prose_with_coverage(source, allowed_lines=[
    3, 5,
  ])
  assert_eq(report.prose_blocks, 1)
  assert_eq(report.diagnostics.map(d => (d.line, d.column)), [(5, 3), (5, 13)])
  assert_eq(
    fixed, "正常。\r\n\r\ndocs/第2章/示例github文件.md。\r\n\r\n调用 github_api 接口",
  )
}

///|
test "plain mixed-script paths and identifiers stay intact beside editable prose" {
  for
    name in [
      "docs/第2章/说明.md", "docs/第2章/示例github文件.md", "./第2章/𠮷github.md",
      "第2章.md", "github中文.example.org", "字段github_id", "目录/第3版/说明",
      "docs/第2章/示例github文件.md:23", "用户github-api", "详见docs/第2章/示例github文件.md",
      "src/𠮷github/说明2.md", "user2编号",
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

///|
test "punctuation inside paths is not editable prose" {
  for
    name in [
      "src/readme(第3版).md", "docs/(github)/readme.md", "docs/中文（github）.md",
      "docs/a,github,doc.md", "src/(第2版)/github.md", "readme(第3版).md", "docs/示例(github).md",
      "github(第3版).md", "docs/(github)", "src/readme(第3版)", "docs/a,github,doc",
      "docs/𠮷(第2版).md", "docs/a(第2版)/b(第3版).md",
    ] {
    let source = "用github读 " + name + "，再用moonbit发3份。"
    let expected = "用 GitHub 读 " + name + "，再用 MoonBit 发 3 份。"
    assert_eq(@moonprose.fix_prose(source), expected)
    assert_eq(@moonprose.fix_prose(expected), expected)
    assert_true(@moonprose.check_prose(name).is_empty())
    assert_eq(@moonprose.prose_diff(name), "")
    assert_eq(@moonprose.fix_spacing(name), name)
  }
}

///|
test "line filtering keeps the exact spelling of a new path" {
  let text = "历史github文\r\n\r\n路径参考 src/readme(第3版).md 。\r\n"
  let (fixed, report) = @moonprose.fix_prose_with_coverage(text, allowed_lines=[
    3,
  ])
  assert_eq(fixed, text)
  assert_true(report.prose_blocks > 0)
  assert_true(report.diagnostics.is_empty())
}

///|
test "non-ASCII domain labels and scope operators stay intact" {
  for
    name in [
      "github.中国", "github.рф", "github.テスト", "github.한국", "github.中文.中国",
      "github.测试2", "github::actions", "github::moonbit", "foo::github::javascript",
    ] {
    let source = "请查看 " + name + "，再用github发布。"
    assert_eq(
      @moonprose.fix_prose(source),
      "请查看 " + name + "，再用 GitHub 发布。",
    )
    assert_true(@moonprose.check_prose(name).is_empty())
  }
}

///|
test "nearby punctuation and plain compounds do not silence other checks" {
  for
    (input, expected) in [
      ("使用a/b示例（第2版）", "使用 a/b 示例（第 2 版）"),
      (
        "用github发布（使用a/b示例）", "用 GitHub 发布（使用 a/b 示例）",
      ),
      ("说明（第3版）请用github", "说明（第 3 版）请用 GitHub"),
      ("3.用github发布", "3.用 GitHub 发布"),
      ("用github,再用moonbit", "用 GitHub,再用 MoonBit"),
      ("用github::actions发布3份", "用 github::actions 发布 3 份"),
      (
        "打开node.js文档（第2版）", "打开 node.js 文档（第 2 版）",
      ),
      (
        "查看 src/readme(第3版).md,用github发布", "查看 src/readme(第3版).md,用 GitHub 发布",
      ),
      (
        "用github发布（见docs/(github)/readme.md）", "用 GitHub 发布（见docs/(github)/readme.md）",
      ),
    ] {
    let fixed = @moonprose.fix_prose(input)
    assert_eq(fixed, expected)
    assert_eq(@moonprose.fix_prose(fixed), fixed)
  }
}

///|
test "Chinese punctuation inside a pathname is literal" {
  for
    path in [
      "docs/资料【第2版】.md", "docs/中文（第3版）", "docs/中文（github）",
      "docs/更新（第3版，github）.md", "./docs/第1章;github;版本.md",
    ] {
    let s = "用github读 " + path + "，另用moonbit写3篇。"
    assert_eq(
      @moonprose.fix_prose(s),
      "用 GitHub 读 " + path + "，另用 MoonBit 写 3 篇。",
    )
    assert_eq(@moonprose.prose_diff(path), "")
  }
}

///|
test "an explanation after a complete filename remains editable" {
  assert_eq(
    @moonprose.fix_prose("打开node.js文档，github(第2版).md"),
    "打开 node.js 文档，github(第2版).md",
  )
  for
    name in ["docs/README.md", "docs/说明(第2版).md", "docs/a(第3版).md"] {
    let source = "请参阅 " + name + "（用github发3份）。"
    let expected = "请参阅 " + name + "（用 GitHub 发 3 份）。"
    assert_eq(@moonprose.fix_prose(source), expected)
    assert_eq(@moonprose.fix_prose(expected), expected)
    assert_eq(
      @moonprose.fix_prose(name + ",用github发3份,打开node.js文档"),
      name + ",用 GitHub 发 3 份,打开 node.js 文档",
    )
  }
}

///|
test "HTML literal regions persist across Markdown paragraph boundaries" {
  for
    (open, close) in [
      ("<pre><code>", "</code></pre>"),
      ("<PRE class='a'>", "</PRE>"),
      ("<script>", "</script>"),
      ("<style>", "</style>"),
      ("<textarea>", "</textarea>"),
      ("<!--", "-->"),
    ] {
    let block = "<details>\n" +
      open +
      "\n\n用github写3篇\n\n" +
      close +
      "\n</details>"
    let s = block + "\n\n用github发布"
    assert_eq(@moonprose.fix_prose(s), block + "\n\n用 GitHub 发布")
    assert_true(@moonprose.check_prose_with(s, allowed_lines=[4]).is_empty())
  }
  assert_eq(
    @moonprose.fix_prose("```html\n<pre>\n```\n\n用github"),
    "```html\n<pre>\n```\n\n用 GitHub",
  )
}

///|
test "TOML multiline strings can contain a delimiter on its own line" {
  for quote in ["\"\"\"", "'''"] {
    let header = "+++\r\n# comment " +
      quote +
      "\r\nkey = " +
      quote +
      "\r\n+++\r\n\r\n用github写3篇\r\n\r\n" +
      quote +
      "\r\n+++\r\n"
    assert_eq(
      @moonprose.fix_prose(header + "正文github"),
      header + "正文 GitHub",
    )
  }
}

///|
test "each path in a list remains literal and the following prose is checked" {
  let paths = [
    "docs/资料【第2版】.md", "docs/示例(第3版).md", "src/更新（github）.txt",
    "docs/中文（第3版）", "docs/README.md", "docs/中文(第2版)/说明.md",
    "docs/更新（第3版，github）.md", "docs/第2章/说明.md",
  ]
  for x in paths {
    for y in paths {
      for separator in [",", "，", "、", ";", "；", " 和 ", " / "] {
        let prefix = "参阅 " + x + separator + y + "，"
        assert_eq(
          @moonprose.fix_prose(prefix + "用github发3份。"),
          prefix + "用 GitHub 发 3 份。",
        )
      }
    }
  }
}

///|
test "path lists keep internal separators and do not hide ordinary explanations" {
  let prefix = "docs/a,github,doc.md;src/(github)/b.md,docs/更新（第3版，github）.md"
  let s = prefix + "（用github发3份）"
  let expected = prefix + "（用 GitHub 发 3 份）"
  assert_eq(@moonprose.fix_prose(s), expected)
  assert_eq(@moonprose.fix_prose(expected), expected)
}

///|
test "nested code and spaced closing tags resume checking after the block" {
  for tag in ["pre", "code", "textarea", "style", "script"] {
    for space in ["", " ", "\t", "  \t"] {
      let block = "<section>\n<" +
        tag +
        ">\n\n内部github写2篇\n\n</" +
        tag +
        space +
        ">\n</section>\n\n"
      let source = block + "用github发3份。"
      assert_eq(@moonprose.fix_prose(source), block + "用 GitHub 发 3 份。")
      assert_true(
        @moonprose.check_prose_with(source, allowed_lines=[4]).is_empty(),
      )
      assert_eq(
        @moonprose.check_prose_with(source, allowed_lines=[9]).length(),
        5,
      )
    }
  }
}

///|
test "quoted tag-like attributes do not hide prose or close literal HTML" {
  for
    attr in [
      "title=\"<pre>\"", "title='<script>'", "data-example=\"<!--\"", "title='a > <code>'",
    ] {
    let block = "<div " + attr + ">\n</div>\n\n"
    assert_eq(@moonprose.fix_prose(block + "用github"), block + "用 GitHub")
  }
  let block = "<section>\n<pre><span title='</pre>'>\n\n内部github\n\n</span></pre>\n</section>\n\n"
  assert_eq(@moonprose.fix_prose(block + "用github"), block + "用 GitHub")
}
