///|
priv enum Command {
  Check(ReportFormat, require_prose~ : Bool)
  Diff
  Fix(String, require_prose~ : Bool)
}

///|
priv enum ReportFormat {
  Text
  Json
}

///|
priv enum LineFilter {
  All
  Lines(Array[Int32])
  ChangedFrom(String, require_target~ : Bool)
}

///|
fn parse_args(
  args : Array[String],
) -> Result[(Command, String, LineFilter, String?, Bool), String] {
  guard args.length() >= 2 else { return Err("Missing command") }
  let paths : Array[String] = []
  let mut filter = All
  let mut format : ReportFormat? = None
  let mut dictionary : String? = None
  let mut headings = false
  let mut require_target = false
  let mut require_prose = false
  let mut index = 2
  while index < args.length() {
    let arg = args[index]
    index = index + 1
    if !arg.has_prefix("--") {
      paths.push(arg)
      continue
    }
    match arg {
      "--format" | "--json" => {
        guard args[1] == "check" else {
          return Err("\{arg} is only available for check")
        }
        guard format is None else {
          return Err("Use at most one of --format and --json")
        }
        if arg == "--json" {
          format = Some(Json)
          continue
        }
      }
      "--lines" | "--changed-from" => {
        guard filter is All else {
          return Err("Use at most one of --lines and --changed-from")
        }
      }
      "--headings" => {
        guard args[1] == "check" else {
          return Err("--headings is only available for check")
        }
        guard !headings else { return Err("Use at most one --headings") }
        headings = true
        continue
      }
      "--require-target" => {
        guard !require_target else {
          return Err("Use at most one --require-target")
        }
        require_target = true
        continue
      }
      "--require-prose" => {
        guard args[1] == "check" || args[1] == "fix" else {
          return Err("--require-prose is only available for check and fix")
        }
        guard !require_prose else {
          return Err("Use at most one --require-prose")
        }
        require_prose = true
        continue
      }
      "--dict" => {
        guard dictionary is None else { return Err("Use at most one --dict") }
      }
      _ => return Err("Unknown option: \{arg}")
    }
    guard index < args.length() &&
      !args[index].has_prefix("--") &&
      !args[index].is_empty() else {
      return Err("Missing value for \{arg}")
    }
    let value = args[index]
    index = index + 1
    match arg {
      "--lines" =>
        match @moonprose.parse_line_spec(value) {
          Ok(lines) => filter = Lines(lines)
          Err(message) => return Err(message)
        }
      "--format" =>
        format = match value {
          "text" => Some(Text)
          "json" => Some(Json)
          _ => return Err("Invalid format '\{value}': expected text or json")
        }
      "--dict" => dictionary = Some(value)
      _ => filter = ChangedFrom(value, require_target=false)
    }
  }
  if require_target {
    guard filter is ChangedFrom(diff_file, ..) else {
      return Err("--require-target requires --changed-from")
    }
    filter = ChangedFrom(diff_file, require_target=true)
  }
  let command = match (args[1], paths.length()) {
    ("check", 1) => Check(format.unwrap_or(Text), require_prose~)
    ("diff", 1) => Diff
    ("fix", 2) => Fix(paths[1], require_prose~)
    _ => return Err("Invalid command or number of paths")
  }
  Ok((command, paths[0], filter, dictionary, headings))
}

///|
async fn write_stderr(message : String) -> Unit {
  @io.Writer::write(@stdio.stderr, @utf8.encode(message + "\n")) catch {
    _ => () // Keep the exit status even if stderr is closed.
  }
}

///|
async fn cli_error(message : String) -> Unit {
  write_stderr(message)
  @sys.exit(2)
}

///|
async fn usage_error(message : String) -> Unit {
  let usage =
    #|Usage: moon run cmd/main -- check FILE.md [--lines SPEC | --changed-from DIFF_FILE [--require-target]] [--dict FILE] [--headings] [--require-prose] [--format text|json | --json]
    #|       moon run cmd/main -- diff FILE.md [--lines SPEC | --changed-from DIFF_FILE [--require-target]] [--dict FILE]
    #|       moon run cmd/main -- fix FILE.md NEW_FILE.md [--lines SPEC | --changed-from DIFF_FILE [--require-target]] [--dict FILE] [--require-prose]
  cli_error(message + "\n" + usage)
}

///|
fn diff_target(path : String) -> String {
  // At a Git root, prefer an exact repository-relative match even when the
  // caller used an absolute filename.
  guard @env.current_dir() is Some(cwd) && @fs.path_exists(".git") else {
    return path
  }
  let slash_path = path.replace_all(old="\\", new="/")
  let slash_root = cwd.replace_all(old="\\", new="/")
  let prefix = slash_root.trim_end(chars="/").to_owned() + "/"
  match slash_path[:].strip_prefix(prefix) {
    Some(relative) => relative.to_owned()
    None => path
  }
}

///|
fn patch_path(path : String) -> String? {
  guard @env.current_dir() is Some(cwd) else { return None }
  let separator = @path.sep.to_string()
  let slash_path = path.replace_all(old=separator, new="/")
  // Collapsing '..' may select a different file if it follows a symlink.
  guard !slash_path.split("/").any(part => part == "..") else { return None }
  let relative = @path.Path(path).relative(base=@path.Path(cwd))
  let target = relative.0.replace_all(old=separator, new="/")
  guard !relative.is_absolute() && !target.has_prefix("../") else {
    return None
  }
  Some(target)
}

///|
/// Git counts LF only. Diagnostics and --lines count standalone CR too.
/// The diff parser returns sorted unique 1-based new-side line numbers.
fn logical_diff_lines(
  source : String,
  added : Array[(Int32, StringView)],
) -> Result[Array[Int32], String] {
  if added.is_empty() {
    return Ok([])
  }
  let selected = []
  let mut start = 0
  let mut git_line = 1
  let mut logical = 1
  for i in 0..<source.length() {
    // Empty selections return above. The final push below returns immediately.
    let wanted = added[selected.length()].0 == git_line
    let ch = source.code_unit_at(i)
    if ch == '\r' &&
      i + 1 < source.length() &&
      source.code_unit_at(i + 1) != '\n' {
      if wanted {
        return Err(
          "Git line \{git_line} spans multiple logical lines (standalone CR). Use --lines instead.",
        )
      }
      logical += 1
    }
    if ch == '\n' || i + 1 == source.length() {
      if wanted {
        // Git may normalize CRLF to LF. Preserve all other whitespace and BOM.
        let end = if ch == '\n' { i } else { i + 1 }
        let actual = source[start:end]
        if actual.strip_suffix("\r").unwrap_or(actual) !=
          added[selected.length()].1 {
          return Err(
            "Added text at Git line \{git_line} differs from the input. Regenerate the diff for the current file.",
          )
        }
        selected.push(logical)
        if selected.length() == added.length() {
          return Ok(selected)
        }
      }
      start = i + 1
      git_line += 1
      logical += 1
    }
  }
  Err("Git line \{added[selected.length()].0} is outside the input file")
}

///|
async fn main {
  let (command, path, filter, dictionary_file, headings) = match
    parse_args(@env.args()) {
    Ok(options) => options
    Err(message) => {
      usage_error(message)
      return
    }
  }
  if command is Fix(output, ..) && @fs.path_exists(output) {
    cli_error("Output already exists: \{output}")
    return
  }
  let source = @utf8.decode(@fs.read_file_to_bytes(path)) catch {
    _ => {
      cli_error("Cannot read \{path}")
      return
    }
  }
  let allowed = match filter {
    All => None
    Lines(lines) => Some(lines)
    ChangedFrom(diff_file, require_target~) => {
      let diff = @utf8.decode(
        @fs.read_file_to_bytes(diff_file),
        ignore_bom=true,
      ) catch {
        _ => {
          usage_error("Cannot read diff file: \{diff_file}")
          return
        }
      }
      let target = diff_target(path)
      let parsed = @diff.additions(
        diff,
        target,
        strict=true,
        require_target~,
        check_conflicts=true,
      )
      let lines = match parsed {
        Ok(lines) => lines
        Err(message) => {
          cli_error("Invalid diff file '\{diff_file}': \{message}")
          return
        }
      }
      match logical_diff_lines(source, lines) {
        Ok(mapped) => Some(mapped)
        Err(message) => {
          cli_error(
            "Cannot map diff lines from '\{diff_file}' to '\{path}': \{message}",
          )
          return
        }
      }
    }
  }
  let dictionary = match dictionary_file {
    None => None
    Some(path) => {
      let content = @utf8.decode(@fs.read_file_to_bytes(path), ignore_bom=true) catch {
        _ => {
          usage_error("Cannot read dictionary: \{path}")
          return
        }
      }
      match @moonprose.TermDictionary::parse(content) {
        Ok(dictionary) => Some(dictionary)
        Err(message) => {
          usage_error("Invalid dictionary '\{path}': \{message}")
          return
        }
      }
    }
  }
  match command {
    Check(format, require_prose~) => {
      let report = @moonprose.check_prose_with_coverage(
        source,
        dictionary?,
        allowed_lines?=allowed,
        headings~,
      )
      if report.skipped_reason is Some(reason) {
        let message = "No prose checked in \{path}: \{reason}"
        if require_prose {
          cli_error(message)
          return
        }
        if format is Text {
          write_stderr("Warning: \{message}")
        }
      }
      match format {
        Text =>
          for issue in report.diagnostics {
            println("\{path}:\{issue.line}:\{issue.column}: \{issue.message}")
          }
        Json => println(report.to_report_json(path~))
      }
      if !report.diagnostics.is_empty() {
        @sys.exit(1)
      }
    }
    Diff => {
      let patch = match patch_path(path) {
        Some(path) =>
          @moonprose.prose_diff_for_path(
            source,
            path,
            dictionary?,
            allowed_lines?=allowed,
          )
        None =>
          @moonprose.prose_diff_with(
            source,
            dictionary?,
            allowed_lines?=allowed,
          )
      }
      if !patch.is_empty() {
        // Write binary UTF-8 so the terminal does not translate diff line endings.
        @io.Writer::write(@stdio.stdout, @utf8.encode(patch))
      }
    }
    Fix(output, require_prose~) => {
      let (fixed, report) = @moonprose.fix_prose_with_coverage(
        source,
        dictionary?,
        allowed_lines?=allowed,
      )
      if require_prose && report.skipped_reason is Some(reason) {
        cli_error("No prose checked in \{path}: \{reason}")
        return
      }
      write_new_file(output, fixed) catch {
        _ => cli_error("Cannot write \{output}")
      }
    }
  }
}
