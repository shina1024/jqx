///|
fn read_cli_load_file(path : String) -> Result[String, String] {
  match read_cli_file_internal(path) {
    Some(text) => Ok(text)
    None => Err("Could not open " + path + ": No such file or directory")
  }
}

///|
fn read_cli_file(path : String) -> Result[String, String] {
  match read_cli_load_file(path) {
    Ok(text) => Ok(text)
    Err(_) => Err("Could not open file " + path + ": No such file or directory")
  }
}

///|
fn cli_set_binary_mode() -> Unit {
  cli_set_binary_mode_internal()
}

///|
fn cli_flush_stdout() -> Unit {
  cli_flush_stdout_internal()
}
