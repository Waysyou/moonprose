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
  let mut multiline = None
  let mut line = next
  while line < source.length() {
    let (end, next) = line_bounds(source, line)
    if multiline is None &&
      source[line:end].trim_end(chars=" \t").to_owned() == first {
      return Some(next)
    }
    if first == "+++" {
      multiline = toml_string_state(source[line:end], multiline)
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
  let literals : Array[String] = []
  for block in parsed.children {
    if block is @markdown.HtmlBlock(html~, ..) {
      scan_html_literals(html, literals)
      continue
    }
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
    // Closing tags such as </code></pre> can be represented as a paragraph.
    if !literals.is_empty() {
      scan_html_literals(
        body[block_span.from:block_span.to].to_owned(),
        literals,
      )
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
/// A slash before the next delimiter starts another path segment. Limit the
/// lookahead to one field so a long list is scanned in linear time.
fn starts_path_field(source : String, start : Int32, end : Int32) -> Bool {
  for i in start..<end {
    match source.code_unit_at(i) {
      '/' => return true
      ','
      | ';'
      | '，'
      | '；'
      | '。'
      | '、'
      | ' '
      | '\t'
      | '　'
      | '：'
      | '！'
      | '？'
      | '!'
      | '?' => return false
      _ => ()
    }
  }
  false
}

///|
fn append_editable_text(
  source : String,
  start : Int32,
  end : Int32,
  ranges : Array[ProseRange],
) -> Unit {
  let mut nesting = 0
  let mut chunk = start
  let mut editable = start
  for i in start..<=end {
    let ch = if i < end { source.code_unit_at(i) } else { ' ' }
    match ch {
      '(' | '（' | '【' => nesting += 1
      ')' | '）' | '】' => nesting = (nesting - 1).max(0)
      ',' | ';' if nesting > 0 || !starts_path_field(source, i + 1, end) => ()
      '，' if nesting > 0 => ()
      ','
      | ';'
      | '，'
      | ' '
      | '\t'
      | '　'
      | '。'
      | '、'
      | '：'
      | '；'
      | '！'
      | '!'
      | '？'
      | '?'
      | '"'
      | '\''
      | '“'
      | '”'
      | '‘'
      | '’'
      | '《'
      | '》' => {
        // Parentheses and ASCII commas can belong to a filename. Resolve
        // those spans before treating the same characters as prose breaks.
        let path = punctuated_path(source, chunk, i)
        let mut token = chunk
        for j in chunk..<=i {
          if j != i && !soft_break(source.code_unit_at(j)) {
            continue
          }
          let in_path = path is Some(span) && token < span.end && j > span.start
          if in_path || mixed_name(source[token:j]) {
            if editable < token {
              ranges.push({ start: editable, end: token, })
            }
            editable = j
          }
          token = j + 1
        }
        nesting = 0
        chunk = i + 1
      }
      _ => ()
    }
  }
  if editable < end {
    ranges.push({ start: editable, end, })
  }
}

///|
fn soft_break(ch : UInt16) -> Bool {
  match ch {
    '(' | ')' | '（' | '）' | ',' | '，' | '【' | '】' | ';' => true
    _ => false
  }
}

///|
/// Restrict protection to a path-shaped part of this whitespace-delimited
/// chunk. A surrounding parenthesis or comma need not belong to the path.
fn punctuated_path(source : String, start : Int32, end : Int32) -> ProseRange? {
  let mut left = start
  let mut right = start
  let mut part = start
  let mut slash = false
  let mut internal = false
  let mut depth = 0
  let mut extension = false
  let mut component = start
  for i in start..<end {
    let ch = source.code_unit_at(i)
    let prev = if i > start { source.code_unit_at(i - 1) } else { ' ' }
    let after_group = prev == ')' || prev == '）' || prev == '】'
    if ch == '/' {
      if !slash && !after_group {
        left = part
      }
      component = i + 1
      slash = true
      extension = false
      if internal || after_group {
        right = i + 1
      }
    } else if soft_break(ch) {
      // Once the filename is complete, an explanation belongs to prose.
      // Inside a path group, punctuation such as the comma in （第3版，github）
      // cannot end the name.
      if depth == 0 &&
        slash &&
        (
          extension ||
          (
            component < i &&
            latin_or_digit(source.code_unit_at(component).to_int()) &&
            han(prev.to_int())
          )
        ) {
        break
      }
      part = i + 1
      if slash {
        if (ch == ',' || ch == ';' || ch == '，') &&
          internal &&
          i + 1 < end &&
          latin_or_digit(prev.to_int()) &&
          latin_or_digit(source.code_unit_at(i + 1).to_int()) {
          right = i
        }
        internal = true
        if ch == '(' || ch == '（' || ch == '【' {
          depth += 1
        } else if depth > 0 && (ch == ')' || ch == '）' || ch == '】') {
          depth -= 1
          right = i + 1
        }
      }
    } else if ch == '.' &&
      i + 1 < end &&
      latin_or_digit(source.code_unit_at(i + 1).to_int()) {
      if internal || after_group {
        right = i + 1
      }
      extension = slash && depth == 0 && prev != '/'
    } else if han(ch.to_int()) && extension {
      extension = false
    }
  }
  if left < right {
    Some({ start: left, end: right, })
  } else {
    None
  }
}

///|
/// ASCII compounds stay whole under the term rules. Keep them in the spacing
/// scan when surrounded by Han, so both external edges remain visible.
/// Treat mixed identifiers and paths whose boundaries are ambiguous as opaque.
fn mixed_name(word : StringView) -> Bool {
  let mut has_han = false
  let mut has_ascii = false
  // An isolated ASCII label followed by a non-ASCII suffix can be a
  // domain or a filename. Do not consume a sentence like 用github.结束.
  let mut label = true
  let mut dot = false
  let mut letter = false
  for ch in word {
    if label {
      if dot && ch.to_int() > 127 {
        return true
      }
      letter = letter || ch.is_ascii_alphabetic()
      dot = ch == '.' && letter
      label = dot || latin_or_digit(ch.to_int()) || ch == '-'
    }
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
