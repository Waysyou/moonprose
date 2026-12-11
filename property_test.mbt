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
  self.state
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
/// Fragments that reach every branch of the scanner and both rules: protected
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
fn count_char(text : String, expected : Char) -> Int32 {
  let mut total = 0
  for ch in text {
    if ch == expected {
      total = total + 1
    }
  }
  total
}

///|
test "fix is idempotent and keeps the line structure on random Markdown" {
  let random = Lcg::new(20261211)
  for round in 0..<300 {
    let source = random_source(random)
    let fixed = @moonprose.fix_prose(source)
    if @moonprose.fix_prose(fixed) != fixed {
      fail(
        "fix is not idempotent at round \{round}: source=\{Repr(source)} fixed=\{Repr(fixed)} twice=\{Repr(@moonprose.fix_prose(fixed))}",
      )
    }
    // An insertion adds one UTF-16 unit, a casing fix never changes the length.
    let spacing = @moonprose.check_prose(source)
      .filter(issue => issue.rule == "cjk-spacing")
      .length()
    let delta = fixed.length() - source.length()
    if delta != spacing {
      fail(
        "length model broken at round \{round}: delta=\{delta} spacing=\{spacing} source=\{Repr(source)}",
      )
    }
    if count_char(fixed, '\n') != count_char(source, '\n') ||
      count_char(fixed, '\r') != count_char(source, '\r') {
      fail("line breaks changed at round \{round}: \{Repr(source)}")
    }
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
