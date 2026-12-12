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
  prose_ranges_for_check(source, false, start~)
}

///|
fn prose_ranges_for_check(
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
            append_editable_text(
              source,
              base + span.from,
              base + span.to,
              ranges,
            )
          }
        _ => ()
      }
    }
  }
  ranges
}

///|
/// Keep both rules off path components, dotted names and compound identifiers.
/// Work in original UTF-16 offsets so diagnostics after a name stay aligned.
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
/// ASCII-only names already stay intact under the term boundary rules.
fn mixed_name(word : StringView) -> Bool {
  let mut has_han = false
  let mut has_ascii = false
  let mut compound = false
  let mut alnum_prefix = true
  let mut i = 0
  for ch in word {
    if han(ch.to_int()) {
      // Protect an ASCII name with a numbered suffix before Han (user2编号).
      if !has_han &&
        alnum_prefix &&
        i > 1 &&
        word[0] >= 'A' &&
        word[i - 1] >= '0' &&
        word[i - 1] <= '9' {
        return true
      }
      has_han = true
    } else if latin_or_digit(ch.to_int()) {
      has_ascii = true
    } else {
      alnum_prefix = false
      if ch == '/' ||
        ch == '_' ||
        ch == '-' ||
        (
          ch == '.' &&
          i > 0 &&
          i + 1 < word.length() &&
          latin_or_digit(word[i + 1].to_int())
        ) {
        compound = true
      }
    }
    i = i + ch.utf16_len()
  }
  has_han && has_ascii && compound
}
