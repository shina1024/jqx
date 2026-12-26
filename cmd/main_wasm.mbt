///|
fn main {
  let args = read_cli_args()
  let stdin_text = if cli_needs_stdin(args) { read_stdin_all() } else { "" }
  let result = execute_cli(args, stdin_text, fn(cfg, value) {
    let buf = StringBuilder()
    write_output(
      cfg.raw,
      cfg.compact,
      value,
      fn(chunk) { buf.write_string(chunk) },
      seq=cfg.seq,
    )
    println(buf.to_string())
  })
  for line in result.stderr_lines {
    write_stderr_line(line)
  }
  if result.halt_message is Some(message) {
    write_stderr_line(message)
  }
  match result.exit_code {
    Some(code) => jqx_exit(code)
    None => ()
  }
}
