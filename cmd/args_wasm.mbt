///|
fn read_cli_args_internal() -> Array[String] {
  @env.args()
}

///|
fn cli_stdin_is_tty() -> Bool {
  false
}

///|
fn cli_stdout_is_tty() -> Bool {
  false
}
