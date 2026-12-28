///|
/// Resolves jq-compatible CLI bindings (`--arg`, `--argjson`, `--slurpfile`,
/// `--rawfile`, `--args`, `--jsonargs`) and the `$ARGS` object.

///|
priv enum CliVarError {
  UsageError(String)
  PlainError(String)
}

///|
fn parse_cli_json_value(
  raw : String,
  option_name : String,
) -> Result[@lib.Value, CliVarError] {
  let parsed : Result[@lib.Value, CliVarError] = try Ok(@lib.parse(raw)) catch {
    _ => Err(UsageError("invalid JSON text passed to " + option_name))
  } noraise {
    value => value
  }
  parsed
}

///|
fn resolve_cli_filter(cfg : CliArgs) -> Result[String, String] {
  match cfg.filter_file {
    Some(path) =>
      match read_cli_load_file(path) {
        Ok(text) =>
          if text.contains("\u{0000}") {
            Err("program file contains NUL bytes")
          } else {
            Ok(text)
          }
        Err(message) => Err(message)
      }
    None => Ok(cfg.filter)
  }
}

///|
fn read_cli_slurpfile(path : String) -> Result[@lib.Value, String] {
  match read_cli_load_file(path) {
    Err(message) => Err(message)
    Ok(text) => {
      let reader = @lib.JsonReader::new(mode=@lib.JsonReadMode::Values)
      reader.feed(text)
      reader.finish()
      let values = []
      while true {
        match reader.next() {
          Some(@lib.JsonReadItem::Value(value)) => values.push(value)
          Some(@lib.JsonReadItem::Fatal(message)) => return Err(message)
          Some(@lib.JsonReadItem::Warning(_)) => ()
          None => break
        }
      }
      Ok(@lib.Value::array(values))
    }
  }
}

///|
fn resolve_cli_named_args(
  named_args : Array[CliNamedArg],
) -> Result[Array[(String, @lib.Value)], CliVarError] {
  let out : Array[(String, @lib.Value)] = []
  let seen = Map([])
  for arg in named_args {
    let (name, value) = match arg {
      NamedString(name, value) => (name, @lib.Value::string(value))
      NamedJson(name, raw) =>
        match parse_cli_json_value(raw, "--argjson") {
          Ok(value) => (name, value)
          Err(err) => return Err(err)
        }
      NamedSlurpFile(name, path) =>
        match read_cli_slurpfile(path) {
          Ok(value) => (name, value)
          Err(message) =>
            return Err(
              PlainError(
                "Bad JSON in --slurpfile " + name + " " + path + ": " + message,
              ),
            )
        }
      NamedRawFile(name, path) =>
        match read_cli_load_file(path) {
          Ok(text) => (name, @lib.Value::string(text))
          Err(message) =>
            return Err(
              PlainError(
                "Bad JSON in --rawfile " + name + " " + path + ": " + message,
              ),
            )
        }
    }
    if !seen.contains(name) {
      seen[name] = true
      out.push((name, value))
    }
  }
  Ok(out)
}

///|
fn resolve_cli_positional_args(
  positional_args : Array[CliPositionalArg],
) -> Result[Array[@lib.Value], CliVarError] {
  let out = []
  for arg in positional_args {
    match arg {
      PositionalString(value) => out.push(@lib.Value::string(value))
      PositionalJson(raw) =>
        match parse_cli_json_value(raw, "--jsonargs") {
          Ok(value) => out.push(value)
          Err(err) => return Err(err)
        }
    }
  }
  Ok(out)
}

///|
fn cli_args_value(
  positional : Array[@lib.Value],
  named : Array[(String, @lib.Value)],
) -> @lib.Value {
  @lib.Value::object_from_entries([
    ("positional", @lib.Value::array(positional)),
    ("named", @lib.Value::object_from_entries(named)),
  ])
}

///|
fn cli_runtime_host(
  cfg : CliArgs,
  argv0 : String,
  named : Array[(String, @lib.Value)],
  positional : Array[@lib.Value],
  stderr_write : (String) -> Unit,
) -> @lib.RuntimeHost {
  let vars = Map([])
  for kv in named {
    vars[kv.0] = kv.1
  }
  vars["ARGS"] = cli_args_value(positional, named)
  let cwd = cli_cwd_internal()
  @lib.RuntimeHost::default()
  .with_env(@env.get_env_vars())
  .with_initial_vars(vars)
  .with_limits(
    max_call_depth=cli_max_call_depth(),
    max_value_depth=@lib.MAX_VALUE_DEPTH,
    max_tail_call_steps=@lib.DEFAULT_MAX_TAIL_CALL_STEPS,
  )
  .with_local_datetime(cli_local_datetime_internal)
  .with_jq_origin(cli_normalize_drive_path(module_origin_dir(argv0)))
  .with_prog_origin(cli_prog_origin(cfg, cwd))
  .with_search_list(cli_jq_search_list(cfg, cwd))
  .with_module_loader(@lib.filesystem_module_loader())
  .with_stderr(stderr_write)
  .with_debug_format(cli_debug_format_options(cfg))
}
