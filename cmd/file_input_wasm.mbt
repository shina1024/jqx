///|
fn read_cli_file_internal(
  path : String,
  load_file~ : Bool = false,
) -> Result[String, String] {
  ignore(path)
  ignore(load_file)
  Err("No such file or directory")
}

///|
fn cli_set_binary_mode_internal() -> Unit {
  ()
}

///|
fn cli_flush_stdout_internal() -> Unit {
  ()
}
