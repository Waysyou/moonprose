///|
test "unified diagnostics use stable original offsets and replacements" {
  let issues = @moonprose.check_prose(
    "📝使用github开发\r\n\r\n末尾moonbit",
  )
  let positions = issues.map(issue => {
    (issue.start, issue.end, issue.line, issue.column)
  })
  assert_eq(positions, [
    (4, 4, 1, 5),
    (4, 10, 1, 5),
    (10, 10, 1, 11),
    (18, 18, 3, 3),
    (18, 25, 3, 3),
  ])
  assert_eq(issues.map(issue => issue.rule), [
    "cjk-spacing", "terminology", "cjk-spacing", "cjk-spacing", "terminology",
  ])
  assert_eq(issues.map(issue => issue.replacement), [
    " ", "GitHub", " ", " ", "MoonBit",
  ])
  assert_eq(issues[0].message, "missing CJK spacing")
  assert_eq(issues[1].message, "use GitHub")
}

///|
test "line filters keep the full Markdown context and untouched source slices" {
  let source = "\u{FEFF}使用github开发\r\n\r\n```md\r\n代码github\r\n```\r\n\r\n正文moonbit开发\n\n末尾github"
  let selected = [7, 4, 7, 999, 0]
  let expected = "\u{FEFF}使用github开发\r\n\r\n```md\r\n代码github\r\n```\r\n\r\n正文 MoonBit 开发\n\n末尾github"
  let issues = @moonprose.check_prose_with(source, allowed_lines=selected)
  assert_eq(issues.map(issue => (issue.line, issue.column)), [
    (7, 3),
    (7, 3),
    (7, 10),
  ])
  assert_eq(@moonprose.fix_prose_with(source, allowed_lines=selected), expected)
  assert_eq(
    @moonprose.fix_prose_with(expected, allowed_lines=selected),
    expected,
  )
  assert_eq(@moonprose.fix_prose_with(source, allowed_lines=[]), source)
  assert_true(
    @moonprose.check_prose_with(source, allowed_lines=[4, 5, 6, 999]).is_empty(),
  )
  assert_eq(@moonprose.prose_diff_with(source, allowed_lines=[]), "")
  assert_eq(
    @moonprose.prose_diff_with(source, allowed_lines=selected),
    "--- before\n+++ after\n@@ -7 +7 @@\n-正文moonbit开发\n+正文 MoonBit 开发\n",
  )
}
