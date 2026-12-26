///|
priv struct CliExecutionResult {
  stderr_lines : Array[String]
  halt_message : String?
  exit_code : Int32?
}

///|
fn usage_summary_line() -> String {
  "Usage: jqx [options] [\"<filter>\"] [FILE...]"
}

///|
fn render_error_lines(
  msg : String,
  filename~ : String = "<stdin>",
) -> Array[String] {
  let lines = []
  let parts = split_error_lines(msg)
  let mut printed = false
  for part in parts {
    if part.length() == 0 {
      continue
    }
    lines.push(format_error_message(part, filename~))
    printed = true
  }
  if !printed {
    lines.push(format_error_message(msg, filename~))
  }
  lines
}

///|
fn filter_reads_input(filter : @lib.Filter) -> Bool {
  let stack : Array[(@lib.Filter, Map[String, Bool])] = [(filter, Map([]))]
  while stack.length() > 0 {
    let (current, shadowed) = stack.pop().unwrap()
    match current {
      Builtin(name) =>
        if (name == "input" || name == "inputs") && !shadowed.contains(name) {
          return true
        }
      Call(name, args) => {
        if (name == "input" || name == "inputs") &&
          args.length() == 0 &&
          !shadowed.contains(name) {
          return true
        }
        for arg in args {
          stack.push((arg, shadowed))
        }
      }
      Scope(defs, body) => {
        let local_shadowed = shadowed.copy()
        for def_ in defs {
          if def_.1.length() == 0 {
            local_shadowed[def_.0] = true
          }
        }
        for def_ in defs {
          let def_shadowed = local_shadowed.copy()
          for param in def_.1 {
            def_shadowed[param] = true
          }
          stack.push((def_.2, def_shadowed))
        }
        stack.push((body, local_shadowed))
      }
      Pipe(left, right)
      | Comma(left, right)
      | Eq(left, right)
      | Neq(left, right)
      | Lt(left, right)
      | Lte(left, right)
      | Gt(left, right)
      | Gte(left, right)
      | And(left, right)
      | Or(left, right)
      | Add(left, right)
      | Sub(left, right)
      | Mul(left, right)
      | Div(left, right)
      | Mod(left, right)
      | Fallback(left, right) => {
        stack.push((left, shadowed))
        stack.push((right, shadowed))
      }
      As(value, _, body) => {
        stack.push((value, shadowed))
        stack.push((body, shadowed))
      }
      Label(_, body) | Not(body) | Try(body) => stack.push((body, shadowed))
      TryCatch(inner, handler) => {
        stack.push((inner, shadowed))
        stack.push((handler, shadowed))
      }
      Reduce(source, _, init, update) => {
        stack.push((source, shadowed))
        stack.push((init, shadowed))
        stack.push((update, shadowed))
      }
      Foreach(source, _, init, update, extract) => {
        stack.push((source, shadowed))
        stack.push((init, shadowed))
        stack.push((update, shadowed))
        stack.push((extract, shadowed))
      }
      IfElse(cond, then_branch, else_branch) => {
        stack.push((cond, shadowed))
        stack.push((then_branch, shadowed))
        stack.push((else_branch, shadowed))
      }
      Array(items) =>
        for item in items {
          stack.push((item, shadowed))
        }
      Object(items) =>
        for kv in items {
          stack.push((kv.1, shadowed))
        }
      _ => ()
    }
  }
  false
}

///|
fn filter_text_reads_input(filter : String) -> Bool {
  try {
    let compiled = @lib.compile(filter)
    filter_reads_input(compiled)
  } catch {
    _ => false
  } noraise {
    result => result
  }
}

///|
fn cli_has_stdin_operand(inputs : Array[String]) -> Bool {
  for input in inputs {
    if input == "-" {
      return true
    }
  }
  false
}

///|
fn cli_needs_stdin(args : Array[String]) -> Bool {
  match parse_cli_args(args) {
    Ok(cfg) => {
      let reads_input = filter_text_reads_input(cfg.filter)
      if cfg.no_input {
        if cfg.inputs.length() == 0 {
          reads_input
        } else if cli_has_stdin_operand(cfg.inputs) {
          reads_input
        } else {
          false
        }
      } else if cfg.inputs.length() == 0 {
        true
      } else {
        cli_has_stdin_operand(cfg.inputs)
      }
    }
    Err(_) => false
  }
}

///|
fn configure_module_search_paths(cfg : CliArgs) -> Unit {
  @lib.clear_module_search_paths()
  if cfg.module_search_paths.length() == 0 {
    @lib.set_module_search_paths(["."])
  } else {
    @lib.set_module_search_paths(cfg.module_search_paths)
  }
}

///|
fn execute_cli(
  args : Array[String],
  stdin_text : String,
  emit : (CliArgs, @lib.Value) -> Unit,
) -> CliExecutionResult {
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else {
    return {
      stderr_lines: ["jqx: error: " + parsed.unwrap_err(), usage_summary_line()],
      halt_message: None,
      exit_code: Some(2),
    }
  }
  configure_module_search_paths(cfg)
  let compiled_result = try @lib.compile(cfg.filter) catch {
    err => Err(err.to_string())
  } noraise {
    compiled => Ok(compiled)
  }
  guard compiled_result is Ok(compiled) else {
    return {
      stderr_lines: render_error_lines(compiled_result.unwrap_err()),
      halt_message: None,
      exit_code: Some(3),
    }
  }
  let last_output : Array[@lib.Value?] = [None]
  let stderr_lines = []
  let halted : Array[(Int32, String?)?] = [None]
  let stopped = [false]
  let input_exit_code : Array[Int32?] = [None]
  let fatal_open_error : Array[String?] = [None]
  let fatal_open_error_reported = [false]
  let had_error = [false]
  let feed = CliInputFeed::make(cfg, stdin_text)
  let input_origin = fn() { feed.input_origin() }
  fn flush_warnings() {
    for warning in feed.take_warnings() {
      stderr_lines.push(
        "jqx: ignoring parse error: " + warning + " (need RS to resync)",
      )
    }
  }
  fn report_open_error(message : String) {
    stderr_lines.push(format_error_message(message))
    input_exit_code[0] = Some(2)
    stopped[0] = true
  }
  fn finish_open_error() {
    match fatal_open_error[0] {
      Some(message) =>
        if fatal_open_error_reported[0] {
          input_exit_code[0] = Some(2)
          stopped[0] = true
        } else {
          report_open_error(message)
        }
      None => ()
    }
  }
  fn run_one(input : @lib.Value) {
    let next_input = fn() -> Result[@lib.Value?, String] {
      let next_result : Result[@lib.Value?, String] = try
        Ok(feed.next_value(explicit=true))
      catch {
        ParseMessage(message) => Err(message)
      } noraise {
        value => value
      }
      flush_warnings()
      match next_result {
        Ok(value) =>
          match feed.open_error_message() {
            Some(message) => {
              fatal_open_error[0] = Some(message)
              Err(message)
            }
            None => Ok(value)
          }
        Err(err) => Err(err.to_string())
      }
    }
    let (values, failure) = try
      @lib.execute_with_input(compiled, input, next_input, input_origin~)
    catch {
      err => (@lib.eval_error_outputs(err), Some(err))
    } noraise {
      values => (values, None)
    }
    let mut invalid_output = false
    for value in values {
      if cfg.raw_zero && value is String(s) && s.contains("\u0000") {
        stderr_lines.push(
          format_error_message(
            "Cannot dump a string containing NUL with --raw-output0 option",
          ),
        )
        invalid_output = true
        had_error[0] = true
        break
      }
      last_output[0] = Some(value)
      emit(cfg, value)
    }
    if invalid_output {
      return
    }
    match failure {
      Some(HaltSignal(code, message, _)) => {
        let halt_message = match message {
          JNull => None
          String(s) => Some(s)
          _ => Some(message.to_json_string() + "\n")
        }
        halted[0] = Some((code, halt_message))
        stopped[0] = true
      }
      Some(err) => {
        had_error[0] = true
        let message = @lib.eval_error_message(err)
        if fatal_open_error[0] is Some(open_message) && message == open_message {
          fatal_open_error_reported[0] = true
        }
        for
          line in render_error_lines(message, filename=feed.current_filename()) {
          stderr_lines.push(line)
        }
      }
      None => ()
    }
  }
  if cfg.no_input {
    run_one(@lib.Value::null())
    finish_open_error()
  } else {
    while !stopped[0] {
      let next_result : Result[@lib.Value?, String] = try
        Ok(feed.next_value())
      catch {
        ParseMessage(message) => Err(message)
      } noraise {
        value => value
      }
      flush_warnings()
      match next_result {
        Ok(None) =>
          match feed.open_error_message() {
            Some(message) => {
              report_open_error(message)
              break
            }
            None => break
          }
        Ok(Some(input)) => {
          run_one(input)
          finish_open_error()
          if stopped[0] {
            break
          }
        }
        Err(err) => {
          had_error[0] = true
          for
            line in render_error_lines(
              err.to_string(),
              filename=feed.current_filename(),
            ) {
            stderr_lines.push(line)
          }
          break
        }
      }
    }
  }
  match halted[0] {
    Some((code, halt_message)) =>
      { stderr_lines, halt_message, exit_code: Some(code), }
    None => {
      let exit_code = match input_exit_code[0] {
        Some(code) => Some(code)
        None =>
          if had_error[0] {
            Some(5)
          } else if cfg.exit_status {
            Some(compute_exit_status(last_output[0]))
          } else {
            None
          }
      }
      { stderr_lines, halt_message: None, exit_code, }
    }
  }
}

///|
fn split_error_lines(msg : String) -> Array[String] {
  let out = []
  let mut start = 0
  for i in 0..<msg.length() {
    let ch = msg.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '\n' {
      out.push(msg.exact_view(start~, end=i).to_owned())
      start = i + 1
    }
  }
  out.push(msg.exact_view(start~).to_owned())
  out
}

///|
fn format_error_message(msg : String, filename~ : String = "<stdin>") -> String {
  let marker = " at line "
  let marker2 = ", column "
  match msg.find(marker) {
    Some(i) => {
      let start_line = i + marker.length()
      let rest = msg.exact_view(start=start_line)
      match rest.find(marker2) {
        Some(j) => {
          let line_part = msg
            .exact_view(start=start_line, end=start_line + j)
            .to_owned()
          let start_col = start_line + j + marker2.length()
          let col_part = msg.exact_view(start=start_col).to_owned()
          let parsed_line = try @string.parse_int(line_part) catch {
            _ => None
          } noraise {
            line => Some(line)
          }
          let parsed_col = try @string.parse_int(col_part) catch {
            _ => None
          } noraise {
            col => Some(col)
          }
          match (parsed_line, parsed_col) {
            (Some(line), Some(col)) => {
              let base = msg.exact_view(start=0, end=i).to_owned()
              return "jqx: error (at " +
                filename +
                ":" +
                line.to_string() +
                ":" +
                col.to_string() +
                "): " +
                base
            }
            _ => ()
          }
        }
        None => ()
      }
    }
    None => ()
  }
  "jqx: error: " + msg
}

///|
fn compute_exit_status(last_output : @lib.Value?) -> Int32 {
  match last_output {
    None => 4
    Some(JFalse | JNull) => 1
    Some(_) => 0
  }
}
