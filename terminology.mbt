///|
pub(all) struct TermIssue {
  start : Int32
  end : Int32
  line : Int32
  column : Int32
  expected : String
}

///|
fn term_boundary(c : Int32) -> Bool {
  han(c) ||
  c == 32 ||
  c == 9 ||
  c == 40 ||
  c == 41 ||
  c == 44 ||
  c == 33 ||
  c == 59 ||
  c == 63 ||
  c == 0x3001 ||
  c == 0x3002 ||
  c == 0xFF0C ||
  c == 0xFF01 ||
  c == 0xFF1F ||
  c == 0xFF08 ||
  c == 0xFF09 ||
  c == 0xFF1A ||
  c == 0xFF1B
}

///|
/// Whether the character at `at` ends the current token. A `.` or `:` followed
/// by an ASCII letter or digit joins a domain or identifier, so `github.com`
/// and `github:8080` stay whole tokens; anywhere else it ends a term, so
/// `用github.` and `备注github:` are checked. Quotes never belong to a term,
/// so the quoted `"github"` is checked as well.
fn term_separator(
  source : String,
  ch : Char,
  at : Int32,
  limit : Int32,
) -> Bool {
  let c = ch.to_int()
  if c == 34 || c == 39 {
    return true
  }
  if term_boundary(c) {
    return true
  }
  // Both colons belong to a namespace operator, including the last one
  // before another term. A single sentence colon still ends a word.
  if ch == ':' &&
    (
      (at > 0 && source.code_unit_at(at - 1) == ':') ||
      (at + 1 < limit && source.code_unit_at(at + 1) == ':')
    ) {
    return false
  }
  if c == 46 || c == 58 {
    if at + 1 >= limit {
      return true
    }
    return !latin_or_digit(source.code_unit_at(at + 1).to_int())
  }
  false
}

///|
pub struct TermDictionary {
  terms : Map[String, String]
}

///|
/// Parse one preferred ASCII spelling per line. Empty and comment lines are ignored.
pub fn TermDictionary::parse(text : String) -> Result[TermDictionary, String] {
  let terms : Map[String, String] = Map([])
  let mut number = 0
  let mut start = if text.has_prefix("\u{FEFF}") { 1 } else { 0 }
  while start < text.length() {
    let (end, next) = line_bounds(text, start)
    let term = text[start:end].trim(chars=" \t").to_owned()
    start = next
    number = number + 1
    if term.is_empty() || term.has_prefix("#") {
      continue
    }
    for i in 0..<term.length() {
      let c = term.code_unit_at(i).to_int()
      let letter = (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
      let digit = c >= 48 && c <= 57
      if !letter && !(i > 0 && digit) {
        return Err(
          "Line \{number}: expected a term with ASCII letters and digits, starting with a letter",
        )
      }
    }
    let key = term.to_lower()
    if terms.contains(key) {
      return Err("Line \{number}: duplicate dictionary term '\{term}'")
    }
    terms.set(key, term)
  }
  Ok({ terms, })
}

///|
fn preferred_term(token : String, dictionary : TermDictionary?) -> String? {
  for i in 0..<token.length() {
    if token.code_unit_at(i).to_int() >= 128 {
      return None
    }
  }
  let key = token.to_lower()
  if dictionary is Some(dict) && dict.terms.get(key) is Some(preferred) {
    return Some(preferred)
  }
  match key {
    "github" => Some("GitHub")
    "moonbit" => Some("MoonBit")
    "javascript" => Some("JavaScript")
    "typescript" => Some("TypeScript")
    "macos" => Some("macOS")
    _ => None
  }
}

///|
/// Treat filenames, domains, paths and compound identifiers as whole tokens.
pub fn check_terminology(source : String) -> Array[TermIssue] {
  terminology_in_ranges(source, prose_ranges(source))
}

///|
fn terminology_in_ranges(
  source : String,
  ranges : Array[ProseRange],
  dictionary? : TermDictionary,
) -> Array[TermIssue] {
  let found : Array[TermIssue] = []
  let position = SourcePosition::new(source)
  for range in ranges {
    let mut i = range.start
    while i < range.end {
      let first = source.get_char(i).unwrap_or('\u{FFFD}')
      if term_separator(source, first, i, range.end) {
        i = i + first.utf16_len()
        continue
      }
      let start = i
      i = i + first.utf16_len()
      while i < range.end {
        let ch = source.get_char(i).unwrap_or('\u{FFFD}')
        if term_separator(source, ch, i, range.end) {
          break
        }
        i = i + ch.utf16_len()
      }
      let token = source[start:i].to_owned()
      // All supported spellings are ASCII and have the same length as their corrections.
      let expected = match preferred_term(token, dictionary) {
        Some(expected) if expected != token &&
          expected.length() == token.length() => expected
        _ => continue
      }
      let (line, column) = position.at(start)
      found.push({ start, end: i, line, column, expected, })
    }
  }
  found
}
