///|
test "clean JSON report has an empty issues array" {
  assert_eq(
    @moonprose.format_diagnostics_json("docs/入门.md", []),
    (
      #|{"file":"docs/入门.md","status":"clean","issue_count":0,"issues":[]}
    ),
  )
}

///|
test "JSON reports mixed rules in diagnostic order with numeric coordinates" {
  let issues = @moonprose.check_prose("用github。")
  let report = @moonprose.format_diagnostics_json("guide.md", issues)
  assert_eq(
    report,
    (
      #|{"file":"guide.md","status":"issues","issue_count":2,"issues":[{"rule":"cjk-spacing","line":1,"column":2,"start":1,"end":1,"message":"missing CJK spacing","replacement":" "},{"rule":"terminology","line":1,"column":2,"start":1,"end":7,"message":"use GitHub","replacement":"GitHub"}]}
    ),
  )
}

///|
test "JSON escapes paths and every control character while preserving Unicode" {
  let path = "W:\\文档\\\"中文📝\".md"
  let controls = "\u{0}\u{1}\u{2}\u{3}\u{4}\u{5}\u{6}\u{7}\b\t\n\u{b}\u{c}\r\u{e}\u{f}\u{10}\u{11}\u{12}\u{13}\u{14}\u{15}\u{16}\u{17}\u{18}\u{19}\u{1a}\u{1b}\u{1c}\u{1d}\u{1e}\u{1f}"
  let issue : @moonprose.Diagnostic = {
    rule: "术语\"\\",
    line: 2,
    column: 9,
    start: 10,
    end: 12,
    message: "提示\"\\" + controls,
    replacement: "替换📝\"\\\n",
  }
  let report = @moonprose.format_diagnostics_json(path, [issue])
  assert_eq(
    report,
    (
      #|{"file":"W:\\文档\\\"中文📝\".md","status":"issues","issue_count":1,"issues":[{"rule":"术语\"\\","line":2,"column":9,"start":10,"end":12,"message":"提示\"\\\u0000\u0001\u0002\u0003\u0004\u0005\u0006\u0007\b\t\n\u000b\f\r\u000e\u000f\u0010\u0011\u0012\u0013\u0014\u0015\u0016\u0017\u0018\u0019\u001a\u001b\u001c\u001d\u001e\u001f","replacement":"替换📝\"\\\n"}]}
    ),
  )
}

///|
/// The two-argument form keeps the 0.1.0 shape; supplying coverage adds the
/// same fields the CLI emits, so both producers stay in sync.
test "coverage fields are included independently when supplied" {
  assert_eq(
    @moonprose.format_diagnostics_json(
      "a.md",
      [],
      skipped_reason="no selected lines",
    ),
    (
      #|{"file":"a.md","status":"clean","issue_count":0,"issues":[],"skipped_reason":"no selected lines"}
    ),
  )
  assert_eq(
    @moonprose.format_diagnostics_json("a.md", [], prose_blocks=3),
    (
      #|{"file":"a.md","status":"clean","issue_count":0,"issues":[],"prose_blocks":3}
    ),
  )
  assert_eq(
    @moonprose.format_diagnostics_json(
      "a.md",
      [],
      prose_blocks=0,
      skipped_reason="unclosed frontmatter",
    ),
    (
      #|{"file":"a.md","status":"clean","issue_count":0,"issues":[],"prose_blocks":0,"skipped_reason":"unclosed frontmatter"}
    ),
  )
  assert_eq(
    @moonprose.format_diagnostics_json("a.md", []),
    (
      #|{"file":"a.md","status":"clean","issue_count":0,"issues":[]}
    ),
  )
}
