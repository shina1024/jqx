///|
// Source under test: cmd/main_cli.mbt, cmd/output.mbt

///|
priv struct CliRunResult {
  stdout : String
  stdout_lines : Array[String]
  stderr_lines : Array[String]
  stderr_chunks : Array[String]
  exit_code : Int32?
}

///|
fn format_output(
  raw : Bool,
  compact : Bool,
  value : @lib.Value,
  seq~ : Bool = false,
) -> String {
  let buf = StringBuilder()
  if raw && value is String(s) {
    buf.write_string(s)
  } else {
    if seq {
      buf.write_string("\u{001E}")
    }
    value.write_json_chunks_with_options(
      @lib.JsonFormatOptions::new(pretty=!compact),
      fn(chunk) { buf.write_string(chunk) },
    )
  }
  buf.to_string()
}

///|
fn run_cli(args : Array[String], stdin_text : String) -> CliRunResult {
  let stdout = StringBuilder()
  let stdout_lines = []
  let stderr_chunks = []
  let result = execute_cli_with_tty(
    args,
    stdin_text,
    fn(format, value) {
      let buf = StringBuilder()
      write_cli_output(format, value, fn(chunk) { buf.write_string(chunk) })
      let output = buf.to_string()
      stdout_lines.push(output)
      stdout.write_string(output)
      stdout.write_string(cli_output_separator(format))
    },
    false,
    Some(fn(chunk) { stderr_chunks.push(chunk) }),
    false,
    false,
  )
  match result.stdout_text {
    Some(text) => {
      stdout.write_string(text)
      for line in split_stdout_lines(text) {
        stdout_lines.push(line)
      }
    }
    None => ()
  }
  {
    stdout: stdout.to_string(),
    stdout_lines,
    stderr_lines: result.stderr_lines,
    stderr_chunks,
    exit_code: result.exit_code,
  }
}

///|
fn split_stdout_lines(text : String) -> Array[String] {
  let out = []
  let mut start = 0
  for i in 0..<text.length() {
    if text.unsafe_get(i).to_int().unsafe_to_char() == '\n' {
      out.push(text.exact_view(start~, end=i).to_owned())
      start = i + 1
    }
  }
  if start < text.length() {
    out.push(text.exact_view(start~).to_owned())
  }
  out
}
