///|
fn main {
  let args = read_cli_args()
  cli_prepare_io(args)
  let result = execute_cli(
    args,
    "",
    fn(cfg, value) {
      write_output_with_options(cfg, value, write_stdout_chunk)
      write_stdout_chunk(output_separator(cfg))
      flush_output_if_unbuffered(cfg)
    },
    stream_stdin=true,
    stderr_sink=write_stderr_chunk,
  )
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
