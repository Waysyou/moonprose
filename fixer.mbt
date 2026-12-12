///|
pub fn fix_prose(source : String) -> String {
  fix_prose_with(source)
}

///|
pub fn fix_prose_with(
  source : String,
  dictionary? : TermDictionary,
  allowed_lines? : Array[Int32],
) -> String {
  fix_prose_with_coverage(source, dictionary?, allowed_lines?).0
}

///|
/// Returns the edited text and the check that produced it. Diagnostic offsets
/// refer to the input. No eligible prose leaves the text unchanged.
pub fn fix_prose_with_coverage(
  source : String,
  dictionary? : TermDictionary,
  allowed_lines? : Array[Int32],
) -> (String, ProseCheck) {
  let report = check_prose_with_coverage(source, dictionary?, allowed_lines?)
  (apply_diagnostics(source, report.diagnostics), report)
}

///|
pub fn prose_diff_with(
  source : String,
  dictionary? : TermDictionary,
  allowed_lines? : Array[Int32],
) -> String {
  diff_sources(source, fix_prose_with(source, dictionary?, allowed_lines?))
}

///|
/// Produce a zero-context patch for a repository-relative path using Git's LF line numbering.
pub fn prose_diff_for_path(
  source : String,
  path : String,
  dictionary? : TermDictionary,
  allowed_lines? : Array[Int32],
) -> String {
  diff_sources(
    source,
    fix_prose_with(source, dictionary?, allowed_lines?),
    path~,
  )
}

///|
fn apply_diagnostics(
  source : String,
  diagnostics : Array[Diagnostic],
) -> String {
  if diagnostics.is_empty() {
    return source
  }
  let out = StringBuilder()
  let mut previous = 0
  for issue in diagnostics {
    out.write_string(source[previous:issue.start].to_owned())
    out.write_string(issue.replacement)
    previous = issue.end
  }
  out.write_string(source[previous:].to_owned())
  out.to_string()
}

///|
pub fn prose_diff(source : String) -> String {
  diff_sources(source, fix_prose(source))
}

///|
/// Apply just the verified ASCII-space insertions. Copy all other code units.
pub fn fix_spacing(source : String) -> String {
  let out = StringBuilder()
  let mut previous = 0
  for issue in check_spacing(source) {
    out.write_string(source[previous:issue.offset].to_owned())
    out.write_char(' ')
    previous = issue.offset
  }
  out.write_string(source[previous:].to_owned())
  out.to_string()
}

///|
fn diff_record(
  out : StringBuilder,
  prefix : Char,
  line : String,
  terminated : Bool,
) -> Unit {
  out.write_char(prefix)
  out.write_string(line)
  out.write_char('\n')
  if !terminated {
    out.write_string("\\ No newline at end of file\n")
  }
}

///|
/// Unified diff (zero context) for the spacing rule, which never adds new lines.
pub fn spacing_diff(source : String) -> String {
  diff_sources(source, fix_spacing(source))
}

///|
/// A line's content, whether it ended with a line break, and the next start.
/// The CR of a CRLF ending is kept so the hunk matches the file byte for byte;
/// a lone CR and a missing final break behave as before.
fn line_record(
  source : String,
  start : Int32,
  lf_only~ : Bool,
) -> (String, Bool, Int32) {
  if lf_only {
    return match source[start:].find("\n") {
      Some(offset) =>
        (source[start:start + offset].to_owned(), true, start + offset + 1)
      None => (source[start:].to_owned(), false, source.length())
    }
  }
  let (end, next) = line_bounds(source, start)
  let stop = if next == end + 2 { end + 1 } else { end }
  (source[start:stop].to_owned(), end != next, next)
}

///|
fn write_diff_path(out : StringBuilder, label : String, path : String) -> Unit {
  out.write_string(label)
  for ch in path {
    match ch {
      '"' => out.write_string("\\\"")
      '\\' => out.write_string("\\\\")
      ch if ch < ' ' || ch == '\u{7F}' => {
        out.write_char('\\')
        for place in [64, 8, 1] {
          out.write_char((48 + ch.to_int() / place % 8).to_byte().to_char())
        }
      }
      _ => out.write_char(ch)
    }
  }
  out.write_string("\"\n")
}

///|
fn diff_sources(source : String, fixed : String, path? : String) -> String {
  if fixed == source {
    return ""
  }
  let out = StringBuilder()
  match path {
    Some(path) => {
      write_diff_path(out, "--- \"a/", path)
      write_diff_path(out, "+++ \"b/", path)
    }
    None => out.write_string("--- before\n+++ after\n")
  }
  let lf_only = path is Some(_)
  let mut before = 0
  let mut after = 0
  let mut line = 1
  while before < source.length() {
    let (previous, terminated, before_next) = line_record(
      source,
      before,
      lf_only~,
    )
    let (current, _, after_next) = line_record(fixed, after, lf_only~)
    if previous != current {
      out.write_string("@@ -\{line} +\{line} @@\n")
      diff_record(out, '-', previous, terminated)
      diff_record(out, '+', current, terminated)
    }
    before = before_next
    after = after_next
    line = line + 1
  }
  out.to_string()
}
