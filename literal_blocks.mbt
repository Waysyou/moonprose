///|
/// Track only the string state needed to recognize a bare TOML delimiter.
/// Single-line strings and comments cannot open a multiline string by accident.
fn toml_string_state(line : StringView, active : UInt16?) -> UInt16? {
  let mut quote = active
  let mut multiline = active is Some(_)
  let mut i = 0
  while i < line.length() {
    let ch = line[i]
    if quote is Some(q) {
      if q == '"' && ch == '\\' {
        i += 2
        continue
      }
      if ch == q {
        if !multiline {
          quote = None
        } else if i + 2 < line.length() && line[i + 1] == q && line[i + 2] == q {
          i += 2
          while i + 1 < line.length() && line[i + 1] == q {
            i += 1
          }
          quote = None
        }
      }
    } else if ch == '#' {
      break
    } else if ch == '"' || ch == '\'' {
      quote = Some(ch)
      multiline = i + 2 < line.length() &&
        line[i + 1] == ch &&
        line[i + 2] == ch
      if multiline {
        i += 2
      }
    }
    i += 1
  }
  if multiline {
    quote
  } else {
    None
  }
}

///|
fn html_space(ch : UInt16) -> Bool {
  match ch {
    ' ' | '\t' | '\n' | '\r' | '\u{000C}' => true
    _ => false
  }
}

///|
/// Skip a full start tag, including > and tag-like text inside attributes.
fn html_tag_end(text : String, start : Int32) -> Int32? {
  let mut quote = None
  for i in start..<text.length() {
    let ch = text.code_unit_at(i)
    if quote is Some(q) {
      if ch == q {
        quote = None
      }
    } else if ch == '"' || ch == '\'' {
      quote = Some(ch)
    } else if ch == '>' {
      return Some(i + 1)
    }
  }
  None
}

///|
/// Track literal elements across Markdown block boundaries. In raw text
/// only a matching end tag is significant. Never scan Markdown fences here.
fn scan_html_literals(html : String, stack : Array[String]) -> Unit {
  let text = html.to_lower()
  let mut i = 0
  while i < text.length() {
    let active = stack.last()
    if active is Some("!--") {
      guard text[i:].find("-->") is Some(offset) else { return }
      i += offset + 3
      ignore(stack.pop())
      continue
    }
    guard text[i:].find("<") is Some(offset) else { return }
    i += offset + 1
    let raw = match active {
      Some("script" | "style" | "textarea") => true
      _ => false
    }
    if !raw && text[i:].has_prefix("!--") {
      stack.push("!--")
      i += 3
      continue
    }
    let closing = text[i:].has_prefix("/")
    if raw && !closing {
      continue
    }
    if closing {
      i += 1
    }
    guard i < text.length() &&
      text.code_unit_at(i) >= 'a' &&
      text.code_unit_at(i) <= 'z' else {
      continue
    }
    let start = i
    while i < text.length() {
      let ch = text.code_unit_at(i)
      if html_space(ch) || ch == '>' || ch == '/' || ch == '<' {
        break
      }
      i += 1
    }
    let tag = text[start:i].to_owned()
    if closing {
      while i < text.length() && html_space(text.code_unit_at(i)) {
        i += 1
      }
      if i < text.length() && text.code_unit_at(i) == '>' {
        if active == Some(tag) {
          ignore(stack.pop())
        }
        i += 1
      }
      continue
    }
    guard html_tag_end(text, i) is Some(end) else { return }
    i = end
    match tag {
      "pre" | "code" | "script" | "style" | "textarea" => stack.push(tag)
      _ => ()
    }
  }
}
