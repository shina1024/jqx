///|
priv struct CliExecutionResult {
  stdout_text : String?
  stderr_lines : Array[String]
  halt_message : String?
  exit_code : Int32?
}

///|
fn usage_summary_line() -> String {
  "Usage: jqx [options] [\"<filter>\"] [FILE...]"
}

///|
fn cli_option_error_footer_lines() -> Array[String] {
  [
    "Use jqx --help for help with command-line options,", "or see the jq manpage, or online docs at https://jqlang.org",
  ]
}

///|
fn cli_option_error_lines(message : String) -> Array[String] {
  let out = if message.has_prefix("-L takes a parameter") {
    [message]
  } else {
    ["jqx: " + message]
  }
  for line in cli_option_error_footer_lines() {
    out.push(line)
  }
  out
}

///|
fn cli_help_text() -> String {
  "jqx - commandline JSON processor [version " +
  cli_version() +
  "]\n\n" +
  "Usage:\tjqx [options] <jq filter> [file...]\n" +
  "\tjqx [options] --args <jq filter> [strings...]\n" +
  "\tjqx [options] --jsonargs <jq filter> [JSON_TEXTS...]\n\n" +
  "Command options:\n" +
  "  -n, --null-input          use `null` as the single input value;\n" +
  "  -R, --raw-input           read each line as string instead of JSON;\n" +
  "  -s, --slurp               read all inputs into an array and use it as\n" +
  "                            the single input value;\n" +
  "  -c, --compact-output      compact instead of pretty-printed output;\n" +
  "  -r, --raw-output          output strings without escapes and quotes;\n" +
  "      --raw-output0         implies -r and output NUL after each output;\n" +
  "  -j, --join-output         implies -r and output without newline after\n" +
  "                            each output;\n" +
  "  -a, --ascii-output        output strings by only ASCII characters\n" +
  "                            using escape sequences;\n" +
  "  -S, --sort-keys           sort keys of each object on output;\n" +
  "  -C, --color-output        colorize JSON output;\n" +
  "  -M, --monochrome-output   disable colored output;\n" +
  "      --tab                 use tabs for indentation;\n" +
  "      --indent n            use n spaces for indentation (max 7 spaces);\n" +
  "      --unbuffered          flush output stream after each output;\n" +
  "      --stream              parse the input value in streaming fashion;\n" +
  "      --stream-errors       implies --stream and report parse error as\n" +
  "                            an array;\n" +
  "      --seq                 parse input/output as application/json-seq;\n" +
  "  -f, --from-file           load the filter from a file;\n" +
  "  -L, --library-path dir    search modules from the directory;\n" +
  "      --arg name value      set $name to the string value;\n" +
  "      --argjson name value  set $name to the JSON value;\n" +
  "      --slurpfile name file set $name to an array of JSON values read\n" +
  "                            from the file;\n" +
  "      --rawfile name file   set $name to string contents of file;\n" +
  "      --args                consume remaining arguments as positional\n" +
  "                            string values;\n" +
  "      --jsonargs            consume remaining arguments as positional\n" +
  "                            JSON values;\n" +
  "  -e, --exit-status         set exit status code based on the output;\n" +
  "  -b, --binary              open input/output streams in binary mode;\n" +
  "  -V, --version             show the version;\n" +
  "      --build-configuration show jqx's build configuration;\n" +
  "  -h, --help                show the help;\n" +
  "  --                        terminates argument processing;\n\n" +
  "Named arguments are also available as $ARGS.named[], while\n" +
  "positional arguments are available as $ARGS.positional[].\n"
}

///|
fn cli_help_text_lines() -> Array[String] {
  let text = cli_help_text()
  let out = []
  let mut start = 0
  for i in 0..<text.length() {
    if text.unsafe_get(i).to_int().unsafe_to_char() == '\n' {
      out.push(text.exact_view(start~, end=i).to_owned())
      start = i + 1
    }
  }
  if start < text.length() {
    out.push(text.exact_view(start~).to_owned())
  }
  out
}

///|
fn with_jq_colors_warning(
  lines : Array[String],
  jq_colors_ok : Bool,
) -> Array[String] {
  if jq_colors_ok {
    return lines
  }
  let out = ["Failed to set $JQ_COLORS"]
  for line in lines {
    out.push(line)
  }
  out
}

///|
fn cli_compile_host() -> @lib.CompileHost {
  let host = @lib.CompileHost::default()
    .with_module_loader(@lib.filesystem_module_loader())
    .with_data_loader(@lib.filesystem_data_loader())
  match cli_home_dir() {
    Some(home) => host.with_home_dir(home)
    None => host
  }
}

///|
fn cli_prepare_io(args : Array[String]) -> Unit {
  match parse_cli_args(args) {
    Ok(cfg) => if cfg.binary { cli_set_binary_mode() }
    Err(_) => ()
  }
}

///|
fn module_origin_dir(argv0 : String) -> String {
  let mut last_sep = -1
  for i in 0..<argv0.length() {
    let ch = argv0.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '/' || ch == '\\' {
      last_sep = i
    }
  }
  if last_sep < 0 {
    return "."
  }
  if last_sep == 0 {
    return argv0.exact_view(start=0, end=1).to_owned()
  }
  if last_sep == 2 && argv0.unsafe_get(1).to_int().unsafe_to_char() == ':' {
    return argv0.exact_view(start=0, end=3).to_owned()
  }
  argv0.exact_view(start=0, end=last_sep).to_owned()
}

///|
fn cli_path_is_absolute(path : String) -> Bool {
  if path.length() == 0 {
    return false
  }
  let first = path.unsafe_get(0).to_int().unsafe_to_char()
  if first == '/' || first == '\\' {
    return true
  }
  if path.length() >= 2 &&
    first is ('A'..<='Z' | 'a'..<='z') &&
    path.unsafe_get(1).to_int().unsafe_to_char() == ':' {
    return true
  }
  false
}

///|
fn cli_normalize_drive_path(path : String) -> String {
  if path.length() < 2 || path.unsafe_get(1).to_int().unsafe_to_char() != ':' {
    return path
  }
  let buf = StringBuilder()
  for ch in path {
    if ch == '/' {
      buf.write_char('\\')
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn cli_path_has_backslash(path : String) -> Bool {
  for ch in path {
    if ch == '\\' {
      return true
    }
  }
  false
}

///|
fn cli_join_path(base : String, relative : String) -> String {
  let mut rel = relative
  while rel.has_prefix("./") {
    rel = rel.exact_view(start=2).to_owned()
  }
  if rel == "." || rel.length() == 0 {
    return base
  }
  if base == "." || base.length() == 0 {
    return rel
  }
  if base.has_suffix("/") || base.has_suffix("\\") {
    base + rel
  } else {
    let sep = if cli_path_has_backslash(base) { "\\" } else { "/" }
    base + sep + rel
  }
}

///|
fn cli_resolve_path(path : String, cwd : String) -> String {
  if cli_path_is_absolute(path) {
    cli_normalize_drive_path(path)
  } else {
    cli_normalize_drive_path(cli_join_path(cwd, path))
  }
}

///|
fn cli_jq_search_list(cfg : CliArgs, cwd : String) -> Array[String] {
  if cfg.module_search_paths.length() == 0 {
    ["~/.jq", "$ORIGIN/../lib/jq", "$ORIGIN/../lib"]
  } else {
    let out = []
    for path in cfg.module_search_paths {
      out.push(cli_resolve_path(path, cwd))
    }
    out
  }
}

///|
fn cli_prog_origin(cfg : CliArgs, cwd : String) -> String {
  match cfg.filter_file {
    Some(path) =>
      cli_normalize_drive_path(module_origin_dir(cli_resolve_path(path, cwd)))
    None => cwd
  }
}

///|
fn cli_module_search_paths(
  cfg : CliArgs,
  argv0 : String,
  home : String?,
) -> Array[String] {
  let out = ["."]
  if cfg.module_search_paths.length() == 0 {
    match home {
      Some(home) => out.push(home + "/.jq")
      None => ()
    }
    let origin = module_origin_dir(argv0)
    out.push(origin + "/../lib/jq")
    out.push(origin + "/../lib")
  } else {
    for path in cfg.module_search_paths {
      out.push(path)
    }
  }
  out
}

///|
fn cli_home_dir() -> String? {
  match @env.get_env_var("HOME") {
    Some(home) => Some(home)
    None =>
      match @env.get_env_var("USERPROFILE") {
        Some(profile) => Some(profile)
        None =>
          match @env.get_env_var("HOMEPATH") {
            Some(path) =>
              match @env.get_env_var("HOMEDRIVE") {
                Some(drive) => Some(drive + path)
                None => Some(path)
              }
            None => None
          }
      }
  }
}

///|
fn configure_module_search_paths(cfg : CliArgs, argv0~ : String = "") -> Unit {
  @lib.clear_module_search_paths()
  @lib.set_module_search_paths(
    cli_module_search_paths(cfg, argv0, cli_home_dir()),
  )
}

///|
fn cli_should_print_usage(cfg : CliArgs, stdin_is_tty : Bool) -> Bool {
  (cfg.from_file && !cfg.filter_provided) ||
  (!cfg.filter_provided && stdin_is_tty)
}

///|
fn execute_cli(
  args : Array[String],
  stdin_text : String,
  emit : (CliFormat, @lib.Value) -> Unit,
  stream_stdin~ : Bool = false,
  stderr_sink? : (String) -> Unit,
) -> CliExecutionResult {
  execute_cli_with_tty(
    args,
    stdin_text,
    emit,
    stream_stdin,
    stderr_sink,
    cli_stdin_is_tty(),
    cli_stdout_is_tty(),
  )
}

///|
fn execute_cli_with_tty(
  args : Array[String],
  stdin_text : String,
  emit : (CliFormat, @lib.Value) -> Unit,
  stream_stdin : Bool,
  stderr_sink : ((String) -> Unit)?,
  stdin_is_tty : Bool,
  stdout_is_tty : Bool,
) -> CliExecutionResult {
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else {
    return {
      stdout_text: None,
      stderr_lines: cli_option_error_lines(parsed.unwrap_err()),
      halt_message: None,
      exit_code: Some(cli_fault_exit_code(Usage)),
    }
  }
  if cfg.show_help {
    return {
      stdout_text: Some(cli_help_text()),
      stderr_lines: [],
      halt_message: None,
      exit_code: Some(cli_exit_ok),
    }
  }
  if cfg.show_version {
    return {
      stdout_text: Some("jqx-" + cli_version() + "\n"),
      stderr_lines: [],
      halt_message: None,
      exit_code: Some(cli_exit_ok),
    }
  }
  if cfg.build_configuration {
    return {
      stdout_text: Some("--moonbit\n"),
      stderr_lines: [],
      halt_message: None,
      exit_code: Some(cli_exit_ok),
    }
  }
  if cfg.from_file && !cfg.filter_provided {
    return {
      stdout_text: None,
      stderr_lines: cli_help_text_lines(),
      halt_message: None,
      exit_code: Some(cli_fault_exit_code(Usage)),
    }
  }
  if cli_should_print_usage(cfg, stdin_is_tty) {
    return {
      stdout_text: None,
      stderr_lines: [usage_summary_line()],
      halt_message: None,
      exit_code: Some(cli_fault_exit_code(Usage)),
    }
  }
  let named = match resolve_cli_named_args(cfg.named_args) {
    Ok(values) => values
    Err(UsageError(message)) =>
      return {
        stdout_text: None,
        stderr_lines: cli_option_error_lines(message),
        halt_message: None,
        exit_code: Some(cli_fault_exit_code(Usage)),
      }
    Err(PlainError(message)) =>
      return {
        stdout_text: None,
        stderr_lines: ["jqx: " + message],
        halt_message: None,
        exit_code: Some(cli_fault_exit_code(Usage)),
      }
  }
  let positional = match resolve_cli_positional_args(cfg.positional_args) {
    Ok(values) => values
    Err(UsageError(message)) =>
      return {
        stdout_text: None,
        stderr_lines: cli_option_error_lines(message),
        halt_message: None,
        exit_code: Some(cli_fault_exit_code(Usage)),
      }
    Err(PlainError(message)) =>
      return {
        stdout_text: None,
        stderr_lines: ["jqx: " + message],
        halt_message: None,
        exit_code: Some(cli_fault_exit_code(Usage)),
      }
  }
  let (color_palette, jq_colors_ok) = jq_colors_from_env()
  cfg.color_palette = color_palette
  let no_color_set = match @env.get_env_var("NO_COLOR") {
    Some(_) => true
    None => false
  }
  if cli_color_enabled(cfg, stdout_is_tty, no_color_set) {
    cfg.color_output = true
  }
  let format = CliFormat::from_args(cfg)
  let filter_text = match resolve_cli_filter(cfg) {
    Ok(text) => text
    Err(message) =>
      return {
        stdout_text: None,
        stderr_lines: with_jq_colors_warning(["jqx: " + message], jq_colors_ok),
        halt_message: None,
        exit_code: Some(cli_fault_exit_code(Io)),
      }
  }
  let argv0 = if args.length() > 0 { args[0] } else { "" }
  let sink = match stderr_sink {
    Some(write) => write
    None => fn(_ : String) { () }
  }
  let host = cli_runtime_host(cfg, argv0, named, positional, fn(chunk) {
    sink(chunk)
  })
  let initial_var_names = []
  for kv in named {
    initial_var_names.push(kv.0)
  }
  configure_module_search_paths(cfg, argv0~)
  let compiled_result : Result[@lib.CompiledFilter, @lib.FilterError] = try
    @lib.compile_with_initial_vars_and_host(
      filter_text,
      initial_var_names,
      cli_compile_host(),
    )
  catch {
    err => Err(err)
  } noraise {
    compiled => Ok(compiled)
  }
  guard compiled_result is Ok(compiled) else {
    return {
      stdout_text: None,
      stderr_lines: with_jq_colors_warning(
        render_compile_error(compiled_result.unwrap_err(), filter_text),
        jq_colors_ok,
      ),
      halt_message: None,
      exit_code: Some(cli_fault_exit_code(Compile)),
    }
  }
  let last_output : Array[@lib.Value?] = [None]
  let stderr_lines = if jq_colors_ok {
    []
  } else {
    ["Failed to set $JQ_COLORS"]
  }
  let halted : Array[(Int32, String?)?] = [None]
  let stopped = [false]
  let last_input_fault : Array[CliFaultKind?] = [None]
  let feed = CliInputFeed::make(cfg, stdin_text, stream_stdin~)
  let input_origin = fn() { feed.input_origin() }
  fn flush_warnings() {
    for warning in feed.take_warnings() {
      stderr_lines.push("jqx: ignoring parse error: " + warning)
    }
  }
  fn flush_open_errors() {
    for message in feed.take_open_errors() {
      stderr_lines.push(format_error_message(message))
      match last_input_fault[0] {
        Some(Io) => ()
        _ => last_input_fault[0] = Some(Io)
      }
    }
  }
  fn run_one(input : @lib.Value) {
    let parse_failure : Array[String?] = [None]
    let next_input = fn() -> Result[@lib.Value?, String] {
      let next_result : Result[@lib.Value?, String] = try
        Ok(feed.next_value(explicit=true))
      catch {
        ParseMessage(message) => Err(message)
      } noraise {
        value => value
      }
      flush_warnings()
      flush_open_errors()
      match next_result {
        Ok(value) => Ok(value)
        Err(err) => {
          parse_failure[0] = Some(err.to_string())
          Err(err.to_string())
        }
      }
    }
    let (values, failure) = try
      @lib.execute_with_input_host(
        compiled,
        input,
        next_input,
        host,
        input_origin~,
      )
    catch {
      err => (@lib.eval_error_outputs(err), Some(err))
    } noraise {
      values => (values, None)
    }
    let mut invalid_output = false
    for value in values {
      if format.zero && value is String(s) && s.contains("\u0000") {
        let (origin_file, origin_line) = feed.input_origin()
        stderr_lines.push(
          render_runtime_error(
            "Cannot dump a string containing NUL with --raw-output0 option",
            runtime_origin_location(origin_file, origin_line),
          ),
        )
        invalid_output = true
        match last_input_fault[0] {
          Some(Io) => ()
          _ => last_input_fault[0] = Some(Runtime)
        }
        break
      }
      last_output[0] = Some(value)
      emit(format, value)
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
        let fault = cli_eval_error_fault(err)
        match last_input_fault[0] {
          Some(Io) => ()
          _ => last_input_fault[0] = Some(fault)
        }
        let (message, not_a_string) = match err {
          Thrown(value) =>
            match value {
              String(s) => (s, false)
              _ => (value.to_json_string(), true)
            }
          _ => (@lib.eval_error_message(err), false)
        }
        let location = match parse_failure[0] {
          Some(parse_message) if parse_message == message =>
            if feed.last_error_origin_line() > 0 {
              " (at " +
              feed.current_filename() +
              ":" +
              feed.last_error_origin_line().to_string() +
              ")"
            } else {
              let (origin_file, origin_line) = feed.input_origin()
              runtime_origin_location(origin_file, origin_line)
            }
          _ => {
            let (origin_file, origin_line) = feed.input_origin()
            runtime_origin_location(origin_file, origin_line)
          }
        }
        stderr_lines.push(
          render_runtime_error(message, location, not_a_string~),
        )
      }
      None => ()
    }
  }
  if cfg.no_input {
    run_one(@lib.Value::null())
    flush_open_errors()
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
      flush_open_errors()
      match next_result {
        Ok(None) => break
        Ok(Some(input)) => {
          run_one(input)
          flush_open_errors()
          if stopped[0] || feed.had_open_error() {
            break
          }
        }
        Err(err) => {
          match last_input_fault[0] {
            Some(Io) => ()
            _ => last_input_fault[0] = Some(Parse)
          }
          stderr_lines.push(render_parse_error(err.to_string()))
          break
        }
      }
    }
  }
  match halted[0] {
    Some((code, halt_message)) => {
      let exit_code = match last_input_fault[0] {
        Some(Io) => cli_fault_exit_code(Io)
        _ => code
      }
      {
        stdout_text: None,
        stderr_lines,
        halt_message,
        exit_code: Some(exit_code),
      }
    }
    None => {
      let exit_code = match last_input_fault[0] {
        Some(kind) => Some(cli_fault_exit_code(kind))
        None =>
          if cfg.exit_status {
            Some(compute_exit_status(last_output[0]))
          } else {
            None
          }
      }
      { stdout_text: None, stderr_lines, halt_message: None, exit_code, }
    }
  }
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
    None => cli_exit_no_output
    Some(JFalse | JNull) => cli_exit_false_or_null
    Some(_) => cli_exit_ok
  }
}
