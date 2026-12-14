///|
/// Returns sorted, unique 1-based line numbers. At most one million lines
/// may be selected in an explicit spec, since the result is materialized.
pub fn parse_line_spec(spec : String) -> Result[Array[Int32], String] {
  guard !spec.is_empty() else { return Err("Line spec is empty") }
  let spans : Array[(Int32, Int32)] = []
  for item in spec.split(",") {
    let (left, right) = match item.split_once("-") {
      Some(bounds) => bounds
      None => (item, item)
    }
    let error = "Invalid line spec item '\{item}': expected a positive line number or an ascending range"
    guard @diff.decimal_line_number(left.trim(chars=" \t")) is Some(first) &&
      @diff.decimal_line_number(right.trim(chars=" \t")) is Some(last) &&
      first > 0 &&
      last >= first else {
      return Err(error)
    }
    spans.push((first, last))
  }
  spans.sort_by_key(span => span.0)
  let lines : Array[Int32] = []
  let mut last = 0L
  for (first, end) in spans {
    let mut line = first.to_int64().max(last + 1)
    let end = end.to_int64()
    if line > end {
      continue
    }
    if lines.length().to_int64() + end - line + 1 > 1000000L {
      return Err("Line spec selects more than 1,000,000 distinct lines")
    }
    while line <= end {
      lines.push(line.to_int())
      line = line + 1
    }
    last = end
  }
  Ok(lines)
}

///|
/// Extracts new-side additions from complete unified diff hunks. Use a path
/// relative to the diff root for an exact match. Absolute input paths can
/// match the longest new-side path on a component boundary. Malformed hunks
/// are skipped for compatibility.
pub fn parse_unified_diff_added_lines(
  diff_text : String,
  target_path : String,
) -> Array[Int32] {
  parse_diff_added_lines(diff_text, target_path, strict=false).unwrap_or([])
}

///|
/// Extracts added lines using the same path matching rules, but rejects
/// malformed or incomplete hunks in the matching file.
pub fn parse_unified_diff_added_lines_strict(
  diff_text : String,
  target_path : String,
) -> Result[Array[Int32], String] {
  parse_diff_added_lines(diff_text, target_path, strict=true)
}

///|
/// Like the strict parser, but requires a matching new-side file header
/// and at least one complete hunk for that file.
/// A matching hunk containing only deletions still returns an empty line list.
pub fn parse_unified_diff_added_lines_for_target(
  diff_text : String,
  target_path : String,
) -> Result[Array[Int32], String] {
  parse_diff_added_lines(
    diff_text,
    target_path,
    strict=true,
    require_target=true,
  )
}

///|
fn parse_diff_added_lines(
  diff_text : String,
  target_path : String,
  strict~ : Bool,
  require_target~ : Bool = false,
) -> Result[Array[Int32], String] {
  match @diff.additions(diff_text, target_path, strict~, require_target~) {
    Err(message) => Err(message)
    Ok(added) => Ok(added.map(entry => entry.0))
  }
}
