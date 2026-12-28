///|
fn read_cli_load_file(path : String) -> Result[String, String] {
  match read_cli_file_internal(path, load_file=true) {
    Ok(text) => Ok(text)
    Err(message) => Err("Could not open " + path + ": " + message)
  }
}

///|
fn read_cli_file(path : String) -> Result[String, String] {
  match read_cli_file_internal(path) {
    Ok(text) => Ok(text)
    Err(message) =>
      if message == "Is a directory" {
        Err(message)
      } else {
        Err("Could not open file " + path + ": " + message)
      }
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
