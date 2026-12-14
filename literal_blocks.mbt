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
/// An outer HTML block can end at a blank line while a nested raw element
/// continues. Only examine HTML blocks, never code examples or inline literals.
fn html_literal_state(html : String, active : String?) -> String? {
  let text = html.to_lower()
  let mut state = active
  let mut i = 0
  while i < text.length() {
    if state is Some(close) {
      guard text[i:].find(close) is Some(offset) else { return state }
      i += offset + close.length()
      state = None
      continue
    }
    guard text[i:].find("<") is Some(offset) else { break }
    i += offset + 1
    if text[i:].has_prefix("!--") {
      state = Some("-->")
      i += 3
      continue
    }
    for tag in ["pre", "script", "style", "textarea"] {
      let stop = i + tag.length()
      if text[i:].has_prefix(tag) && stop < text.length() {
        match text.code_unit_at(stop) {
          '>' | ' ' | '\t' | '\r' | '\n' => {
            state = Some("</" + tag + ">")
            break
          }
          _ => ()
        }
      }
    }
  }
  state
}
