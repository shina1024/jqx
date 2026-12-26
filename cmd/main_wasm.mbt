///|
fn main {
  let args = read_cli_args()
  cli_prepare_io(args)
  let stdin_text = if cli_needs_stdin(args) { read_stdin_all() } else { "" }
  let result = execute_cli(args, stdin_text, fn(cfg, value) {
    let buf = StringBuilder()
    write_output_with_options(cfg, value, fn(chunk) { buf.write_string(chunk) })
    buf.write_string(output_separator(cfg))
    let output = buf.to_string()
    if output.has_suffix("\n") {
      println(output.exact_view(end=output.length() - 1).to_owned())
    } else {
      println(output)
    }
    flush_output_if_unbuffered(cfg)
  })
  match result.stdout_text {
    Some(text) =>
      if text.has_suffix("\n") {
        println(text.exact_view(end=text.length() - 1).to_owned())
      } else {
        println(text)
      }
    None => ()
  }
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
