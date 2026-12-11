///|
/// Half-open UTF-16 offsets into the original input, not the rendered Markdown.
pub(all) struct ProseRange {
  start : Int32
  end : Int32
}

///|
/// Returns the content end and the next line start for LF, CRLF or CR.
fn line_bounds(source : String, start : Int32) -> (Int32, Int32) {
  let mut end = start
  while end < source.length() {
    match source.code_unit_at(end) {
      '\n' => return (end, end + 1)
      '\r' => {
        let next = end + 1
        if next < source.length() && source.code_unit_at(next) == '\n' {
          return (end, next + 1)
        }
        return (end, next)
      }
      _ => end = end + 1
    }
  }
  (end, end)
}

///|
fn markdown_start(source : String) -> Int32? {
  let start = if source.has_prefix("\u{FEFF}") { 1 } else { 0 }
  let (end, next) = line_bounds(source, start)
  let first = source[start:end].trim_end(chars=" \t").to_owned()
  // Only a bare `---` or `+++` line can open frontmatter. A longer run such as
  // `------` is a thematic break and `---foo` is plain text; treating either as
  // frontmatter would silently disable every check in the document.
  if first != "---" && first != "+++" {
    return Some(start)
  }
  let mut line = next
  while line < source.length() {
    let (end, next) = line_bounds(source, line)
    if source[line:end].trim_end(chars=" \t").to_owned() == first {
      return Some(next)
    }
    line = next
  }
  None
}

///|
/// Returns conservative top-level prose ranges. Uncertain syntax stays read-only.
pub fn prose_ranges(source : String) -> Array[ProseRange] {
  prose_ranges_for_check(source, false)
}

///|
fn prose_ranges_for_check(
  source : String,
  headings : Bool,
) -> Array[ProseRange] {
  let ranges : Array[ProseRange] = []
  // The Markdown parser only recognizes a subset of YAML frontmatter.
  guard markdown_start(source) is Some(start) else { return ranges }
  let body = source[start:].to_owned()
  let parsed = @markdown.parse(body, wikilinks=true).document
  for block in parsed.children {
    let (children, block_span, heading_level) = match block {
      @markdown.Paragraph(children~, span~, ..) => (children, span, 0)
      @markdown.Heading(children~, span~, level~, style=Atx, ..) if headings =>
        (children, span, level)
      _ => continue
    }
    if block_span.from < 0 ||
      block_span.to > body.length() ||
      block_span.from >= block_span.to {
      continue
    }
    // Paragraph spans start after the indentation in the parser's CST.
    if block_span.from > 0 &&
      body.code_unit_at(block_span.from - 1) != '\n' &&
      body.code_unit_at(block_span.from - 1) != '\r' {
      continue
    }
    let raw = body[block_span.from:block_span.to]
      .trim_end(chars="\r\n")
      .to_owned()
    if raw.contains("\n") || raw.contains("\r") {
      continue
    }
    // Leave ambiguous inline math, HTML, escapes and standalone pipe rows intact.
    if raw.contains("$") ||
      raw.contains("<") ||
      raw.contains("\\") ||
      raw.contains("|") {
      continue
    }
    let content_start = if heading_level > 0 {
      // Headings opt in only when the parser found a single direct text token.
      guard children is [@markdown.Text(..)] && heading_level < raw.length() else {
        continue
      }
      let marker = String::make(heading_level, '#')
      guard raw.has_prefix(marker) else { continue }
      let mut at = heading_level
      while at < raw.length() &&
            (raw.code_unit_at(at) == ' ' || raw.code_unit_at(at) == '\t') {
        at = at + 1
      }
      guard at > heading_level else { continue }
      at
    } else {
      0
    }
    let inline = raw[content_start:]
    for child in children {
      match child {
        @markdown.Text(content~, span~) =>
          if span.from >= 0 &&
            span.to <= inline.length() &&
            span.from < span.to &&
            inline[span.from:span.to].to_owned() == content &&
            !content.contains("://") &&
            !content.contains("www.") &&
            !content.contains("@") &&
            !content.contains("[") &&
            !content.contains("]") &&
            !content.contains("`") {
            ranges.push({
              start: start + block_span.from + content_start + span.from,
              end: start + block_span.from + content_start + span.to,
            })
          }
        _ => ()
      }
    }
  }
  ranges
}
