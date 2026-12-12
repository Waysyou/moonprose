///|
test "line specs produce sorted unique numbers and accept inclusive ranges" {
  assert_eq(@moonprose.parse_line_spec("1,3-5,10"), Ok([1, 3, 4, 5, 10]))
  assert_eq(
    @moonprose.parse_line_spec(" 5, 3 - 5, 1, 4-6, 5 "),
    Ok([1, 3, 4, 5, 6]),
  )
  assert_eq(
    @moonprose.parse_line_spec("2147483647-2147483647"),
    Ok([2147483647]),
  )
}

///|
test "line specs reject empty items, zero, descending ranges and overflow" {
  for
    spec in [
      "", " ", ",", "1,", ",1", "1,,2", "0", "-1", "+2", "4-3", "2-", "2-3-4", "2x",
      "1\n", "2147483648", "1-2147483647",
    ] {
    guard @moonprose.parse_line_spec(spec) is Err(message) else {
      fail("Expected an error for '\{spec}'")
    }
    assert_true(!message.is_empty())
  }
}

///|
test "diff parser tracks new-side coordinates with renames, context and deletions" {
  let diff = [
    "diff --git a/other.md b/other.md", "--- a/other.md", "+++ b/other.md", "@@ -1 +1,2 @@",
    "-old", "+++ b/docs/topic.md", "+other addition", "@@ -8 +9 @@", "-old", "+more unrelated text",
    "diff --git a/docs/old.md b/docs/topic.md", "rename from docs/old.md", "rename to docs/topic.md",
    "--- a/docs/old.md", "+++ b/docs/topic.md", "@@ -2,4 +2,4 @@ heading", " before",
    "--- removed line starts with hyphens", "+replacement", "-removed", "+++ b/other.md",
    " after", "@@ -10 +9,0 @@", "-deleted", "@@ -20,0 +21,2 @@", "+added", "+unterminated",
    "\\ No newline at end of file",
  ].join("\r\n")
  assert_eq(
    @moonprose.parse_unified_diff_added_lines(diff, ".\\docs\\topic.md"),
    [3, 4, 21, 22],
  )
  assert_eq(
    @moonprose.parse_unified_diff_added_lines(diff, "W:\\repo\\docs\\topic.md"),
    [3, 4, 21, 22],
  )
  assert_eq(@moonprose.parse_unified_diff_added_lines(diff, "other.md"), [
    1, 2, 9,
  ])
  assert_eq(@moonprose.parse_unified_diff_added_lines(diff, "docs/old.md"), [])
  assert_eq(@moonprose.parse_unified_diff_added_lines(diff, "topic.md"), [])
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_strict(diff, "docs/topic.md"),
    Ok([3, 4, 21, 22]),
  )
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_strict(diff, "other.md"),
    Ok([1, 2, 9]),
  )
}

///|
test "diff parser handles Git-quoted UTF-8 names and ignores incomplete hunks" {
  let diff = "--- /dev/null\n+++ \"b/docs/\\344\\270\\255\\346\\226\\207 note.md\"\n@@ -0,0 +1,2 @@\n+one\n+two\n@@ -2 +3,2 @@\n-old\n+unfinished\n"
  assert_eq(
    @moonprose.parse_unified_diff_added_lines(diff, "./docs/中文 note.md"),
    [1, 2],
  )
  let only_deleted = "--- a/docs/readme.md\n+++ /dev/null\n@@ -1,2 +0,0 @@\n-one\n-two\n"
  assert_eq(
    @moonprose.parse_unified_diff_added_lines(only_deleted, "docs/readme.md"),
    [],
  )
}

///|
test "strict diff parser rejects an unfinished target hunk at EOF" {
  let diff = "+++ b/topic.md\n@@ -1 +1,2 @@\n-old\n+first"
  for ending in ["", "\n", "\r\n"] {
    guard @moonprose.parse_unified_diff_added_lines_strict(
        diff + ending,
        "topic.md",
      )
      is Err(message) else {
      fail("Expected a truncated hunk error")
    }
    assert_true(message.has_prefix("Truncated hunk"))
  }
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_strict(diff, "absent.md"),
    Ok([]),
  )
}

///|
test "strict diff parser rejects boundaries within a target hunk" {
  for
    (hunk, boundary) in [
      ("@@ -1 +1,2 @@", "diff --git a/other.md b/other.md"),
      ("@@ -1 +1,2 @@", "--- a/other.md"),
      ("@@ -1,2 +1 @@", "+++ b/other.md"),
      ("@@ -1 +1,2 @@", "@@ -4 +5 @@"),
    ] {
    let diff = "+++ b/topic.md\n\{hunk}\n-old\n+first\n\{boundary}\n"
    assert_eq(
      @moonprose.parse_unified_diff_added_lines_strict(diff, "topic.md"),
      Err("Invalid or interrupted hunk at diff line 5"),
    )
  }
}

///|
test "strict parsers reject surplus target lines and broken follow-up headers" {
  let prefix = "+++ b/topic.md\n@@ -1 +1 @@\n-old\n+new\n"
  for
    tail in [
      "+extra", "-extra", " context", "+", "-", " ", "@@bad@@", "@@", "\\ No newline at end of file\n+extra",
      "+++ stray", "--- stray",
    ] {
    let diff = prefix + tail + "\n"
    guard @moonprose.parse_unified_diff_added_lines_strict(diff, "topic.md")
      is Err(_) else {
      fail("Accepted surplus target text '\{tail}'")
    }
    guard @moonprose.parse_unified_diff_added_lines_for_target(diff, "topic.md")
      is Err(_) else {
      fail("Accepted surplus target text with required target '\{tail}'")
    }
    assert_eq(@moonprose.parse_unified_diff_added_lines(diff, "topic.md"), [1])
    assert_eq(
      @moonprose.parse_unified_diff_added_lines_strict(diff, "other.md"),
      Ok([]),
    )
  }
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_strict(
      "+++ b/topic.md\n@@bad@@\n", "topic.md",
    ),
    Err("Invalid hunk header at diff line 2"),
  )
}

///|
test "strict parser preserves valid hunk and file boundaries and mail footers" {
  let prefix = "+++ b/topic.md\r\n@@ -1 +1 @@ heading\r\n-old\r\n\\ No newline at end of file\r\n+new\r\n\\ No newline at end of file\r\n"
  for
    tail in [
      "", "-- \n2.47.0\n", "--- a/next.md\n+++ b/next.md\n@@ -1 +1 @@\n-old\n+new\n",
      "diff --git a/next.md b/next.md\n--- a/next.md\n+++ b/next.md\n@@bad@@\n",
    ] {
    assert_eq(
      @moonprose.parse_unified_diff_added_lines_for_target(
        prefix + tail,
        "topic.md",
      ),
      Ok([1]),
    )
  }
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_strict(
      prefix + "@@ -4 +4 @@\n--- old\n+++ new\n",
      "topic.md",
    ),
    Ok([1, 4]),
  )
}

///|
test "strict diff parser rejects an invalid target hunk header" {
  let diff = "+++ b/topic.md\n@@ -1 +bad @@\n-old\n+new\n"
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_strict(diff, "topic.md"),
    Err("Invalid hunk header at diff line 2"),
  )
}

///|
test "strict diff parser rejects an unexpected line in a target hunk" {
  let diff = "+++ b/topic.md\n@@ -1 +1,2 @@\n-old\n+first\nunprefixed text\n+second\n"
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_strict(diff, "topic.md"),
    Err("Invalid or interrupted hunk at diff line 5"),
  )
}

///|
test "strict diff parser accepts zero-context replacements, insertions and deletions" {
  let diff = "+++ b/topic.md\n@@ -1 +1 @@\n-old\n+new\n@@ -2,0 +3,2 @@\n+one\n+two\n@@ -4 +5,0 @@\n-removed\n"
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_strict(diff, "topic.md"),
    Ok([1, 3, 4]),
  )
}

///|
test "required target distinguishes no match from an in-file deletion" {
  let deletions = "diff --git a/docs/中文.md b/docs/中文.md\n--- a/docs/中文.md\n+++ b/docs/中文.md\n@@ -2 +1,0 @@\n-old\n"
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_for_target(
      deletions, "docs/中文.md",
    ),
    Ok([]),
  )
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_for_target(
      deletions, "docs/other.md",
    ),
    Err("No new-side file header matches target 'docs/other.md'"),
  )
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_for_target("", "docs/中文.md"),
    Err("No new-side file header matches target 'docs/中文.md'"),
  )
}

///|
test "required target retains normal path matching and malformed-hunk errors" {
  let patch = "--- a/docs/中文.md\r\n+++ b/docs/中文.md\r\n@@ -2 +2 @@\r\n-old\r\n+new\r\n"
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_for_target(
      patch, "W:\\repo\\docs\\中文.md",
    ),
    Ok([2]),
  )
  assert_eq(
    @moonprose.parse_unified_diff_added_lines_for_target(
      "+++ b/docs/中文.md\n", "docs/中文.md",
    ),
    Err("No complete hunk for target 'docs/中文.md'"),
  )
  let truncated = "+++ b/docs/中文.md\n@@ -2 +2,2 @@\n-old\n+new\n"
  guard @moonprose.parse_unified_diff_added_lines_for_target(
      truncated, "docs/中文.md",
    )
    is Err(message) else {
    fail("Expected truncated hunk error")
  }
  assert_true(message.has_prefix("Truncated hunk"))
}
