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
  guard markdown_start(source) is Some(start) else { return [] }
  editable_ranges(source, markdown_text_ranges(source, false, start~))
}

///|
fn markdown_text_ranges(
  source : String,
  headings : Bool,
  start~ : Int32,
) -> Array[ProseRange] {
  let ranges : Array[ProseRange] = []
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
            let base = start + block_span.from + content_start
            ranges.push({ start: base + span.from, end: base + span.to, })
          }
        _ => ()
      }
    }
  }
  ranges
}

///|
/// Keep offsets in the original UTF-16 source even after excluding a name.
fn editable_ranges(
  source : String,
  text : Array[ProseRange],
) -> Array[ProseRange] {
  let ranges = []
  for range in text {
    append_editable_text(source, range.start, range.end, ranges)
  }
  ranges
}

///|
fn append_editable_text(
  source : String,
  start : Int32,
  end : Int32,
  ranges : Array[ProseRange],
) -> Unit {
  let mut editable = start
  let mut token = start
  for i in start..<=end {
    let ch = if i < end { source.code_unit_at(i) } else { ' ' }
    match ch {
      ' '
      | '\t'
      | '　'
      | ','
      | '，'
      | '。'
      | '、'
      | '：'
      | '；'
      | ';'
      | '！'
      | '!'
      | '？'
      | '?'
      | '('
      | ')'
      | '（'
      | '）'
      | '"'
      | '\''
      | '“'
      | '”'
      | '‘'
      | '’'
      | '《'
      | '》'
      | '【'
      | '】' => {
        if mixed_name(source[token:i]) {
          if editable < token {
            ranges.push({ start: editable, end: token, })
          }
          editable = i
        }
        token = i + 1
      }
      _ => ()
    }
  }
  if editable < end {
    ranges.push({ start: editable, end, })
  }
}

///|
/// ASCII compounds stay whole under the term rules. Keep them in the spacing
/// scan when surrounded by Han, so both external edges remain visible.
/// Treat mixed identifiers and paths whose boundaries are ambiguous as opaque.
fn mixed_name(word : StringView) -> Bool {
  let mut has_han = false
  let mut has_ascii = false
  for ch in word {
    if han(ch.to_int()) {
      has_han = true
    } else if latin_or_digit(ch.to_int()) {
      has_ascii = true
    }
  }
  guard has_han && has_ascii else { return false }
  let mut run = 0
  let mut i = 0
  let mut left_han = false
  for ch in word {
    let right_han = han(ch.to_int())
    if !latin_or_digit(ch.to_int()) &&
      ch != '.' &&
      ch != '_' &&
      ch != '-' &&
      ch != '/' {
      if run < i && ambiguous_run(word[run:i], left_han, right_han, word[i:]) {
        return true
      }
      run = i + ch.utf16_len()
      left_han = right_han
    }
    i += ch.utf16_len()
  }
  run < i && ambiguous_run(word[run:i], left_han, false, word[i:])
}

///|
/// A separator inside an ASCII name does not by itself protect a full clause.
/// Preserve e.g. 字段github_id, github中文.example.org and user2编号.
fn ambiguous_run(
  part : StringView,
  left_han : Bool,
  right_han : Bool,
  tail : StringView,
) -> Bool {
  let name = part.strip_suffix(".").unwrap_or(part)
  if name.is_empty() {
    return false
  }
  let mut compound = false
  let mut version = true
  for i in 0..<name.length() {
    let ch = name[i]
    if ch >= '0' && ch <= '9' {
      continue
    }
    if ch != '.' && !(i == 0 && (ch == 'v' || ch == 'V')) {
      version = false
    }
    if latin_or_digit(ch.to_int()) {
      continue
    }
    if i == 0 || !latin_or_digit(name[i - 1].to_int()) {
      return true
    }
    if i + 1 == name.length() {
      // In 详见docs/中文说明 the only possible insertion is before docs.
      // Keep paths with mixed components or further slashes unchanged.
      if ch == '/' && left_han && !compound && right_han {
        for rest in tail {
          if !han(rest.to_int()) {
            return true
          }
        }
        return false
      }
      return true
    }
    compound = true
  }
  if compound {
    return !version && !(left_han && right_han)
  }
  !left_han &&
  right_han &&
  name.length() > 1 &&
  name[0] >= 'A' &&
  name[name.length() - 1] >= '0' &&
  name[name.length() - 1] <= '9'
}
