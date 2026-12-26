///|
fn cli_path_exists(path : String) -> Bool {
  cli_path_exists_internal(path)
}

///|
fn read_cli_file(path : String) -> Result[String, String] {
  match read_cli_file_internal(path) {
    Some(text) => Ok(text)
    None => Err("Could not open file " + path + ": No such file or directory")
  }
}
