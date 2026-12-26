///|
fn cli_cwd_internal() -> String {
  match @env.get_env_var("PWD") {
    Some(path) => if path.length() > 0 { path } else { "." }
    None => "."
  }
}
