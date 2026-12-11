///|
/// A deterministic LCG so a failing case reproduces from the round number,
/// with no seed file and no platform-dependent randomness.
priv struct Lcg {
  mut state : Int32
}

///|
fn Lcg::new(seed : Int32) -> Lcg {
  { state: seed & 0x7FFFFFFF, }
}

///|
fn Lcg::next(self : Lcg) -> Int32 {
  self.state = (self.state * 1103515245 + 12345) & 0x7FFFFFFF
  // The low bit alternates, which would bias modulo an even pool size.
  self.state >> 16
}

///|
fn Lcg::pick(self : Lcg, items : Array[String]) -> String {
  items[self.next() % items.length()]
}

///|
fn Lcg::upto(self : Lcg, limit : Int32) -> Int32 {
  self.next() % (limit + 1)
}

///|
/// Fragments that exercise scanner boundaries and both rules: protected
/// inline syntax, frontmatter delimiters, all three line endings, BMP and
/// supplementary Han, ASCII terms and near misses, emoji, fullwidth punctuation.
fn fragment_pool() -> Array[String] {
  [
    "中", "文", "字", "〇", "々", "𠮷", "😀", "a", "g", "9", "github", "moonbit",
    "GITHUB", "MoonBit", "OpenAI", " ", "  ", ".", ":", ",", "，", "。", "!", "?",
    "(", ")", "`", "*", "#", "-", ">", "|", "$", "<", "\\", "[", "]", "_", "\n",
    "\r\n", "\r", "---\n",
  ]
}

///|
fn random_source(random : Lcg) -> String {
  let pool = fragment_pool()
  let count = random.upto(14)
  let out = StringBuilder()
  let mut index = 0
  while index < count {
    out.write_string(random.pick(pool))
    index = index + 1
  }
  out.to_string()
}

///|
fn line_endings(text : String) -> Array[StringView] {
  let endings : Array[StringView] = []
  let mut i = 0
  while i < text.length() {
    let start = i
    let ch = text.code_unit_at(i)
    i += 1
    match ch {
      '\r' => {
        if i < text.length() && text.code_unit_at(i) == '\n' {
          i += 1
        }
        endings.push(text[start:i])
      }
      '\n' => endings.push(text[start:i])
      _ => ()
    }
  }
  endings
}

///|
test "fix is idempotent and keeps the line structure on random Markdown" {
  let random = Lcg::new(20261211)
  // Always exercise the supplementary Han regression before the random cases.
  let sources = ["𠮷github\r\n\r\n𠮷moonbit"]
  let han = ["中", "字", "〇", "々", "𠮷"]
  let terms = ["github", "moonbit", "javascript", "typescript", "macos"]
  let breaks = ["\n", "\r\n", "\r"]
  for round in 0..<300 {
    let source = random_source(random)
    // Keep half the cases unconstrained and give the other half editable prose.
    if round < 150 {
      sources.push(source)
    } else {
      let ending = random.pick(breaks)
      let paragraph = random.pick(han) + random.pick(terms) + random.pick(han)
      sources.push(paragraph + ending + ending + source)
    }
  }
  let mut changed_random_sources = 0
  for round, source in sources {
    let fixed = @moonprose.fix_prose(source)
    if round > 0 && fixed != source {
      changed_random_sources += 1
    }
    if @moonprose.fix_prose(fixed) != fixed {
      fail(
        "fix is not idempotent at round \{round}: source=\{Repr(source)} fixed=\{Repr(fixed)} twice=\{Repr(@moonprose.fix_prose(fixed))}",
      )
    }
    // An insertion adds one UTF-16 unit, a casing fix never changes the length.
    let diagnostics = @moonprose.check_prose(source)
    let spacing = diagnostics
      .filter(issue => issue.rule == "cjk-spacing")
      .length()
    let delta = fixed.length() - source.length()
    if delta != spacing {
      fail(
        "length model broken at round \{round}: delta=\{delta} spacing=\{spacing} source=\{Repr(source)}",
      )
    }
    if line_endings(fixed) != line_endings(source) {
      fail("line breaks changed at round \{round}: \{Repr(source)}")
    }
    let expected_lines : Array[Int32] = []
    for issue in diagnostics {
      if !expected_lines.contains(issue.line) {
        expected_lines.push(issue.line)
      }
    }
    let diff = @moonprose.prose_diff(source)
    match @moonprose.parse_unified_diff_added_lines_strict(diff, "after") {
      Ok(lines) if lines == expected_lines => ()
      actual =>
        fail(
          "diff line numbers differ from diagnostics at round \{round}: expected=\{Repr(expected_lines)} actual=\{Repr(actual)} source=\{Repr(source)}",
        )
    }
  }
  // Leave room for scanner changes while requiring regular exercise of the fixer.
  if changed_random_sources < 100 {
    fail(
      "generator produced fixes for only \{changed_random_sources} of 300 random sources",
    )
  }
}

///|
/// `apply_diagnostics` splices ranges in order and silently assumes they are
/// sorted, disjoint and inside the source. Random input is a cheap way to keep
/// that assumption honest.
test "diagnostics stay ordered, disjoint and inside the source" {
  let random = Lcg::new(424242)
  for round in 0..<300 {
    let source = random_source(random)
    let mut previous_end = 0
    for issue in @moonprose.check_prose(source) {
      if issue.start < previous_end ||
        issue.end < issue.start ||
        issue.end > source.length() {
        fail(
          "bad diagnostic at round \{round}: source=\{Repr(source)} start=\{issue.start} end=\{issue.end} previous_end=\{previous_end}",
        )
      }
      previous_end = issue.end
    }
  }
}
