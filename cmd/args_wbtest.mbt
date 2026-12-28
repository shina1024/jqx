///|
// Source under test: cmd/args.mbt

///|
fn cfg_inputs_match(cfg : CliArgs, expected : Array[String]) -> Bool {
  if cfg.inputs.length() != expected.length() {
    return false
  }
  for i in 0..<expected.length() {
    if cfg.inputs[i] != expected[i] {
      return false
    }
  }
  true
}

///|
test "parse args -n" {
  let args = ["jqx", "-n", "."]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.no_input, true)
  @debug.assert_eq(cfg.raw_input, false)
  @debug.assert_eq(cfg.exit_status, false)
  @debug.assert_eq(cfg.slurp, false)
  @debug.assert_eq(cfg.module_search_paths, [])
  @debug.assert_eq(cfg.filter, ".")
  @debug.assert_eq(cfg_inputs_match(cfg, []), true)
}

///|
test "parse args input" {
  let args = ["jqx", ".foo", "{\"foo\":1}"]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.no_input, false)
  @debug.assert_eq(cfg.raw_input, false)
  @debug.assert_eq(cfg.exit_status, false)
  @debug.assert_eq(cfg.slurp, false)
  @debug.assert_eq(cfg.module_search_paths, [])
  @debug.assert_eq(cfg.filter, ".foo")
  @debug.assert_eq(cfg_inputs_match(cfg, ["{\"foo\":1}"]), true)
}

///|
test "parse args -e" {
  let args = ["jqx", "-e", ".foo", "{\"foo\":1}"]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.exit_status, true)
  @debug.assert_eq(cfg.raw_input, false)
  @debug.assert_eq(cfg.no_input, false)
  @debug.assert_eq(cfg.slurp, false)
  @debug.assert_eq(cfg.filter, ".foo")
  @debug.assert_eq(cfg_inputs_match(cfg, ["{\"foo\":1}"]), true)
}

///|
test "parse args -e with -n" {
  let args = ["jqx", "-e", "-n", "."]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.exit_status, true)
  @debug.assert_eq(cfg.raw_input, false)
  @debug.assert_eq(cfg.no_input, true)
  @debug.assert_eq(cfg.slurp, false)
  @debug.assert_eq(cfg.filter, ".")
  @debug.assert_eq(cfg_inputs_match(cfg, []), true)
}

///|
test "parse args -s" {
  let args = ["jqx", "-s", ".", "1"]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.slurp, true)
  @debug.assert_eq(cfg.raw_input, false)
  @debug.assert_eq(cfg.no_input, false)
  @debug.assert_eq(cfg.filter, ".")
  @debug.assert_eq(cfg_inputs_match(cfg, ["1"]), true)
}

///|
test "parse args --stream" {
  let args = ["jqx", "--stream", "-c", "."]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.stream, true)
  @debug.assert_eq(cfg.compact, true)
  @debug.assert_eq(cfg.filter, ".")
}

///|
test "parse args --seq" {
  let args = ["jqx", "--seq", "-c", "."]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.seq, true)
  @debug.assert_eq(cfg.compact, true)
  @debug.assert_eq(cfg.filter, ".")
}

///|
test "parse args -s with -n" {
  let args = ["jqx", "-s", "-n", "."]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.slurp, true)
  @debug.assert_eq(cfg.raw_input, false)
  @debug.assert_eq(cfg.no_input, true)
  @debug.assert_eq(cfg.filter, ".")
  @debug.assert_eq(cfg_inputs_match(cfg, []), true)
}

///|
test "parse args -R" {
  let args = ["jqx", "-R", "."]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.raw_input, true)
  @debug.assert_eq(cfg.raw, false)
  @debug.assert_eq(cfg.slurp, false)
  @debug.assert_eq(cfg.no_input, false)
  @debug.assert_eq(cfg.filter, ".")
  @debug.assert_eq(cfg_inputs_match(cfg, []), true)
}

///|
test "parse args -R -s" {
  let args = ["jqx", "-R", "-s", "."]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.raw_input, true)
  @debug.assert_eq(cfg.slurp, true)
  @debug.assert_eq(cfg.no_input, false)
  @debug.assert_eq(cfg.filter, ".")
}

///|
test "parse args -R with -n" {
  let args = ["jqx", "-R", "-n", "."]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.raw_input, true)
  @debug.assert_eq(cfg.no_input, true)
  @debug.assert_eq(cfg_inputs_match(cfg, []), true)
}

///|
test "parse args unknown option" {
  let args = ["jqx", "-z", "."]
  let parsed = parse_cli_args(args)
  guard parsed is Err(_) else { fail("expected Err") }
}

///|
test "parse args treats non-optish dash arguments as filters" {
  guard parse_cli_args(["jqx", "-n", "-1"]) is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.no_input, true)
  @debug.assert_eq(cfg.filter, "-1")
  guard parse_cli_args(["jqx", "-n", "-."]) is Ok(cfg2) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg2.filter, "-.")
}

///|
test "parse args -n with input" {
  let args = ["jqx", "-n", ".", "1"]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.no_input, true)
  @debug.assert_eq(cfg_inputs_match(cfg, ["1"]), true)
}

///|
test "parse args multiple inputs" {
  let args = ["jqx", ".", "1", "2"]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.filter, ".")
  @debug.assert_eq(cfg_inputs_match(cfg, ["1", "2"]), true)
}

///|
test "parse args stdin operand" {
  let args = ["jqx", "-c", ".", "-"]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.compact, true)
  @debug.assert_eq(cfg_inputs_match(cfg, ["-"]), true)
}

///|
test "parse args -L paths" {
  let args = ["jqx", "-L", "modules", "-Llib", "."]
  let parsed = parse_cli_args(args)
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.module_search_paths, ["modules", "lib"])
  @debug.assert_eq(cfg.filter, ".")
}

///|
test "parse args -L missing value" {
  let args = ["jqx", "-L"]
  let parsed = parse_cli_args(args)
  guard parsed is Err(msg) &&
    msg == "-L takes a parameter: (e.g. -L /search/path or -L/search/path)" else {
    fail("expected missing argument error for -L")
  }
}

///|
test "parse args defaults to identity when no expression is provided" {
  guard parse_cli_args(["jqx"]) is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.filter, ".")
  @debug.assert_eq(cfg.compact, false)
}

///|
test "parse args respects -- option terminator" {
  let parsed = parse_cli_args(["jqx", "--", ".foo", "1"])
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.filter, ".foo")
  @debug.assert_eq(cfg_inputs_match(cfg, ["1"]), true)
}

///|
test "parse args -r and -c are accepted" {
  let parsed = parse_cli_args(["jqx", "-r", "-c", ".", "\"x\""])
  guard parsed is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cfg.raw, true)
  @debug.assert_eq(cfg.compact, true)
  @debug.assert_eq(cfg.filter, ".")
  @debug.assert_eq(cfg_inputs_match(cfg, ["\"x\""]), true)
}

///|
test "parse args defaults to identity after options" {
  guard parse_cli_args(["jqx", "-r", "-c"]) is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.filter, ".")
  @debug.assert_eq(cfg.raw, true)
  @debug.assert_eq(cfg.compact, true)
}

///|
test "parse args supports combined short flags and long aliases" {
  guard parse_cli_args([
      "jqx", "-nRsc", "--raw-output", "--ascii-output", "--sort-keys", "--color-output",
      "--monochrome-output", "--tab", "--unbuffered", "--binary", "--null-input",
    ])
    is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.no_input, true)
  @debug.assert_eq(cfg.raw_input, true)
  @debug.assert_eq(cfg.slurp, true)
  // `--tab` after `-c` re-enables pretty output, matching jq 1.8.2.
  @debug.assert_eq(cfg.compact, false)
  @debug.assert_eq(cfg.raw, true)
  @debug.assert_eq(cfg.ascii_output, true)
  @debug.assert_eq(cfg.sort_keys, true)
  @debug.assert_eq(cfg.color_output, true)
  @debug.assert_eq(cfg.monochrome_output, true)
  @debug.assert_eq(cfg.indent, -1)
  @debug.assert_eq(cfg.unbuffered, true)
  @debug.assert_eq(cfg.binary, true)
}

///|
test "parse args --indent validates the jq range" {
  guard parse_cli_args(["jqx", "--indent", "0", "."]) is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.indent, 0)
  guard parse_cli_args(["jqx", "--indent", "-1", "."]) is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.indent, -1)
  guard parse_cli_args(["jqx", "--indent", "7", "."]) is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.indent, 7)
  guard parse_cli_args(["jqx", "--indent", "8", "."]) is Err(_) else {
    fail("expected Err for indent 8")
  }
  guard parse_cli_args(["jqx", "--indent=2", "."]) is Err(_) else {
    fail("expected Err for --indent=2")
  }
}

///|
test "parse args --indent and --tab re-enable pretty output after -c" {
  guard parse_cli_args(["jqx", "-c", "--indent", "4", "."]) is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.compact, false)
  @debug.assert_eq(cfg.indent, 4)
  guard parse_cli_args(["jqx", "-c", "--tab", "."]) is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.compact, false)
  @debug.assert_eq(cfg.indent, -1)
  guard parse_cli_args(["jqx", "--indent", "4", "-c", "."]) is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.compact, true)
}

///|
test "parse args collects named and positional arguments" {
  guard parse_cli_args([
      "jqx", "-n", "--arg", "a", "x", "--argjson", "b", "1", "--args", "$ARGS", "p",
      "--jsonargs", "2", "q",
    ])
    is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.filter, "$ARGS")
  @debug.assert_eq(cfg.named_args.length(), 2)
  @debug.assert_eq(cfg.positional_args.length(), 3)
  match cfg.positional_args[0] {
    PositionalString(value) => @debug.assert_eq(value, "p")
    _ => fail("expected positional string")
  }
  match cfg.positional_args[1] {
    PositionalJson(value) => @debug.assert_eq(value, "2")
    _ => fail("expected positional JSON")
  }
  match cfg.positional_args[2] {
    PositionalJson(value) => @debug.assert_eq(value, "q")
    _ => fail("expected positional JSON")
  }
}

///|
test "parse args -f selects the first operand as the program file" {
  guard parse_cli_args([
      "jqx", ".", "-f", "first.jq", "--from-file", "second.jq", "data.json",
    ])
    is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.from_file, true)
  @debug.assert_eq(cfg.filter_provided, true)
  @debug.assert_eq(cfg.filter_file, Some("."))
  @debug.assert_eq(
    cfg_inputs_match(cfg, ["first.jq", "second.jq", "data.json"]),
    true,
  )
}

///|
test "parse args -f is a flag independent of option order" {
  guard parse_cli_args(["jqx", "-f", "-c", "add_ten.jq", "first.json"])
    is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.from_file, true)
  @debug.assert_eq(cfg.compact, true)
  @debug.assert_eq(cfg.filter_file, Some("add_ten.jq"))
  @debug.assert_eq(cfg_inputs_match(cfg, ["first.json"]), true)
  guard parse_cli_args(["jqx", "-fc", "add_ten.jq", "first.json"])
    is Ok(clustered) else {
    fail("expected Ok")
  }
  @debug.assert_eq(clustered.from_file, true)
  @debug.assert_eq(clustered.compact, true)
  @debug.assert_eq(clustered.filter_file, Some("add_ten.jq"))
  @debug.assert_eq(cfg_inputs_match(clustered, ["first.json"]), true)
}

///|
test "parse args repeated -f is idempotent" {
  guard parse_cli_args(["jqx", "-f", "add_ten.jq", "-f", "second.json"])
    is Ok(cfg) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg.filter_file, Some("add_ten.jq"))
  @debug.assert_eq(cfg_inputs_match(cfg, ["second.json"]), true)
  guard parse_cli_args(["jqx", "-f", "-f", "add_ten.jq"]) is Ok(cfg2) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cfg2.filter_file, Some("add_ten.jq"))
  @debug.assert_eq(cfg_inputs_match(cfg2, []), true)
}
