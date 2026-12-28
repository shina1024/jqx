///|
fn runtime_module_home_dir(runtime : RuntimeContext) -> String? {
  match runtime.host.env.get("HOME") {
    Some(home) => Some(home)
    None =>
      match runtime.host.env.get("USERPROFILE") {
        Some(profile) => Some(profile)
        None => None
      }
  }
}

///|
fn runtime_module_search_paths(runtime : RuntimeContext) -> Array[String] {
  let out = []
  for path in runtime.host.search_list {
    let resolved = if path.has_prefix("$ORIGIN/") {
      module_join_path(
        runtime.host.jq_origin,
        path.exact_view(start=8).to_owned(),
      )
    } else if path == "~" {
      match runtime_module_home_dir(runtime) {
        Some(home) => home
        None => ""
      }
    } else if path.has_prefix("~/") {
      match runtime_module_home_dir(runtime) {
        Some(home) =>
          module_join_path(home, path.exact_view(start=2).to_owned())
        None => ""
      }
    } else {
      path
    }
    if resolved.length() > 0 && !out.contains(resolved) {
      out.push(resolved)
    }
  }
  out
}

///|
fn runtime_load_module_meta(
  runtime : RuntimeContext,
  input : Value,
) -> Value raise EvalError {
  let name = match input {
    String(name) => name
    _ => raise TypeError("modulemeta input module name must be a string")
  }
  match module_relpath_error(name) {
    Some(message) => raise TypeError(message)
    None => ()
  }
  let loader = match runtime.host.module_loader {
    Some(loader) => loader
    None => raise TypeError("module not found: " + name)
  }
  let source = match loader(name, runtime_module_search_paths(runtime)) {
    Some(module_source) => module_source.source
    None => raise TypeError("module not found: " + name)
  }
  try module_meta_from_source(source) catch {
    err => raise TypeError(Show::to_string(err))
  } noraise {
    value => value
  }
}

///|
fn dispatch_nullary_stream_builtin(
  runtime : RuntimeContext,
  name : String,
  input : Value,
) -> Array[Value]? raise EvalError {
  let out = match name {
    "have_decnum" => [Value::boolean(true)]
    "have_literal_numbers" => [Value::boolean(true)]
    "get_jq_origin" => [Value::string(runtime.host.jq_origin)]
    "get_prog_origin" => [Value::string(runtime.host.prog_origin)]
    "get_search_list" => [runtime.host.search_list_value()]
    "modulemeta" => [runtime_load_module_meta(runtime, input)]
    "env" => [runtime.host.env_value()]
    "builtins" => [Value::array(builtin_list())]
    "error" => raise Thrown(input)
    "halt" => raise HaltSignal(0, Value::null(), [])
    "halt_error" => raise HaltSignal(5, input, [])
    "debug" => {
      let line = Value::array([Value::string("DEBUG:"), input]).to_json_string()
      runtime.host.write_stderr(line + "\n")
      [input]
    }
    "stderr" => {
      runtime.host.write_stderr(format_filter_input_string(input))
      [input]
    }
    "not" => [Value::boolean(!is_truthy(input))]
    "empty" => []
    "input" =>
      match runtime.input_next {
        Some(next) =>
          match next() {
            Some(value) => [value]
            None => raise TypeError("break")
          }
        None => raise TypeError("break")
      }
    "inputs" =>
      match runtime.input_next {
        Some(next) => {
          let out = []
          while true {
            let next_result : Result[Value?, EvalError] = try next() catch {
              err => Err(err)
            } noraise {
              value => Ok(value)
            }
            match next_result {
              Ok(Some(value)) => out.push(value)
              Ok(None) => break
              Err(err) => raise_with_prefix(out, err)
            }
          }
          out
        }
        None => []
      }
    "input_filename" => {
      let filename = match runtime.input_origin {
        Some(origin) => origin().0
        None => Value::null()
      }
      [filename]
    }
    "input_line_number" => {
      let line = match runtime.input_origin {
        Some(origin) => origin().1
        None => 0
      }
      [Value::number(line.to_double())]
    }
    "type" => [Value::string(json_type_name(input))]
    "values" =>
      match input {
        JNull => []
        _ => [input]
      }
    "nulls" =>
      match input {
        JNull => [input]
        _ => []
      }
    "booleans" =>
      match input {
        JTrue | JFalse => [input]
        _ => []
      }
    "numbers" =>
      match input {
        Number(_, _) => [input]
        _ => []
      }
    "strings" =>
      match input {
        String(_) => [input]
        _ => []
      }
    "arrays" =>
      match input {
        Array(_) => [input]
        _ => []
      }
    "objects" =>
      match input {
        Object(_) => [input]
        _ => []
      }
    "iterables" =>
      match input {
        Array(_) | Object(_) => [input]
        _ => []
      }
    "scalars" =>
      match input {
        Array(_) | Object(_) => []
        _ => [input]
      }
    "paths" => collect_paths(runtime, input, [], None, Map([]))
    "tostream" => tostream(input)
    "recurse" => {
      let out = []
      append_recurse_values(input, out)
      out
    }
    _ => return None
  }
  Some(out)
}
