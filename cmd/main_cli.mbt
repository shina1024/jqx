///|
priv struct CliExecutionResult {
  stderr_lines : Array[String]
  halt_message : String?
  exit_code : Int32?
}

///|
fn usage_summary_line() -> String {
  "Usage: jqx [options] [\"<filter>\"] [\"<json>\"]"
}

///|
fn render_error_lines(msg : String) -> Array[String] {
  let lines = []
  let parts = split_error_lines(msg)
  let mut printed = false
  for part in parts {
    if part.length() == 0 {
      continue
    }
    lines.push(format_error_message(part))
    printed = true
  }
  if !printed {
    lines.push(format_error_message(msg))
  }
  lines
}

///|
fn cli_reads_stdin(args : Array[String]) -> Bool {
  match parse_cli_args(args) {
    Ok(cfg) => !cfg.no_input && cfg.input is None
    Err(_) => false
  }
}

///|
fn configure_module_search_paths(cfg : CliArgs) -> Unit {
  @lib.clear_module_search_paths()
  if cfg.module_search_paths.length() == 0 {
    @lib.set_module_search_paths(["."])
  } else {
    @lib.set_module_search_paths(cfg.module_search_paths)
  }
}

///|
fn execute_cli(
  args : Array[String],
  stdin_text : String,
  emit : (CliArgs, @lib.Value) -> Unit,
) -> CliExecutionResult {
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else {
    return {
      stderr_lines: ["jqx: error: " + parsed.unwrap_err(), usage_summary_line()],
      halt_message: None,
      exit_code: Some(2),
    }
  }
  let cli_stdin = if cfg.no_input || cfg.input is Some(_) {
    ""
  } else {
    stdin_text
  }
  configure_module_search_paths(cfg)
  let compiled_result = try @lib.compile(cfg.filter) catch {
    err => Err(err.to_string())
  } noraise {
    compiled => Ok(compiled)
  }
  guard compiled_result is Ok(compiled) else {
    return {
      stderr_lines: render_error_lines(compiled_result.unwrap_err()),
      halt_message: None,
      exit_code: Some(3),
    }
  }
  let last_output : Array[@lib.Value?] = [None]
  let stderr_lines = []
  let halted : Array[(Int32, String?)?] = [None]
  try {
    for_each_cli_input(cfg, cli_stdin, fn(input) {
      let (values, failure) = try @lib.execute(compiled, input) catch {
        err => (@lib.eval_error_outputs(err), Some(err))
      } noraise {
        values => (values, None)
      }
      let mut invalid_output = false
      for value in values {
        if cfg.raw_zero && value is String(s) && s.contains("\u0000") {
          stderr_lines.push(
            format_error_message(
              "Cannot dump a string containing NUL with --raw-output0 option",
            ),
          )
          invalid_output = true
          break
        }
        last_output[0] = Some(value)
        emit(cfg, value)
      }
      if invalid_output {
        return false
      }
      match failure {
        Some(HaltSignal(code, message, _)) => {
          let halt_message = match message {
            JNull => None
            String(s) => Some(s)
            _ => Some(message.to_json_string() + "\n")
          }
          halted[0] = Some((code, halt_message))
          true
        }
        Some(err) => {
          for line in render_error_lines(@lib.eval_error_message(err)) {
            stderr_lines.push(line)
          }
          false
        }
        None => false
      }
    })
    match halted[0] {
      Some((code, halt_message)) =>
        { stderr_lines, halt_message, exit_code: Some(code), }
      None => {
        let exit_code = if stderr_lines.length() > 0 {
          Some(5)
        } else if cfg.exit_status {
          Some(compute_exit_status(last_output[0]))
        } else {
          None
        }
        { stderr_lines, halt_message: None, exit_code, }
      }
    }
  } catch {
    err => {
      for line in render_error_lines(err.to_string()) {
        stderr_lines.push(line)
      }
      { stderr_lines, halt_message: None, exit_code: Some(5), }
    }
  }
}

///|
fn split_error_lines(msg : String) -> Array[String] {
  let out = []
  let mut start = 0
  for i in 0..<msg.length() {
    let ch = msg.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '\n' {
      out.push(msg.exact_view(start~, end=i).to_owned())
      start = i + 1
    }
  }
  out.push(msg.exact_view(start~).to_owned())
  out
}

///|
fn format_error_message(msg : String) -> String {
  let marker = " at line "
  let marker2 = ", column "
  match msg.find(marker) {
    Some(i) => {
      let start_line = i + marker.length()
      let rest = msg.exact_view(start=start_line)
      match rest.find(marker2) {
        Some(j) => {
          let line_part = msg
            .exact_view(start=start_line, end=start_line + j)
            .to_owned()
          let start_col = start_line + j + marker2.length()
          let col_part = msg.exact_view(start=start_col).to_owned()
          let parsed_line = try @string.parse_int(line_part) catch {
            _ => None
          } noraise {
            line => Some(line)
          }
          let parsed_col = try @string.parse_int(col_part) catch {
            _ => None
          } noraise {
            col => Some(col)
          }
          match (parsed_line, parsed_col) {
            (Some(line), Some(col)) => {
              let base = msg.exact_view(start=0, end=i).to_owned()
              return "jqx: error (at <stdin>:" +
                line.to_string() +
                ":" +
                col.to_string() +
                "): " +
                base
            }
            _ => ()
          }
        }
        None => ()
      }
    }
    None => ()
  }
  "jqx: error: " + msg
}

///|
fn compute_exit_status(last_output : @lib.Value?) -> Int32 {
  match last_output {
    None => 4
    Some(JFalse | JNull) => 1
    Some(_) => 0
  }
}
