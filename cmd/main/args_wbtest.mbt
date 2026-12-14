///|
test "Git additions use LF coordinates even after standalone CR" {
  let source = "前言。\r\r历史github。\n\n新增moonbit。\r\n\n末尾"
  assert_eq(
    logical_diff_lines(source, [(2, ""), (3, "新增moonbit。"), (5, "末尾")]),
    Ok([4, 5, 7]),
  )
  assert_eq(logical_diff_lines(source, []), Ok([]))
  assert_true(logical_diff_lines(source, [(1, "")]) is Err(_))
  assert_true(
    logical_diff_lines(source, [(3, "新增moonbit。"), (6, "")]) is Err(_),
  )
  assert_true(logical_diff_lines("", [(1, "")]) is Err(_))
  assert_true(logical_diff_lines("a\n", [(2, "")]) is Err(_))
  assert_eq(
    logical_diff_lines("a\r\nb\nc\r", [(1, "a"), (2, "b"), (3, "c")]),
    Ok([1, 2, 3]),
  )
}

///|
test "diff additions match current lines exactly before selection" {
  let patch = "--- a/x.md\n+++ b/x.md\n@@ -1 +1,3 @@\n-old\n+\u{FEFF}𠮷github  \n+\n+++ body\n\\ No newline at end of file\n"
  guard @diff.additions(patch, "x.md", strict=true) is Ok(added) else {
    fail("valid patch")
  }
  assert_eq(
    logical_diff_lines("\u{FEFF}𠮷github  \r\n\n++ body", added),
    Ok([1, 2, 3]),
  )
  for
    source in [
      "\u{FEFF}𠮷github  \n \n++ body", "\u{FEFF}𠮷github\n\n++ body", "𠮷github  \n\n++ body",
      "\u{FEFF}𠮷github  \n\n++ changed",
    ] {
    assert_true(logical_diff_lines(source, added) is Err(_))
  }
}

///|
test "conflicting additions cannot hide a stale line" {
  let patch = "+++ b/x.md\n@@ -0,0 +1 @@\n+old\n@@ -0,0 +1 @@\n+new\n"
  assert_true(
    @diff.additions(patch, "x.md", strict=true, check_conflicts=true) is Err(_),
  )
}

///|
test "valid command combinations preserve filters and output paths" {
  guard parse_args([
      "moonprose", "check", "--headings", "原文.md", "--dict", "词典.txt", "--lines",
      "3,1-2", "--format", "json",
    ])
    is Ok(
      (
        Check(Json, require_prose=false),
        "原文.md",
        Lines(lines),
        Some("词典.txt"),
        true,
      ),
    ) else {
    fail("Expected a JSON check with heading, dictionary and line options")
  }
  assert_eq(lines, [1, 2, 3])
  assert_true(
    parse_args(["moonprose", "check", "doc.md"])
    is Ok((Check(Text, require_prose=false), "doc.md", All, None, false)),
  )
  assert_true(
    parse_args(["moonprose", "diff", "--dict", "team.txt", "doc.md"])
    is Ok((Diff, "doc.md", All, Some("team.txt"), false)),
  )
  assert_true(
    parse_args([
      "moonprose", "fix", "doc.md", "new.md", "--changed-from", "pr.diff",
    ])
    is Ok(
      (
        Fix("new.md", require_prose=false),
        "doc.md",
        ChangedFrom("pr.diff", require_target=false),
        None,
        false,
      ),
    ),
  )
  assert_true(
    parse_args([
      "moonprose", "check", "doc.md", "--require-target", "--changed-from", "pr.diff",
      "--require-prose",
    ])
    is Ok(
      (
        Check(Text, require_prose=true),
        "doc.md",
        ChangedFrom("pr.diff", require_target=true),
        None,
        false,
      ),
    ),
  )
}

///|
test "strict export accepts a dictionary and rejects duplicate flags" {
  assert_true(
    parse_args([
      "moonprose", "fix", "--require-prose", "a.md", "b.md", "--dict", "team.txt",
    ])
    is Ok(
      (Fix("b.md", require_prose=true), "a.md", All, Some("team.txt"), false),
    ),
  )
  assert_true(
    parse_args([
      "moonprose", "fix", "a.md", "b.md", "--require-prose", "--require-prose",
    ])
    is Err("Use at most one --require-prose"),
  )
}

///|
test "argument matrix rejects incompatible, duplicate, missing and extra arguments" {
  let cases = [
    ([], "Missing command"),
    (
      ["check", "doc.md", "--format", "text", "--json"],
      "Use at most one of --format and --json",
    ),
    (
      ["check", "doc.md", "--json", "--format", "text"],
      "Use at most one of --format and --json",
    ),
    (
      ["check", "doc.md", "--lines", "1", "--changed-from", "pr.diff"],
      "Use at most one of --lines and --changed-from",
    ),
    (
      ["check", "doc.md", "--changed-from", "pr.diff", "--lines", "1"],
      "Use at most one of --lines and --changed-from",
    ),
    (
      ["fix", "doc.md", "new.md", "--headings"],
      "--headings is only available for check",
    ),
    (["diff", "doc.md", "--json"], "--json is only available for check"),
    (
      ["diff", "doc.md", "--require-prose"],
      "--require-prose is only available for check and fix",
    ),
    (
      ["check", "doc.md", "--require-prose", "--require-prose"],
      "Use at most one --require-prose",
    ),
    (
      ["check", "doc.md", "--headings", "--headings"],
      "Use at most one --headings",
    ),
    (
      ["check", "doc.md", "--dict", "a.txt", "--dict", "b.txt"],
      "Use at most one --dict",
    ),
    (["check", "doc.md", "--dict", "--json"], "Missing value for --dict"),
    (["check", "doc.md", "--dict", ""], "Missing value for --dict"),
    (["check", "doc.md", "--format"], "Missing value for --format"),
    (["check", "doc.md", "--lines"], "Missing value for --lines"),
    (["check", "doc.md", "--changed-from"], "Missing value for --changed-from"),
    (
      ["check", "doc.md", "--require-target"],
      "--require-target requires --changed-from",
    ),
    (
      ["check", "doc.md", "--require-target", "--lines", "1"],
      "--require-target requires --changed-from",
    ),
    (
      [
        "check", "doc.md", "--changed-from", "diff", "--require-target", "--require-target",
      ],
      "Use at most one --require-target",
    ),
    (["check", "doc.md", "--typo"], "Unknown option: --typo"),
    (["fix", "doc.md"], "Invalid command or number of paths"),
    (["check", "doc.md", "extra.md"], "Invalid command or number of paths"),
  ]
  for item in cases {
    let (args, expected) = item
    match parse_args(["moonprose"] + args) {
      Err(actual) => assert_eq(actual, expected)
      Ok(_) => fail("Expected usage error: \{expected}")
    }
  }
}
