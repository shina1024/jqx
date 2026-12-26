///|
// Source under test: cmd/main_cli.mbt, cmd/output.mbt

///|
priv struct CliRunResult {
  stdout_lines : Array[String]
  stderr_lines : Array[String]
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
  write_output(raw, compact, value, fn(chunk) { buf.write_string(chunk) }, seq~)
  buf.to_string()
}

///|
fn run_cli(args : Array[String], stdin_text : String) -> CliRunResult {
  let stdout_lines = []
  let result = execute_cli(args, stdin_text, fn(cfg, value) {
    stdout_lines.push(format_output(cfg.raw, cfg.compact, value, seq=cfg.seq))
  })
  {
    stdout_lines,
    stderr_lines: result.stderr_lines,
    exit_code: result.exit_code,
  }
}
