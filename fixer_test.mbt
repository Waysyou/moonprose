///|
test "fix keeps protected markup byte-for-byte and is idempotent" {
  let original = "📝用Github发布 `用Node20` [用Github](https://example.org/用Node20)\n\n```sh\n用Node20\n```\n"
  let expected = "📝用 Github 发布 `用Node20` [用Github](https://example.org/用Node20)\n\n```sh\n用Node20\n```\n"
  inspect(@moonprose.fix_spacing(original), content=expected)
  inspect(@moonprose.fix_spacing(expected), content=expected)
  inspect(@moonprose.spacing_diff(expected), content="")
}

///|
test "export coverage distinguishes skipped prose from already correct prose" {
  let source = "用github。\r\n\r\n- 用github。\r\n"
  let (skipped, empty) = @moonprose.fix_prose_with_coverage(source, allowed_lines=[
    3,
  ])
  assert_eq(skipped, source)
  assert_eq(empty.prose_blocks, 0)
  assert_true(empty.skipped_reason is Some(_))
  let (fixed, report) = @moonprose.fix_prose_with_coverage(source, allowed_lines=[
    1,
  ])
  assert_eq(fixed, "用 GitHub。\r\n\r\n- 用github。\r\n")
  assert_eq(report.prose_blocks, 1)
  assert_eq(report.diagnostics.length(), 2)
  let (unchanged, clean) = @moonprose.fix_prose_with_coverage(fixed)
  assert_eq(unchanged, fixed)
  assert_eq(clean.prose_blocks, 1)
  assert_true(clean.skipped_reason is None && clean.diagnostics.is_empty())
}

///|
test "combined fixes are idempotent across term boundaries and line endings" {
  let boundaries = ["", "中", "𠮷", "〇", "😀", " "]
  for left in boundaries {
    for right in boundaries {
      for token in ["github", "MOONBIT", "github.com", "github:8080", "github_"] {
        for ending in ["", "\n", "\r\n"] {
          let source = "手册\r\n\r\n\{left}\{token}\{right} `𠮷github`\{ending}"
          let fixed = @moonprose.fix_prose(source)
          assert_eq(@moonprose.fix_prose(fixed), fixed)
          assert_true(fixed.has_suffix(" `𠮷github`\{ending}"))
        }
      }
    }
  }
}

///|
test "unified diff is localized and marks an unterminated final line" {
  inspect(
    @moonprose.spacing_diff("用Node20"),
    content="--- before\n+++ after\n@@ -1 +1 @@\n-用Node20\n\\ No newline at end of file\n+用 Node20\n\\ No newline at end of file\n",
  )
}

///|
test "combined edits preserve mixed line endings and original UTF-16 positions" {
  let source = "安全\r\n\r\n📝使用github开发\r\n\r末尾moonbit"
  let fixed = "安全\r\n\r\n📝使用 GitHub 开发\r\n\r末尾 MoonBit"
  let terms = @moonprose.check_terminology(source)
  let spacing = @moonprose.check_spacing(source)
  assert_eq(terms.map(term => (term.start, term.end, term.line, term.column)), [
    (10, 16, 3, 5),
    (23, 30, 5, 3),
  ])
  assert_eq(spacing.map(hit => (hit.offset, hit.line, hit.column)), [
    (10, 3, 5),
    (16, 3, 11),
    (23, 5, 3),
  ])
  assert_eq(@moonprose.fix_prose(source), fixed)
  assert_eq(@moonprose.fix_prose(fixed), fixed)
  inspect(
    @moonprose.prose_diff(source),
    content="--- before\n+++ after\n@@ -3 +3 @@\n-📝使用github开发\r\n+📝使用 GitHub 开发\r\n@@ -5 +5 @@\n-末尾moonbit\n\\ No newline at end of file\n+末尾 MoonBit\n\\ No newline at end of file\n",
  )
}

///|
test "CRLF-terminated last line keeps its CR and needs no newline marker" {
  let source = "使用github开发\r\n"
  assert_eq(@moonprose.fix_prose(source), "使用 GitHub 开发\r\n")
  assert_eq(
    @moonprose.prose_diff(source),
    "--- before\n+++ after\n@@ -1 +1 @@\n-使用github开发\r\n+使用 GitHub 开发\r\n",
  )
}

///|
test "diff keeps the CR of a CRLF line so the hunk matches the file" {
  let source = "使用github开发\r\n\r\n末尾moonbit\r\n"
  assert_eq(
    @moonprose.prose_diff(source),
    "--- before\n+++ after\n@@ -1 +1 @@\n-使用github开发\r\n+使用 GitHub 开发\r\n@@ -3 +3 @@\n-末尾moonbit\r\n+末尾 MoonBit\r\n",
  )
  assert_eq(
    @moonprose.fix_prose(source),
    "使用 GitHub 开发\r\n\r\n末尾 MoonBit\r\n",
  )
}
