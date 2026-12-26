///|
fn main {
  let args = read_cli_args()
  cli_prepare_io(args)
  let stdin_text = if cli_needs_stdin(args) { read_stdin_all() } else { "" }
  let result = execute_cli(args, stdin_text, fn(cfg, value) {
    write_output_with_options(cfg, value, write_stdout_chunk)
    write_stdout_chunk(output_separator(cfg))
    flush_output_if_unbuffered(cfg)
  })
  match result.stdout_text {
    Some(text) => write_stdout_chunk(text)
    None => ()
  }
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
