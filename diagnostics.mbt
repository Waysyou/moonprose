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
  check_prose_with_coverage(source, dictionary?, allowed_lines?, headings~).diagnostics
}

///|
/// Diagnostics and the number of selected text fragments containing rule input.
pub struct ProseCheck {
  diagnostics : Array[Diagnostic]
  prose_blocks : Int32
  skipped_reason : String?
}

///|
pub fn check_prose_with_coverage(
  source : String,
  dictionary? : TermDictionary,
  allowed_lines? : Array[Int32],
  headings~ : Bool = false,
) -> ProseCheck {
  if allowed_lines is Some(lines) && lines.is_empty() {
    return {
      diagnostics: [],
      prose_blocks: 0,
      skipped_reason: Some("no selected lines"),
    }
  }
  guard markdown_start(source) is Some(start) else {
    return {
      diagnostics: [],
      prose_blocks: 0,
      skipped_reason: Some("unclosed frontmatter"),
    }
  }
  let ranges = markdown_text_ranges(source, headings, start~).filter(range => {
    !source[range.start:range.end].trim().is_empty()
  })
  let ranges = match allowed_lines {
    Some(lines) => {
      let allowed = @set.Set(lines)
      let position = SourcePosition::new(source)
      ranges.filter(range => {
        let (line, _) = position.at(range.start)
        allowed.contains(line)
      })
    }
    None => ranges
  }
  if ranges.is_empty() {
    let reason = if allowed_lines is Some(_) {
      "no supported prose in the selected lines"
    } else {
      "no supported top-level single-line prose"
    }
    return { diagnostics: [], prose_blocks: 0, skipped_reason: Some(reason), }
  }
  let ranges = editable_ranges(source, ranges).filter(range => {
    for ch in source[range.start:range.end] {
      if han(ch.to_int()) || latin_or_digit(ch.to_int()) {
        return true
      }
    }
    false
  })
  if ranges.is_empty() {
    return {
      diagnostics: [],
      prose_blocks: 0,
      skipped_reason: Some(
        "no supported letters or digits outside protected names",
      ),
    }
  }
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
  { diagnostics, prose_blocks: ranges.length(), skipped_reason: None, }
}
