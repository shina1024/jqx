///|
fn run_cli_main() -> Int32 {
  let args = read_cli_args()
  cli_prepare_io(args)
  let result = execute_cli(
    args,
    "",
    fn(format, value) {
      write_cli_output(format, value, write_stdout_chunk)
      write_stdout_chunk(cli_output_separator(format))
      flush_cli_output_if_unbuffered(format)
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
  0
}

///|
fn main {
  let code = run_with_large_stack(run_cli_main)
  if code != 0 {
    jqx_exit(code)
  }
}
