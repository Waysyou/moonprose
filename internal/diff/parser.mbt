///|
pub fn decimal_line_number(text : StringView) -> Int32? {
  guard !text.is_empty() else { return None }
  let mut value : Int64 = 0
  for i in 0..<text.length() {
    let digit = text.code_unit_at(i).to_int() - 48
    guard digit >= 0 && digit <= 9 else { return None }
    value = value * 10 + digit.to_int64()
    guard value <= 2147483647L else { return None }
  }
  Some(value.to_int())
}

///|
fn normalize_diff_path(path : String) -> String {
  let parts : Array[StringView] = []
  for part in path.replace_all(old="\\", new="/").split("/") {
    if !part.is_empty() && part != "." {
      parts.push(part)
    }
  }
  parts.join("/")
}

///|
/// Git can quote a pathname and represent UTF-8 bytes as octal escapes.
fn unquote_diff_path(raw : StringView) -> String? {
  if !raw.has_prefix("\"") {
    return Some(raw.to_owned())
  }
  let end = raw.length() - 1
  guard end >= 1 && raw.has_suffix("\"") else { return None }
  let out = @buffer.Buffer()
  let mut start = 1
  let mut cursor = 1
  while cursor < end {
    if raw.code_unit_at(cursor) != '\\' {
      cursor = cursor + 1
      continue
    }
    out.write_string_utf8(raw[start:cursor])
    cursor = cursor + 1
    guard cursor < end else { return None }
    let escaped = raw.code_unit_at(cursor)
    if escaped >= '0' && escaped <= '3' {
      guard cursor + 2 < end else { return None }
      let mut value = 0
      for i in cursor..<(cursor + 3) {
        let digit = raw.code_unit_at(i).to_int() - 48
        guard digit >= 0 && digit <= 7 else { return None }
        value = value * 8 + digit
      }
      out.write_byte(value.to_byte())
      cursor = cursor + 3
    } else {
      let byte : Byte = match escaped {
        'a' => 7
        'b' => 8
        'f' => 12
        'n' => 10
        'r' => 13
        't' => 9
        'v' => 11
        '\\' => 92
        '"' => 34
        _ => return None
      }
      out.write_byte(byte)
      cursor = cursor + 1
    }
    start = cursor
  }
  out.write_string_utf8(raw[start:end])
  Some(@utf8.decode(out.to_bytes(), ignore_bom=true)) catch {
    _ => None
  }
}

///|
fn new_diff_path(header : StringView) -> String? {
  // Unified diff allows a tab-separated timestamp after the path.
  let raw = match header.split_once("\t") {
    Some((path, _)) => path
    None => header
  }
  guard unquote_diff_path(raw) is Some(path) && path != "/dev/null" else {
    return None
  }
  let path = normalize_diff_path(path)
  let path = path[:].strip_prefix("b/").unwrap_or(path[:]).to_owned()
  if path.is_empty() {
    None
  } else {
    Some(path)
  }
}

///|
fn diff_range(text : StringView) -> (Int32, Int32)? {
  let (first, count) = match text.split_once(",") {
    Some(parts) => parts
    None => (text, "1")
  }
  guard decimal_line_number(first) is Some(first) &&
    decimal_line_number(count) is Some(count) else {
    return None
  }
  if count > 0 &&
    (first == 0 || first.to_int64() + count.to_int64() - 1 > 2147483647L) {
    return None
  }
  Some((first, count))
}

///|
priv struct DiffHunk {
  first_new_line : Int32
  new_count : Int32
  mut old_left : Int32
  mut new_left : Int32
  added : Array[(Int32, StringView)]
}

///|
fn parse_hunk_header(line : StringView) -> DiffHunk? {
  let parts = line.split(" ").collect()
  guard parts.length() >= 4 && parts[0] == "@@" && parts[3] == "@@" else {
    return None
  }
  guard parts[1].strip_prefix("-") is Some(old) &&
    parts[2].strip_prefix("+") is Some(new) &&
    diff_range(old) is Some((_, old_count)) &&
    diff_range(new) is Some((first_new_line, new_count)) &&
    (old_count > 0 || new_count > 0) else {
    return None
  }
  Some({
    first_new_line,
    new_count,
    old_left: old_count,
    new_left: new_count,
    added: [],
  })
}

///|
fn DiffHunk::consume(self : DiffHunk, line : StringView) -> Bool {
  if line == "\\ No newline at end of file" {
    return true
  }
  guard !line.is_empty() else { return false }
  match line.code_unit_at(0) {
    '+' if self.new_left > 0 => {
      let number = self.first_new_line + (self.new_count - self.new_left)
      self.added.push((number, line[1:]))
      self.new_left = self.new_left - 1
    }
    '-' if self.old_left > 0 => self.old_left = self.old_left - 1
    ' ' if self.old_left > 0 && self.new_left > 0 => {
      self.old_left = self.old_left - 1
      self.new_left = self.new_left - 1
    }
    _ => return false
  }
  true
}

///|
/// Preserve the text of added lines for CLI verification without copying it.
pub fn additions(
  diff_text : String,
  target_path : String,
  strict~ : Bool,
  require_target~ : Bool = false,
  check_conflicts~ : Bool = false,
) -> Result[Array[(Int32, StringView)], String] {
  let target = normalize_diff_path(target_path)
  let absolute = target_path.has_prefix("/") ||
    target_path.has_prefix("\\") ||
    (
      target_path.length() >= 3 &&
      target_path.code_unit_at(1) == ':' &&
      (
        target_path.code_unit_at(2) == '/' ||
        target_path.code_unit_at(2) == '\\'
      )
    )
  let mut best_path = ""
  let mut matching_file = false
  let mut expect_new_header = false
  let mut matched_hunk = false
  let mut hunk : DiffHunk? = None
  let lines : Map[Int32, StringView] = Map([])
  let text = diff_text[:].strip_suffix("\n").unwrap_or(diff_text[:])
  let mut line_number = 0
  for raw in text.split("\n") {
    line_number = line_number + 1
    let line = raw.strip_suffix("\r").unwrap_or(raw)
    if hunk is Some(pending) {
      // A removed or added line can itself look like a file header.
      if pending.consume(line) {
        if pending.old_left == 0 && pending.new_left == 0 {
          if matching_file {
            matched_hunk = true
            for (number, content) in pending.added {
              if check_conflicts &&
                lines.get(number) is Some(previous) &&
                previous != content {
                return Err("Conflicting additions for Git line \{number}")
              }
              lines[number] = content
            }
          }
          hunk = None
        }
        continue
      }
      if strict && matching_file {
        return Err("Invalid or interrupted hunk at diff line \{line_number}")
      }
      hunk = None
    }
    // Once both counts reach zero no more body lines belong to the hunk.
    // Outside a hunk, "--- " can start a new file only as part of a header pair.
    if expect_new_header && !line.has_prefix("+++ ") {
      return Err("Expected +++ file header at diff line \{line_number}")
    }
    expect_new_header = false
    if line.has_prefix("diff ") || (strict && line == "-- ") {
      // Git format-patch can end with a mail signature and a version.
      matching_file = false
    } else if line.has_prefix("--- ") {
      expect_new_header = strict && matching_file
      matching_file = false
    } else if line.strip_prefix("+++ ") is Some(header) {
      if strict && matching_file {
        return Err("Unexpected +++ header at diff line \{line_number}")
      }
      matching_file = false
      if new_diff_path(header) is Some(path) &&
        (path == target || (absolute && target.has_suffix("/\{path}"))) {
        if path.length() > best_path.length() {
          best_path = path
          matched_hunk = false
          lines.clear()
        }
        matching_file = path == best_path
      }
    } else if line.has_prefix("@@") {
      hunk = parse_hunk_header(line)
      if strict && matching_file && hunk is None {
        return Err("Invalid hunk header at diff line \{line_number}")
      }
    } else if strict &&
      matching_file &&
      (line.has_prefix("+") || line.has_prefix("-") || line.has_prefix(" ")) {
      return Err("Unexpected hunk body at diff line \{line_number}")
    }
  }
  if expect_new_header {
    return Err("Expected +++ file header at end of diff")
  }
  if strict && matching_file && hunk is Some(pending) {
    return Err(
      "Truncated hunk at end of diff: expected \{pending.old_left} more old-side and \{pending.new_left} more new-side lines",
    )
  }
  if require_target && best_path.is_empty() {
    return Err("No new-side file header matches target '\{target_path}'")
  }
  if require_target && !matched_hunk {
    return Err("No complete hunk for target '\{target_path}'")
  }
  let ordered = lines.iter().collect()
  ordered.sort_by_key(entry => entry.0)
  Ok(ordered)
}
