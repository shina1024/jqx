///|
struct CliArgs {
  raw : Bool
  raw_zero : Bool
  compact : Bool
  raw_input : Bool
  no_input : Bool
  exit_status : Bool
  slurp : Bool
  stream : Bool
  seq : Bool
  module_search_paths : Array[String]
  filter : String
  input : String?
}

///|
fn read_cli_args() -> Array[String] {
  read_cli_args_internal()
}

///|
fn parse_cli_args(args : Array[String]) -> Result[CliArgs, String] {
  let mut raw = false
  let mut raw_zero = false
  let mut compact = false
  let mut raw_input = false
  let mut no_input = false
  let mut exit_status = false
  let mut slurp = false
  let mut stream = false
  let mut seq = false
  let module_search_paths = []
  let mut idx = 1
  while idx < args.length() {
    let a = args[idx]
    if a == "--" {
      idx += 1
      break
    }
    if a == "-r" || a == "--raw-output0" {
      raw_zero = raw_zero || a == "--raw-output0"
      raw = true
      idx += 1
      continue
    }
    if a == "-R" {
      raw_input = true
      idx += 1
      continue
    }
    if a == "-n" {
      no_input = true
      idx += 1
      continue
    }
    if a == "-e" {
      exit_status = true
      idx += 1
      continue
    }
    if a == "-s" {
      slurp = true
      idx += 1
      continue
    }
    if a == "--stream" {
      stream = true
      idx += 1
      continue
    }
    if a == "--seq" {
      seq = true
      idx += 1
      continue
    }
    if a == "-c" {
      compact = true
      idx += 1
      continue
    }
    if a == "-L" {
      idx += 1
      if idx >= args.length() {
        return Err("missing argument for -L")
      }
      module_search_paths.push(args[idx])
      idx += 1
      continue
    }
    if a.length() > 2 && a.has_prefix("-L") {
      module_search_paths.push(a.exact_view(start=2).to_owned())
      idx += 1
      continue
    }
    if a.has_prefix("-") {
      return Err("unknown option: " + a)
    }
    break
  }
  if idx >= args.length() {
    return Ok({
      raw,
      raw_zero,
      compact,
      raw_input,
      no_input,
      exit_status,
      slurp,
      stream,
      seq,
      module_search_paths,
      filter: ".",
      input: None,
    })
  }
  let filter = args[idx]
  idx += 1
  if no_input {
    if idx < args.length() {
      return Err("input is not allowed with -n")
    }
    return Ok({
      raw,
      raw_zero,
      compact,
      raw_input,
      no_input,
      exit_status,
      slurp,
      stream,
      seq,
      module_search_paths,
      filter,
      input: None,
    })
  }
  let input = if idx < args.length() {
    let value = args[idx]
    idx += 1
    if idx < args.length() {
      return Err("too many arguments")
    }
    Some(value)
  } else {
    None
  }
  Ok({
    raw,
    raw_zero,
    compact,
    raw_input,
    no_input,
    exit_status,
    slurp,
    stream,
    seq,
    module_search_paths,
    filter,
    input,
  })
}
