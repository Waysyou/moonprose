///|
fn diagnostic_json(issue : Diagnostic) -> Json {
  {
    "rule": issue.rule,
    "line": issue.line,
    "column": issue.column,
    "start": issue.start,
    "end": issue.end,
    "message": issue.message,
    "replacement": issue.replacement,
  }
}

///|
/// Writes a compact UTF-8-ready report in the supplied diagnostic order.
pub fn format_diagnostics_json(
  path : String,
  diagnostics : Array[Diagnostic],
) -> String {
  let status = if diagnostics.is_empty() { "clean" } else { "issues" }
  let report : Json = {
    "file": path,
    "status": status,
    "issue_count": diagnostics.length(),
    "issues": diagnostics.map(diagnostic_json),
  }
  report.stringify()
}
