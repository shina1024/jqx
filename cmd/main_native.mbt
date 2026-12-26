///|
fn main {
  let args = read_cli_args()
  let stdin_text = if cli_needs_stdin(args) { read_stdin_all() } else { "" }
  let result = execute_cli(args, stdin_text, fn(cfg, value) {
    write_output(cfg.raw, cfg.compact, value, write_stdout_chunk, seq=cfg.seq)
    write_stdout_chunk(if cfg.raw_zero { "\u0000" } else { "\n" })
  })
  for line in result.stderr_lines {
    write_stderr_line(line)
  }
  if result.halt_message is Some(message) {
    write_stderr_chunk(message)
  }
  match result.exit_code {
    Some(code) => jqx_exit(code)
    None => ()
  }
}
