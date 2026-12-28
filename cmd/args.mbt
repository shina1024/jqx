///|
priv enum CliNamedArg {
  NamedString(String, String)
  NamedJson(String, String)
  NamedSlurpFile(String, String)
  NamedRawFile(String, String)
}

///|
priv enum CliPositionalArg {
  PositionalString(String)
  PositionalJson(String)
}

///|
struct CliArgs {
  mut raw : Bool
  mut raw_zero : Bool
  mut join_output : Bool
  mut compact : Bool
  mut raw_input : Bool
  mut no_input : Bool
  mut exit_status : Bool
  mut slurp : Bool
  mut stream : Bool
  mut stream_errors : Bool
  mut seq : Bool
  mut ascii_output : Bool
  mut sort_keys : Bool
  mut color_output : Bool
  mut monochrome_output : Bool
  mut color_palette : @lib.JsonColorPalette?
  mut unbuffered : Bool
  mut binary : Bool
  mut indent : Int32
  module_search_paths : Array[String]
  mut filter : String
  mut filter_file : String?
  inputs : Array[String]
  named_args : Array[CliNamedArg]
  positional_args : Array[CliPositionalArg]
  mut show_version : Bool
  mut show_help : Bool
  mut build_configuration : Bool
}

///|
fn CliArgs::default() -> CliArgs {
  {
    raw: false,
    raw_zero: false,
    join_output: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    ascii_output: false,
    sort_keys: false,
    color_output: false,
    monochrome_output: false,
    color_palette: None,
    unbuffered: false,
    binary: false,
    indent: 2,
    module_search_paths: [],
    filter: ".",
    filter_file: None,
    inputs: [],
    named_args: [],
    positional_args: [],
    show_version: false,
    show_help: false,
    build_configuration: false,
  }
}

///|
fn read_cli_args() -> Array[String] {
  read_cli_args_internal()
}

///|
fn cli_version() -> String {
  "0.4.4"
}

///|
fn parse_indent_value(value : String) -> Result[Int32, String] {
  let parsed = try @string.parse_int(value) catch {
    _ => None
  } noraise {
    n => Some(n)
  }
  match parsed {
    Some(n) if n >= -1 && n <= 7 => Ok(n)
    _ => Err("--indent takes a number between -1 and 7")
  }
}

///|
fn cli_arg_is_optish(arg : String) -> Bool {
  if arg.length() < 2 || arg.unsafe_get(0) != '-' {
    return false
  }
  let second = arg.unsafe_get(1).to_int().unsafe_to_char()
  second == '-' ||
  (second >= 'A' && second <= 'Z') ||
  (second >= 'a' && second <= 'z')
}

///|
fn parse_cli_args(args : Array[String]) -> Result[CliArgs, String] {
  let cfg = CliArgs::default()
  let non_options : Array[(String, Int32)] = []
  // 0 = file operand, 1 = --args string, 2 = --jsonargs JSON text.
  let mut positional_mode = 0
  let mut stop_options = false
  let mut idx = 1
  while idx < args.length() {
    let a = args[idx]
    if stop_options || !cli_arg_is_optish(a) {
      non_options.push((a, positional_mode))
      idx += 1
      continue
    }
    if a == "--" {
      stop_options = true
      idx += 1
      continue
    }
    if a.has_prefix("--") {
      match a {
        "--null-input" => cfg.no_input = true
        "--raw-input" => cfg.raw_input = true
        "--slurp" => cfg.slurp = true
        "--compact-output" => cfg.compact = true
        "--raw-output" => cfg.raw = true
        "--raw-output0" => {
          cfg.raw = true
          cfg.raw_zero = true
        }
        "--join-output" => {
          cfg.raw = true
          cfg.join_output = true
        }
        "--ascii-output" => cfg.ascii_output = true
        "--sort-keys" => cfg.sort_keys = true
        "--color-output" => cfg.color_output = true
        "--monochrome-output" => cfg.monochrome_output = true
        "--tab" => {
          cfg.indent = -1
          cfg.compact = false
        }
        "--unbuffered" => cfg.unbuffered = true
        "--stream" => cfg.stream = true
        "--stream-errors" => {
          cfg.stream = true
          cfg.stream_errors = true
        }
        "--seq" => cfg.seq = true
        "--args" => positional_mode = 1
        "--jsonargs" => positional_mode = 2
        "--exit-status" => cfg.exit_status = true
        "--binary" => cfg.binary = true
        "--version" => cfg.show_version = true
        "--build-configuration" => cfg.build_configuration = true
        "--help" => cfg.show_help = true
        "--indent" => {
          idx += 1
          if idx >= args.length() {
            return Err("--indent takes one parameter")
          }
          match parse_indent_value(args[idx]) {
            Ok(value) => {
              cfg.indent = value
              cfg.compact = false
            }
            Err(message) => return Err(message)
          }
        }
        "--from-file" => {
          idx += 1
          if idx >= args.length() {
            return Err("missing argument for -f")
          }
          if cfg.filter_file is None {
            cfg.filter_file = Some(args[idx])
          }
        }
        "--library-path" => {
          idx += 1
          if idx >= args.length() {
            return Err("missing argument for -L")
          }
          cfg.module_search_paths.push(args[idx])
        }
        "--arg" => {
          if idx + 2 >= args.length() {
            return Err("--arg takes two parameters (e.g. --arg varname value)")
          }
          cfg.named_args.push(NamedString(args[idx + 1], args[idx + 2]))
          idx += 2
        }
        "--argjson" => {
          if idx + 2 >= args.length() {
            return Err(
              "--argjson takes two parameters (e.g. --argjson varname text)",
            )
          }
          cfg.named_args.push(NamedJson(args[idx + 1], args[idx + 2]))
          idx += 2
        }
        "--slurpfile" => {
          if idx + 2 >= args.length() {
            return Err(
              "--slurpfile takes two parameters (e.g. --slurpfile varname file)",
            )
          }
          cfg.named_args.push(NamedSlurpFile(args[idx + 1], args[idx + 2]))
          idx += 2
        }
        "--rawfile" => {
          if idx + 2 >= args.length() {
            return Err(
              "--rawfile takes two parameters (e.g. --rawfile varname file)",
            )
          }
          cfg.named_args.push(NamedRawFile(args[idx + 1], args[idx + 2]))
          idx += 2
        }
        _ => return Err("unknown option: " + a)
      }
      idx += 1
      continue
    }
    // Short option cluster: -rc, -nR, -Ldir, -f FILE, etc.
    let mut pos = 1
    while pos < a.length() {
      let ch = a.unsafe_get(pos).to_int().unsafe_to_char()
      match ch {
        'n' => cfg.no_input = true
        'R' => cfg.raw_input = true
        's' => cfg.slurp = true
        'c' => cfg.compact = true
        'r' => cfg.raw = true
        'j' => {
          cfg.raw = true
          cfg.join_output = true
        }
        'a' => cfg.ascii_output = true
        'S' => cfg.sort_keys = true
        'C' => cfg.color_output = true
        'M' => cfg.monochrome_output = true
        'e' => cfg.exit_status = true
        'b' => cfg.binary = true
        'V' => cfg.show_version = true
        'h' => cfg.show_help = true
        'L' => {
          let rest = a.exact_view(start=pos + 1).to_owned()
          if rest.length() > 0 {
            cfg.module_search_paths.push(rest)
          } else {
            idx += 1
            if idx >= args.length() {
              return Err("missing argument for -L")
            }
            cfg.module_search_paths.push(args[idx])
          }
          pos = a.length()
          continue
        }
        'f' => {
          idx += 1
          if idx >= args.length() {
            return Err("missing argument for -f")
          }
          if cfg.filter_file is None {
            cfg.filter_file = Some(args[idx])
          }
          pos = a.length()
          continue
        }
        _ => return Err("unknown option: -" + ch.to_string())
      }
      pos += 1
    }
    idx += 1
  }
  let mut start = 0
  if cfg.filter_file is None && non_options.length() > 0 {
    cfg.filter = non_options[0].0
    start = 1
  }
  for i in start..<non_options.length() {
    let (value, mode) = non_options[i]
    if mode == 1 {
      cfg.positional_args.push(PositionalString(value))
    } else if mode == 2 {
      cfg.positional_args.push(PositionalJson(value))
    } else {
      cfg.inputs.push(value)
    }
  }
  Ok(cfg)
}
