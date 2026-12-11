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
fn diagnostic_report_fields(
  path : String,
  diagnostics : Array[Diagnostic],
) -> Map[String, Json] {
  let status = if diagnostics.is_empty() { "clean" } else { "issues" }
  Map([
    ("file", Json::string(path)),
    ("status", Json::string(status)),
    ("issue_count", Json::number(diagnostics.length().to_double())),
    ("issues", Json::array(diagnostics.map(diagnostic_json))),
  ])
}

///|
/// Writes a compact UTF-8-ready report in the supplied diagnostic order.
pub fn format_diagnostics_json(
  path : String,
  diagnostics : Array[Diagnostic],
) -> String {
  Json::object(diagnostic_report_fields(path, diagnostics)).stringify()
}

///|
/// Includes coverage alongside the existing diagnostic fields.
pub fn ProseCheck::to_report_json(self : ProseCheck, path~ : String) -> String {
  let fields = diagnostic_report_fields(path, self.diagnostics)
  fields.set("prose_blocks", Json::number(self.prose_blocks.to_double()))
  if self.skipped_reason is Some(reason) {
    fields.set("skipped_reason", Json::string(reason))
  }
  Json::object(fields).stringify()
}
