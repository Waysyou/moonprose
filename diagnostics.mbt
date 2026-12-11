///|
/// A replacement at half-open UTF-16 offsets, with 1-based line and column.
pub(all) struct Diagnostic {
  rule : String
  line : Int32
  column : Int32
  start : Int32
  end : Int32
  message : String
  replacement : String
}

///|
pub fn check_prose(source : String) -> Array[Diagnostic] {
  check_prose_with(source)
}

///|
pub fn check_prose_with(
  source : String,
  dictionary? : TermDictionary,
  allowed_lines? : Array[Int32],
  headings~ : Bool = false,
) -> Array[Diagnostic] {
  if allowed_lines is Some(lines) && lines.is_empty() {
    return []
  }
  let ranges = prose_ranges_for_check(source, headings)
  let diagnostics : Array[Diagnostic] = []
  for issue in spacing_in_ranges(source, ranges) {
    diagnostics.push({
      rule: "cjk-spacing",
      line: issue.line,
      column: issue.column,
      start: issue.offset,
      end: issue.offset,
      message: "missing CJK spacing",
      replacement: " ",
    })
  }
  for issue in terminology_in_ranges(source, ranges, dictionary?) {
    diagnostics.push({
      rule: "terminology",
      line: issue.line,
      column: issue.column,
      start: issue.start,
      end: issue.end,
      message: "use \{issue.expected}",
      replacement: issue.expected,
    })
  }
  // Source offsets order lines and columns too. At the same offset the
  // stable sort keeps insertions before replacements that consume text.
  diagnostics.mut_view().stable_sort_by((a, b) => a.start.compare(b.start))
  match allowed_lines {
    Some(lines) => {
      let allowed = @set.Set(lines)
      diagnostics.filter(issue => allowed.contains(issue.line))
    }
    None => diagnostics
  }
}
