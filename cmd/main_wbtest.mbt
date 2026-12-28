///|
// Source under test: cmd/main.mbt, cmd/main_cli.mbt

///|
fn parse_cli_inputs(
  cfg : CliArgs,
  stdin_text : String,
) -> Array[@lib.Value] raise CliInputError {
  if cfg.no_input {
    return [@lib.Value::null()]
  }
  let out = []
  let feed = CliInputFeed::make(cfg, stdin_text)
  while true {
    match feed.next_value() {
      Some(value) => out.push(value)
      None => break
    }
  }
  out
}

///|
test "compute exit status" {
  @debug.assert_eq(compute_exit_status(None), 4)
  @debug.assert_eq(compute_exit_status(Some(@lib.Value::null())), 1)
  @debug.assert_eq(compute_exit_status(Some(@lib.Value::boolean(false))), 1)
  @debug.assert_eq(compute_exit_status(Some(@lib.Value::boolean(true))), 0)
  @debug.assert_eq(compute_exit_status(Some(@lib.Value::number(1.0))), 0)
}

///|
test "parse cli inputs json basic" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "{\"a\":1}")
  @debug.assert_eq(parsed, [
    @lib.Value::object({ "a": @lib.Value::number(1.0) }),
  ])
}

///|
test "parse cli inputs json stream accepts leading bom" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "\u{FEFF}\"byte order mark\"")
  @debug.assert_eq(parsed, [@lib.Value::string("byte order mark")])
}

///|
test "parse cli inputs json stream ndjson" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "1\n2\n3\n")
  @debug.assert_eq(parsed, [
    @lib.Value::number(1.0),
    @lib.Value::number(2.0),
    @lib.Value::number(3.0),
  ])
}

///|
test "parse cli inputs json stream whitespace separated" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "1 2")
  @debug.assert_eq(parsed, [@lib.Value::number(1.0), @lib.Value::number(2.0)])
}

///|
test "parse cli inputs json stream adjacent structured values" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "{}[]\"x\"")
  @debug.assert_eq(parsed, [
    @lib.Value::object(Map([])),
    @lib.Value::array([]),
    @lib.Value::string("x"),
  ])
}

///|
test "parse cli inputs json stream invalid scalar adjacency" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  guard (try parse_cli_inputs(cfg, "1-2") catch {
    _ => true
  } noraise {
    _ => false
  }) else {
    fail("expected parse error for invalid scalar adjacency")
  }
}

///|
test "parse cli inputs json empty stdin" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, " \n\t\r ")
  @debug.assert_eq(parsed, [])
}

///|
test "parse cli inputs json slurp single" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: true,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "{\"a\":1}")
  @debug.assert_eq(parsed, [
    @lib.Value::array([@lib.Value::object({ "a": @lib.Value::number(1.0) })]),
  ])
}

///|
test "parse cli inputs json slurp ndjson" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: true,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "1\n2\n3\n")
  @debug.assert_eq(parsed, [
    @lib.Value::array([
      @lib.Value::number(1.0),
      @lib.Value::number(2.0),
      @lib.Value::number(3.0),
    ]),
  ])
}

///|
test "parse cli inputs json slurp whitespace separated" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: true,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "1 2")
  @debug.assert_eq(parsed, [
    @lib.Value::array([@lib.Value::number(1.0), @lib.Value::number(2.0)]),
  ])
}

///|
test "parse cli inputs json slurp empty" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: true,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, " \n\t\r ")
  @debug.assert_eq(parsed, [@lib.Value::array([])])
}

///|
test "parse cli inputs no-input with slurp" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: true,
    exit_status: false,
    slurp: true,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "1\n2\n")
  @debug.assert_eq(parsed, [@lib.Value::null()])
}

///|
test "parse cli inputs raw lines" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "a\nb\n")
  @debug.assert_eq(parsed, [@lib.Value::string("a"), @lib.Value::string("b")])
}

///|
test "parse cli inputs raw lines keep empty records" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "a\n\nb\n")
  @debug.assert_eq(parsed, [
    @lib.Value::string("a"),
    @lib.Value::string(""),
    @lib.Value::string("b"),
  ])
}

///|
test "parse cli inputs raw lines preserve cr" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "a\r\nb\r\n")
  @debug.assert_eq(parsed, [
    @lib.Value::string("a\r"),
    @lib.Value::string("b\r"),
  ])
}

///|
test "parse cli inputs raw slurp" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: false,
    exit_status: false,
    slurp: true,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "a\nb\n")
  @debug.assert_eq(parsed, [@lib.Value::string("a\nb\n")])
}

///|
test "parse cli inputs raw no-input takes precedence" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: true,
    exit_status: false,
    slurp: true,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "a\n")
  @debug.assert_eq(parsed, [@lib.Value::null()])
}

///|
fn exit_code_matches(actual : Int32?, expected : Int32?) -> Bool {
  match (actual, expected) {
    (None, None) => true
    (Some(actual), Some(expected)) => actual == expected
    _ => false
  }
}

///|
test "format error message rewrites line and column" {
  @debug.assert_eq(
    format_error_message("Invalid number abc at line 3, column 14"),
    "jqx: error (at <stdin>:3:14): Invalid number abc",
  )
  @debug.assert_eq(
    format_error_message("Unexpected end of file"),
    "jqx: error: Unexpected end of file",
  )
}

///|
test "run cli defaults to identity when filter is missing" {
  let result = run_cli(["jqx"], "{\"foo\":1}")
  @debug.assert_eq(result.stdout_lines, ["{\n  \"foo\": 1\n}"])
  @debug.assert_eq(result.stderr_lines, [])
  @debug.assert_eq(exit_code_matches(result.exit_code, None), true)
}

///|
test "run cli usage text uses jqx command" {
  @debug.assert_eq(
    usage_summary_line(),
    "Usage: jqx [options] [\"<filter>\"] [FILE...]",
  )
}

///|
test "run cli reports option errors with jq footer" {
  let result = run_cli(["jqx", "-L"], "")
  @debug.assert_eq(result.stdout_lines, [])
  @debug.assert_eq(result.stderr_lines, [
    "-L takes a parameter: (e.g. -L /search/path or -L/search/path)", "Use jqx --help for help with command-line options,",
    "or see the jq manpage, or online docs at https://jqlang.org",
  ])
  @debug.assert_eq(exit_code_matches(result.exit_code, Some(2)), true)
}

///|
test "run cli reports missing modules as compile errors" {
  let result = run_cli(
    [
      "jqx", "-n", "-L", "cmd/testdata", "include \"definitely_missing_module_for_jqx_cli_test\"; .",
    ],
    "",
  )
  @debug.assert_eq(result.stdout_lines, [])
  @debug.assert_eq(result.stderr_lines, [
    "jqx: error: module not found: definitely_missing_module_for_jqx_cli_test", "",
    "jqx: 1 compile error",
  ])
  @debug.assert_eq(exit_code_matches(result.exit_code, Some(3)), true)
}

///|
test "run cli executes stdin input" {
  let result = run_cli(["jqx", ".foo"], "{\"foo\":1}")
  @debug.assert_eq(result.stdout_lines, ["1"])
  @debug.assert_eq(result.stderr_lines, [])
  @debug.assert_eq(exit_code_matches(result.exit_code, None), true)
}

///|
test "run cli supports input and inputs through one pull cursor" {
  let single = run_cli(["jqx", "-n", "input"], "1\n2\n")
  @debug.assert_eq(single.stdout_lines, ["1"])
  @debug.assert_eq(single.stderr_lines, [])
  @debug.assert_eq(exit_code_matches(single.exit_code, None), true)
  let all = run_cli(["jqx", "-n", "inputs"], "1\n2\n3\n")
  @debug.assert_eq(all.stdout_lines, ["1", "2", "3"])
  @debug.assert_eq(all.stderr_lines, [])
  let bounded = run_cli(
    ["jqx", "-c", "-n", "limit(2; inputs), input"],
    "1\n2\n3\n",
  )
  @debug.assert_eq(bounded.stdout_lines, ["1", "2", "3"])
  @debug.assert_eq(bounded.stderr_lines, [])
  let shared = run_cli(["jqx", "-c", ". as $x | input"], "1\n2\n3\n")
  @debug.assert_eq(shared.stdout_lines, ["2"])
  @debug.assert_eq(shared.stderr_lines, ["jqx: error (at <stdin>:3): break"])
  @debug.assert_eq(shared.exit_code, Some(5))
}

///|
test "run cli input follows raw input and slurp modes" {
  let raw = run_cli(["jqx", "-R", "-c", "-n", "inputs"], "a\nb\n")
  @debug.assert_eq(raw.stdout_lines, ["\"a\"", "\"b\""])
  @debug.assert_eq(raw.stderr_lines, [])
  let slurped = run_cli(["jqx", "-c", "-s", "-n", "input"], "1\n2\n")
  @debug.assert_eq(slurped.stdout_lines, ["[1,2]"])
  @debug.assert_eq(slurped.stderr_lines, [])
}

///|
test "run cli input reports eof and catchable parse errors" {
  let eof = run_cli(["jqx", "-n", "try input catch ."], "")
  @debug.assert_eq(eof.stdout_lines, ["\"break\""])
  @debug.assert_eq(eof.stderr_lines, [])
  let empty = run_cli(["jqx", "-n", "inputs"], "")
  @debug.assert_eq(empty.stdout_lines, [])
  @debug.assert_eq(empty.stderr_lines, [])
  let bad = run_cli(["jqx", "-n", "try input catch ."], "{bad}")
  @debug.assert_eq(bad.stderr_lines, [])
  @debug.assert_eq(bad.stdout_lines, [
    "\"Invalid numeric literal at line 1, column 5\"",
  ])
  let partial = run_cli(["jqx", "-n", "inputs"], "1\n{bad}\n")
  @debug.assert_eq(partial.stdout_lines, ["1"])
  @debug.assert_eq(partial.exit_code, Some(5))
  guard partial.stderr_lines.length() == 1 &&
    partial.stderr_lines[0].contains("Invalid numeric literal") else {
    fail("expected partial inputs output before parse error")
  }
  let caught_inputs = run_cli(
    ["jqx", "-c", "-n", "try inputs catch ."],
    "1\n{bad}\n",
  )
  @debug.assert_eq(caught_inputs.stderr_lines, [])
  @debug.assert_eq(caught_inputs.stdout_lines.length(), 2)
  @debug.assert_eq(caught_inputs.stdout_lines[0], "1")
  @debug.assert_eq(
    caught_inputs.stdout_lines[1],
    "\"Invalid numeric literal at line 2, column 5\"",
  )
}

///|
test "run cli input_filename and input_line_number track the shared feed" {
  let before = run_cli(
    ["jqx", "-c", "-n", "[input_filename, input_line_number]"],
    "",
  )
  @debug.assert_eq(before.stdout_lines, ["[null,0]"])
  @debug.assert_eq(before.stderr_lines, [])
  let lines = run_cli(
    ["jqx", "-c", "[input_filename, input_line_number]"],
    "1\n2\n",
  )
  @debug.assert_eq(lines.stdout_lines, ["[\"<stdin>\",1]", "[\"<stdin>\",2]"])
  @debug.assert_eq(lines.stderr_lines, [])
  let pulled = run_cli(
    ["jqx", "-c", "-n", "input, [input_filename, input_line_number]"],
    "1\n",
  )
  @debug.assert_eq(pulled.stdout_lines, ["1", "[\"<stdin>\",1]"])
  @debug.assert_eq(pulled.stderr_lines, [])
  let multiline = run_cli(["jqx", "-c", "input_line_number"], "{\n\"a\":1\n}\n")
  @debug.assert_eq(multiline.stdout_lines, ["3"])
  let no_trailing_newline = run_cli(
    ["jqx", "-c", "input_line_number"],
    "{\n\"a\":1\n}",
  )
  @debug.assert_eq(no_trailing_newline.stdout_lines, ["2"])
}

///|
test "run cli input_line_number tracks raw, slurp, seq, and stream modes" {
  let raw = run_cli(["jqx", "-R", "-c", "input_line_number"], "a\nb\n")
  @debug.assert_eq(raw.stdout_lines, ["1", "2"])
  let raw_no_newline = run_cli(["jqx", "-R", "-c", "input_line_number"], "a\nb")
  @debug.assert_eq(raw_no_newline.stdout_lines, ["1", "1"])
  let slurped = run_cli(
    ["jqx", "-s", "-c", "[input_line_number, input_filename]"],
    "1\n2\n",
  )
  @debug.assert_eq(slurped.stdout_lines, ["[2,\"<stdin>\"]"])
  let empty_slurp = run_cli(
    ["jqx", "-s", "-c", "[input_line_number, input_filename]"],
    "",
  )
  @debug.assert_eq(empty_slurp.stdout_lines, ["[0,\"<stdin>\"]"])
  let seq = run_cli(
    ["jqx", "-c", "--seq", "input_line_number"],
    "\u{001E}1\n\u{001E}2\n",
  )
  @debug.assert_eq(seq.stdout_lines, ["\u{001E}1", "\u{001E}2"])
  let stream = run_cli(
    ["jqx", "-c", "--stream", "input_line_number"],
    "[\n[1],\n2\n]\n",
  )
  @debug.assert_eq(stream.stdout_lines, ["2", "2", "4", "4"])
}

///|
test "cli input feed reads chunked json lazily" {
  let cfg = { ..CliArgs::default(), }
  let feed = CliInputFeed::make_with_source(
    cfg,
    CliStdinSource::from_chunks(["{\"a\":", "1}\n", "2\n"]),
  )
  @debug.assert_eq(
    feed.next_value(),
    Some(@lib.Value::object({ "a": @lib.Value::number(1.0) })),
  )
  @debug.assert_eq(feed.input_origin(), (@lib.Value::string("<stdin>"), 1))
  @debug.assert_eq(feed.next_value(), Some(@lib.Value::number(2.0)))
  @debug.assert_eq(feed.input_origin(), (@lib.Value::string("<stdin>"), 2))
  @debug.assert_eq(feed.next_value(), None)
}

///|
test "cli input feed stops after the requested chunk" {
  let cfg = { ..CliArgs::default(), }
  let chunks = ["1\n", "2\n", "3\n"]
  let index = [0]
  let calls = [0]
  let source = {
    next_chunk: fn() -> String? {
      calls[0] += 1
      if index[0] < chunks.length() {
        let chunk = chunks[index[0]]
        index[0] += 1
        Some(chunk)
      } else {
        None
      }
    },
  }
  let feed = CliInputFeed::make_with_source(cfg, source)
  @debug.assert_eq(calls[0], 0)
  @debug.assert_eq(feed.next_value(), Some(@lib.Value::number(1.0)))
  @debug.assert_eq(calls[0], 1)
  @debug.assert_eq(feed.next_value(), Some(@lib.Value::number(2.0)))
  @debug.assert_eq(calls[0], 2)
}

///|
test "cli input feed reads chunked raw lines and tracks line numbers" {
  let cfg = { ..CliArgs::default(), raw_input: true, }
  let feed = CliInputFeed::make_with_source(
    cfg,
    CliStdinSource::from_chunks(["a\nb", "\nc\n"]),
  )
  @debug.assert_eq(feed.next_value(), Some(@lib.Value::string("a")))
  @debug.assert_eq(feed.input_origin(), (@lib.Value::string("<stdin>"), 1))
  @debug.assert_eq(feed.next_value(), Some(@lib.Value::string("b")))
  @debug.assert_eq(feed.input_origin(), (@lib.Value::string("<stdin>"), 2))
  @debug.assert_eq(feed.next_value(), Some(@lib.Value::string("c")))
  @debug.assert_eq(feed.input_origin(), (@lib.Value::string("<stdin>"), 3))
  @debug.assert_eq(feed.next_value(), None)
}

///|
test "cli input feed compacts large consumed raw prefixes" {
  let cfg = { ..CliArgs::default(), raw_input: true, }
  let long_line = StringBuilder()
  for _ in 0..<40000 {
    long_line.write_char('a')
  }
  let input = long_line.to_string() + "\nb\n"
  let feed = CliInputFeed::make_with_source(
    cfg,
    CliStdinSource::from_chunks([input]),
  )
  match feed.next_value() {
    Some(@lib.Value::String(line)) => @debug.assert_eq(line.length(), 40000)
    _ => fail("expected long raw line")
  }
  @debug.assert_eq(feed.input_origin(), (@lib.Value::string("<stdin>"), 1))
  @debug.assert_eq(feed.next_value(), Some(@lib.Value::string("b")))
  @debug.assert_eq(feed.input_origin(), (@lib.Value::string("<stdin>"), 2))
  @debug.assert_eq(feed.next_value(), None)
}

///|
test "cli input feed slurps chunked input with source newline count" {
  let cfg = { ..CliArgs::default(), slurp: true, }
  let feed = CliInputFeed::make_with_source(
    cfg,
    CliStdinSource::from_chunks(["1\n", "2\n", "3\n"]),
  )
  @debug.assert_eq(
    feed.next_value(),
    Some(
      @lib.Value::array([
        @lib.Value::number(1.0),
        @lib.Value::number(2.0),
        @lib.Value::number(3.0),
      ]),
    ),
  )
  @debug.assert_eq(feed.input_origin(), (@lib.Value::string("<stdin>"), 3))
  let raw_cfg = { ..CliArgs::default(), raw_input: true, slurp: true, }
  let raw_feed = CliInputFeed::make_with_source(
    raw_cfg,
    CliStdinSource::from_chunks(["a\n", "b\n"]),
  )
  @debug.assert_eq(raw_feed.next_value(), Some(@lib.Value::string("a\nb\n")))
  @debug.assert_eq(raw_feed.input_origin(), (@lib.Value::string("<stdin>"), 2))
}

///|
test "run cli --stream feeds events through the shared input cursor" {
  let direct = run_cli(["jqx", "-c", "--stream", "."], "{\"a\":[1,2]}")
  @debug.assert_eq(direct.stdout_lines, [
    "[[\"a\",0],1]", "[[\"a\",1],2]", "[[\"a\",1]]", "[[\"a\"]]",
  ])
  @debug.assert_eq(direct.stderr_lines, [])
  let pulled = run_cli(
    ["jqx", "-c", "-n", "--stream", "inputs"],
    "{\"a\":[1,2]}",
  )
  @debug.assert_eq(pulled.stdout_lines, direct.stdout_lines)
  @debug.assert_eq(pulled.stderr_lines, [])
  let slurped = run_cli(["jqx", "-c", "-s", "--stream", "."], "{\"a\":1}")
  @debug.assert_eq(slurped.stdout_lines, ["[[[\"a\"],1],[[\"a\"]]]"])
  @debug.assert_eq(slurped.stderr_lines, [])
  let raw = run_cli(["jqx", "-R", "-c", "--stream", "."], "a\nb\n")
  @debug.assert_eq(raw.stdout_lines, ["\"a\"", "\"b\""])
  @debug.assert_eq(raw.stderr_lines, [])
  let duplicate = run_cli(["jqx", "-c", "--stream", "."], "{\"a\":1,\"a\":2}")
  @debug.assert_eq(duplicate.stdout_lines, [
    "[[\"a\"],1]", "[[\"a\"],2]", "[[\"a\"]]",
  ])
  @debug.assert_eq(duplicate.stderr_lines, [])
}

///|
test "parse cli inputs seq records and skip invalid records" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: true,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(
    cfg, "\u{001E}1\n\u{001E}{\"a\":2}\n\u{001E}{bad}\n\u{001E}3\n",
  )
  @debug.assert_eq(parsed, [
    @lib.Value::number(1.0),
    @lib.Value::object({ "a": @lib.Value::number(2.0) }),
    @lib.Value::number(3.0),
  ])
}

///|
test "run cli --seq frames JSON output and leaves raw strings unframed" {
  let json = run_cli(["jqx", "-c", "--seq", "."], "\u{001E}1\n\u{001E}\"a\"\n")
  @debug.assert_eq(json.stdout_lines, ["\u{001E}1", "\u{001E}\"a\""])
  @debug.assert_eq(json.stderr_lines, [])
  let raw = run_cli(
    ["jqx", "-c", "--seq", "-r", "."],
    "\u{001E}\"a\"\n\u{001E}1\n",
  )
  @debug.assert_eq(raw.stdout_lines, ["a", "\u{001E}1"])
  @debug.assert_eq(raw.stderr_lines, [])
}

///|
test "run cli --seq combines with slurp, stream, and explicit input" {
  let slurped = run_cli(
    ["jqx", "-c", "--seq", "-s", "."],
    "\u{001E}1\n\u{001E}2\n",
  )
  @debug.assert_eq(slurped.stdout_lines, ["\u{001E}[1,2]"])
  @debug.assert_eq(slurped.stderr_lines, [])
  let streamed = run_cli(
    ["jqx", "-c", "--seq", "--stream", "."],
    "\u{001E}{\"a\":1}\n",
  )
  @debug.assert_eq(streamed.stdout_lines, [
    "\u{001E}[[\"a\"],1]", "\u{001E}[[\"a\"]]",
  ])
  @debug.assert_eq(streamed.stderr_lines, [])
  let pulled = run_cli(
    ["jqx", "-c", "--seq", "-n", "inputs"],
    "\u{001E}1\n\u{001E}2\n",
  )
  @debug.assert_eq(pulled.stdout_lines, ["\u{001E}1", "\u{001E}2"])
  @debug.assert_eq(pulled.stderr_lines, [])
  let caught = run_cli(
    ["jqx", "-c", "--seq", "-n", "try input catch ."],
    "\u{001E}{bad}\n",
  )
  @debug.assert_eq(caught.stderr_lines, [])
  guard caught.stdout_lines.length() == 1 &&
    caught.stdout_lines[0].has_prefix("\u{001E}") &&
    caught.stdout_lines[0].contains("Invalid") else {
    fail("expected framed caught parse error")
  }
}

///|
test "run cli --seq warns and resyncs after parse errors" {
  let input = "\u{001E}1\n\u{001E}{bad}\n\u{001E}2\n"
  let normal = run_cli(["jqx", "-c", "--seq", "."], input)
  @debug.assert_eq(normal.stdout_lines, ["\u{001E}1", "\u{001E}2"])
  @debug.assert_eq(normal.stderr_lines.length(), 1)
  guard normal.stderr_lines[0].has_prefix("jqx: ignoring parse error: ") &&
    normal.stderr_lines[0].contains("(need RS to resync)") else {
    fail("expected seq parse warning")
  }
  @debug.assert_eq(normal.exit_code, None)
  let slurped = run_cli(["jqx", "-c", "--seq", "-s", "."], input)
  @debug.assert_eq(slurped.stdout_lines, ["\u{001E}[1,2]"])
  @debug.assert_eq(slurped.stderr_lines.length(), 1)
  @debug.assert_eq(slurped.exit_code, None)
  let streamed = run_cli(["jqx", "-c", "--seq", "--stream", "."], input)
  @debug.assert_eq(streamed.stdout_lines, ["\u{001E}[[],1]", "\u{001E}[[],2]"])
  @debug.assert_eq(streamed.stderr_lines.length(), 1)
  @debug.assert_eq(streamed.exit_code, None)
}

///|
test "run cli --seq warns for missing RS and truncated numeric EOF" {
  let missing = run_cli(["jqx", "-c", "--seq", "."], "1\n")
  @debug.assert_eq(missing.stdout_lines, [])
  @debug.assert_eq(missing.stderr_lines, [
    "jqx: ignoring parse error: Unfinished abandoned text at EOF at line 2, column 0",
  ])
  @debug.assert_eq(missing.exit_code, None)
  let truncated = run_cli(["jqx", "-c", "--seq", "."], "\u{001E}1")
  @debug.assert_eq(truncated.stdout_lines, [])
  @debug.assert_eq(truncated.stderr_lines, [
    "jqx: ignoring parse error: Potentially truncated top-level numeric value at EOF at line 1, column 2",
  ])
  @debug.assert_eq(truncated.exit_code, None)
}

///|
test "run cli accepts dash-leading non-option filters" {
  let result = run_cli(["jqx", "-n", "-c", "-1"], "")
  @debug.assert_eq(result.stdout_lines, ["-1"])
  @debug.assert_eq(result.stderr_lines, [])
  @debug.assert_eq(result.exit_code, None)
}

///|
test "run cli direct input raw string parity case" {
  @debug.assert_eq(format_output(true, false, @lib.Value::string("bar")), "bar")
  let result = run_cli(["jqx", "-r", ".foo"], "{\"foo\":\"bar\"}")
  @debug.assert_eq(result.stdout_lines, ["bar"])
  @debug.assert_eq(result.stderr_lines, [])
  @debug.assert_eq(exit_code_matches(result.exit_code, None), true)
}

///|
test "run cli computes -e exit status" {
  let result = run_cli(["jqx", "-e", "."], "null")
  @debug.assert_eq(result.stdout_lines, ["null"])
  @debug.assert_eq(result.stderr_lines, [])
  @debug.assert_eq(exit_code_matches(result.exit_code, Some(1)), true)
}

///|
test "run cli formats compile errors" {
  let result = run_cli(["jqx", ".['x']"], "null")
  @debug.assert_eq(exit_code_matches(result.exit_code, Some(3)), true)
  @debug.assert_eq(result.stdout_lines, [])
  @debug.assert_eq(result.stderr_lines, [
    "jqx: error: syntax error, unexpected INVALID_CHARACTER at <top-level>, line 1, column 3:",
    "    .['x']", "      ^", "jqx: 1 compile error",
  ])
}

///|
test "run cli formats unknown function and plural compile errors" {
  let unknown = run_cli(["jqx", "-n", "nosuchfn"], "")
  @debug.assert_eq(unknown.stdout_lines, [])
  @debug.assert_eq(unknown.stderr_lines, [
    "jqx: error: nosuchfn/0 is not defined at <top-level>, line 1, column 1:", "    nosuchfn",
    "    ^^^^^^^^", "jqx: 1 compile error",
  ])
  @debug.assert_eq(unknown.exit_code, Some(3))
  let plural = run_cli(["jqx", "-n", "{1+2:3}"], "")
  @debug.assert_eq(plural.stdout_lines, [])
  @debug.assert_eq(plural.stderr_lines, [
    "jqx: error: syntax error, unexpected LITERAL at <top-level>, line 1, column 2:",
    "    {1+2:3}", "     ^", "jqx: error: May need parentheses around object key expression at <top-level>, line 1, column 2:",
    "    {1+2:3}", "     ^^^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(plural.exit_code, Some(3))
}

///|
test "run cli formats object key recovery diagnostics" {
  let double_colon = run_cli(["jqx", "-n", "{\"a\"::1}"], "")
  @debug.assert_eq(double_colon.stdout_lines, [])
  @debug.assert_eq(double_colon.stderr_lines, [
    "jqx: error: syntax error, unexpected ':' at <top-level>, line 1, column 6:",
    "    {\"a\"::1}", "         ^", "jqx: error: May need parentheses around object key expression at <top-level>, line 1, column 2:",
    "    {\"a\"::1}", "     ^^^^^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(double_colon.exit_code, Some(3))
  let multi_entry = run_cli(["jqx", "-n", "{\"a\":1, \"b\": 2:3}"], "")
  @debug.assert_eq(multi_entry.stderr_lines, [
    "jqx: error: syntax error, unexpected ':', expecting '}' at <top-level>, line 1, column 15:",
    "    {\"a\":1, \"b\": 2:3}", "                  ^", "jqx: error: May need parentheses around object key expression at <top-level>, line 1, column 2:",
    "    {\"a\":1, \"b\": 2:3}", "     ^^^^^^^^^^^^^^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(multi_entry.exit_code, Some(3))
  let colon_key = run_cli(["jqx", "-n", "{:1}"], "")
  @debug.assert_eq(colon_key.stderr_lines, [
    "jqx: error: syntax error, unexpected ':' at <top-level>, line 1, column 2:",
    "    {:1}", "     ^", "jqx: error: May need parentheses around object key expression at <top-level>, line 1, column 2:",
    "    {:1}", "     ^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(colon_key.exit_code, Some(3))
  let array_value = run_cli(["jqx", "-n", "{\"a\": [1:2]}"], "")
  @debug.assert_eq(array_value.stderr_lines, [
    "jqx: error: syntax error, unexpected ':', expecting '|' or ',' or ']' at <top-level>, line 1, column 9:",
    "    {\"a\": [1:2]}", "            ^", "jqx: 1 compile error",
  ])
  @debug.assert_eq(array_value.exit_code, Some(3))
  let nested = run_cli(["jqx", "-n", "{\"a\": {b::1}}"], "")
  @debug.assert_eq(nested.stderr_lines, [
    "jqx: error: syntax error, unexpected ':' at <top-level>, line 1, column 10:",
    "    {\"a\": {b::1}}", "             ^", "jqx: error: May need parentheses around object key expression at <top-level>, line 1, column 8:",
    "    {\"a\": {b::1}}", "           ^^^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(nested.exit_code, Some(3))
  let function_arg = run_cli(["jqx", "-n", "{\"a\": f(1:2)}"], "")
  @debug.assert_eq(function_arg.stderr_lines, [
    "jqx: error: syntax error, unexpected ':', expecting ';' or ')' at <top-level>, line 1, column 10:",
    "    {\"a\": f(1:2)}", "             ^", "jqx: error: May need parentheses around object key expression at <top-level>, line 1, column 2:",
    "    {\"a\": f(1:2)}", "     ^^^^^^^^^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(function_arg.exit_code, Some(3))
  let recovered_colon = run_cli(
    ["jqx", "-n", "{\"a\":1, \"b\":2:, \"c\":3}"],
    "",
  )
  @debug.assert_eq(recovered_colon.stderr_lines, [
    "jqx: error: syntax error, unexpected ':', expecting '}' at <top-level>, line 1, column 14:",
    "    {\"a\":1, \"b\":2:, \"c\":3}", "                 ^", "jqx: error: May need parentheses around object key expression at <top-level>, line 1, column 2:",
    "    {\"a\":1, \"b\":2:, \"c\":3}", "     ^^^^^^^^^^^^^^^^^^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(recovered_colon.exit_code, Some(3))
}

///|
test "run cli formats dot-dot recovery diagnostics" {
  let dot_dot = run_cli(["jqx", "-n", ". .."], "")
  @debug.assert_eq(dot_dot.stdout_lines, [])
  @debug.assert_eq(dot_dot.stderr_lines, [
    "jqx: error: syntax error, unexpected .. at <top-level>, line 1, column 3:",
    "    . ..", "      ^^", "jqx: error: try .[\"field\"] instead of .field for unusually named fields at <top-level>, line 1, column 1:",
    "    . ..", "    ^^^^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(dot_dot.exit_code, Some(3))
  let ellipsis = run_cli(["jqx", "-n", ". ..."], "")
  @debug.assert_eq(ellipsis.stderr_lines, [
    "jqx: error: syntax error, unexpected .. at <top-level>, line 1, column 3:",
    "    . ...", "      ^^", "jqx: error: try .[\"field\"] instead of .field for unusually named fields at <top-level>, line 1, column 1:",
    "    . ...", "    ^^^^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(ellipsis.exit_code, Some(3))
  let postfix = run_cli(["jqx", "-n", ".a . .."], "")
  @debug.assert_eq(postfix.stderr_lines, [
    "jqx: error: syntax error, unexpected .., expecting FORMAT or QQSTRING_START or '[' at <top-level>, line 1, column 6:",
    "    .a . ..", "         ^^", "jqx: 1 compile error",
  ])
  @debug.assert_eq(postfix.exit_code, Some(3))
  let multiline = run_cli(["jqx", "-n", ".\n.."], "")
  @debug.assert_eq(multiline.stderr_lines, [
    "jqx: error: syntax error, unexpected .. at <top-level>, line 2, column 1:",
    "    ..", "    ^^", "jqx: error: try .[\"field\"] instead of .field for unusually named fields at <top-level>, line 1, column 1:",
    "    .", "    ^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(multiline.exit_code, Some(3))
}

///|
test "run cli formats blank filter as compile error" {
  let result = run_cli(["jqx", "-n", ""], "")
  @debug.assert_eq(result.stdout_lines, [])
  @debug.assert_eq(result.stderr_lines, [
    "jqx: error: Top-level program not given (try \".\")", "jqx: 1 compile error",
  ])
  @debug.assert_eq(result.exit_code, Some(3))
}

///|
test "run cli formats EOF and unterminated if compile errors" {
  let eof = run_cli(["jqx", "-n", ".foo |"], "")
  @debug.assert_eq(eof.stdout_lines, [])
  @debug.assert_eq(eof.stderr_lines, [
    "jqx: error: syntax error, unexpected end of file at <top-level>, line 1, column 6:",
    "    .foo |", "         ^", "jqx: 1 compile error",
  ])
  @debug.assert_eq(eof.exit_code, Some(3))
  let unterminated = run_cli(["jqx", "-n", "if . then ."], "")
  @debug.assert_eq(unterminated.stdout_lines, [])
  @debug.assert_eq(unterminated.stderr_lines, [
    "jqx: error: syntax error, unexpected end of file at <top-level>, line 1, column 11:",
    "    if . then .", "              ^", "jqx: error: Possibly unterminated 'if' statement at <top-level>, line 1, column 1:",
    "    if . then .", "    ^^^^^^^^^^^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(unterminated.exit_code, Some(3))
}

///|
test "later inputs still emit after an error and cannot clear its status" {
  let result = run_cli(["jqx", "1 / ."], "0\n2\n")
  @debug.assert_eq(result.stdout_lines, ["0.5"])
  @debug.assert_eq(result.exit_code, Some(5))
  for next in ["null", "2", "empty"] {
    let r = run_cli(
      ["jqx", "-e", "if . == 0 then error(\"e\") else " + next + " end"],
      "0\n1",
    )
    @debug.assert_eq(r.exit_code, Some(5))
    @debug.assert_eq(r.stderr_lines, ["jqx: error (at <stdin>:1): e"])
    @debug.assert_eq(r.stdout_lines, if next == "empty" { [] } else { [next] })
  }
}

///|
test "explicit halt overrides earlier errors and ends the input stream" {
  for pair in [("halt", 0), ("halt_error(0)", 0), ("halt_error(7)", 7)] {
    let r = run_cli(
      [
        "jqx",
        "-e",
        "if . == 0 then error(\"e\") else (1, try " + pair.0 + ") end",
      ],
      "0\nnull\n2",
    )
    @debug.assert_eq(r.exit_code, Some(pair.1))
    @debug.assert_eq(r.stdout_lines, ["1"])
    @debug.assert_eq(r.stderr_lines, ["jqx: error (at <stdin>:1): e"])
  }
}

///|
test "raw-output0 rejects embedded NUL and processes the next input" {
  let r = run_cli(["jqx", "--raw-output0", "."], "\"a\\u0000b\"\n\"ok\"")
  @debug.assert_eq(r.stdout_lines, ["ok"])
  @debug.assert_eq(r.stderr_lines, [
    "jqx: error (at <stdin>:1): Cannot dump a string containing NUL with --raw-output0 option",
  ])
  @debug.assert_eq(r.exit_code, Some(5))
}

///|
test "run cli runtime error parity corpus case" {
  let result = run_cli(["jqx", ".[] | tonumber"], "[1,\"x\"]")
  @debug.assert_eq(exit_code_matches(result.exit_code, Some(5)), true)
  guard result.stdout_lines == ["1"] &&
    result.stderr_lines.length() == 1 &&
    result.stderr_lines[0].contains("cannot be parsed as a number") else {
    fail("expected partial output on stdout and runtime error on stderr")
  }
}

///|
test "run cli runtime errors include input origin" {
  let unknown = run_cli(["jqx", "-n", "error(\"boom\")"], "")
  @debug.assert_eq(unknown.stdout_lines, [])
  @debug.assert_eq(unknown.stderr_lines, ["jqx: error (at <unknown>): boom"])
  @debug.assert_eq(unknown.exit_code, Some(5))
  let non_string = run_cli(["jqx", "-n", "error({a:1})"], "")
  @debug.assert_eq(non_string.stdout_lines, [])
  @debug.assert_eq(non_string.stderr_lines, [
    "jqx: error (at <unknown>) (not a string): {\"a\":1}",
  ])
  @debug.assert_eq(non_string.exit_code, Some(5))
  let stdin = run_cli(["jqx", "error(\"boom\")"], "1\n")
  @debug.assert_eq(stdin.stdout_lines, [])
  @debug.assert_eq(stdin.stderr_lines, ["jqx: error (at <stdin>:1): boom"])
  @debug.assert_eq(stdin.exit_code, Some(5))
}

///|
test "run cli accepts leading BOM and rejects mid-stream BOM" {
  let leading = run_cli(["jqx", "."], "\u{FEFF}1")
  @debug.assert_eq(leading.stdout_lines, ["1"])
  @debug.assert_eq(leading.stderr_lines, [])
  @debug.assert_eq(leading.exit_code, None)
  let mid = run_cli(["jqx", "."], "1\n\u{FEFF}2")
  @debug.assert_eq(mid.stdout_lines, ["1"])
  @debug.assert_eq(mid.exit_code, Some(5))
  guard mid.stderr_lines.length() == 1 &&
    mid.stderr_lines[0].contains("Invalid numeric literal at EOF") else {
    fail("expected mid-stream BOM parse error")
  }
}

///|
test "run cli emits earlier inputs before a later parse error" {
  let result = run_cli(["jqx", "."], "1\n{")
  @debug.assert_eq(result.stdout_lines, ["1"])
  @debug.assert_eq(result.stderr_lines, [
    "jqx: parse error: Unfinished JSON term at EOF at line 2, column 1",
  ])
  @debug.assert_eq(result.exit_code, Some(5))
}

///|
test "run cli parse errors from inputs report token start line" {
  let result = run_cli(["jqx", "-n", "inputs"], "1\n{\n\"a\":\n")
  @debug.assert_eq(result.stdout_lines, ["1"])
  @debug.assert_eq(result.stderr_lines, [
    "jqx: error (at <stdin>:3): Unfinished JSON term at EOF at line 4, column 0",
  ])
  @debug.assert_eq(result.exit_code, Some(5))
}

///|
test "run cli keeps earlier runtime errors when a later input fails to parse" {
  let result = run_cli(
    ["jqx", "if . == 0 then error(\"e\") else . end"],
    "0\n{",
  )
  @debug.assert_eq(result.stdout_lines, [])
  @debug.assert_eq(result.stderr_lines, [
    "jqx: error (at <stdin>:1): e", "jqx: parse error: Unfinished JSON term at EOF at line 2, column 1",
  ])
  @debug.assert_eq(result.exit_code, Some(5))
}

///|
test "run cli halt stops before parsing later input" {
  let result = run_cli(["jqx", "halt"], "1\n{")
  @debug.assert_eq(result.stdout_lines, [])
  @debug.assert_eq(result.stderr_lines, [])
  @debug.assert_eq(result.exit_code, Some(0))
}

///|
test "parse raw lines handles empty and no-trailing-newline" {
  let cfg = {
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  @debug.assert_eq(parse_cli_inputs(cfg, ""), [])
  @debug.assert_eq(parse_cli_inputs(cfg, "last"), [@lib.Value::string("last")])
}

///|
test "jq colors warning is prepended to stderr lines" {
  @debug.assert_eq(with_jq_colors_warning(["error"], false), [
    "Failed to set $JQ_COLORS", "error",
  ])
  @debug.assert_eq(with_jq_colors_warning(["error"], true), ["error"])
}

///|
test "configure module search paths accepts explicit paths" {
  configure_module_search_paths({
    ..CliArgs::default(),
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    stream_errors: false,
    seq: false,
    module_search_paths: ["third_party/jq-tests/tests/modules"],
    filter: ".",
    inputs: [],
  })
  @lib.clear_module_search_paths()
}

///|
test "module origin dir handles unix and windows paths" {
  @debug.assert_eq(module_origin_dir("jqx"), ".")
  @debug.assert_eq(module_origin_dir("/usr/bin/jqx"), "/usr/bin")
  @debug.assert_eq(module_origin_dir("/usr/bin/"), "/usr/bin")
  @debug.assert_eq(module_origin_dir("C:\\tools\\jqx.exe"), "C:\\tools")
  @debug.assert_eq(module_origin_dir("C:\\jqx.exe"), "C:\\")
}

///|
test "cli module search paths match jq defaults" {
  let cfg = CliArgs::default()
  @debug.assert_eq(
    cli_module_search_paths(cfg, "/usr/bin/jq", Some("/home/me")),
    [".", "/home/me/.jq", "/usr/bin/../lib/jq", "/usr/bin/../lib"],
  )
  @debug.assert_eq(cli_module_search_paths(cfg, "/usr/bin/jq", None), [
    ".", "/usr/bin/../lib/jq", "/usr/bin/../lib",
  ])
}

///|
test "cli module search paths keep cwd first and replace defaults with -L" {
  let cfg = { ..CliArgs::default(), module_search_paths: ["other", "~/mods"], }
  @debug.assert_eq(
    cli_module_search_paths(cfg, "/usr/bin/jq", Some("/home/me")),
    [".", "other", "~/mods"],
  )
}

///|
test "format error message falls back for malformed locations" {
  @debug.assert_eq(
    format_error_message("Invalid number abc at line x, column 14"),
    "jqx: error: Invalid number abc at line x, column 14",
  )
  @debug.assert_eq(
    format_error_message("Invalid number abc at line 3"),
    "jqx: error: Invalid number abc at line 3",
  )
}

///|
test "run cli binds named and positional arguments" {
  let named = run_cli(
    [
      "jqx", "-n", "-c", "--arg", "x", "a", "--argjson", "y", "2", "--arg", "x",
      "b", "$x, $y, $ARGS",
    ],
    "",
  )
  @debug.assert_eq(named.stdout_lines, [
    "\"a\"", "2", "{\"positional\":[],\"named\":{\"x\":\"a\",\"y\":2}}",
  ])
  @debug.assert_eq(named.stderr_lines, [])
  let positional = run_cli(["jqx", "-n", "-c", "--args", "$ARGS", "p", "q"], "")
  @debug.assert_eq(positional.stdout_lines, [
    "{\"positional\":[\"p\",\"q\"],\"named\":{}}",
  ])
  let json_positional = run_cli(
    ["jqx", "-n", "-c", "--jsonargs", "$ARGS", "1", "\"a\""],
    "",
  )
  @debug.assert_eq(json_positional.stdout_lines, [
    "{\"positional\":[1,\"a\"],\"named\":{}}",
  ])
  let bad_argjson = run_cli(["jqx", "-n", "--argjson", "x", "{bad}", "$x"], "")
  @debug.assert_eq(bad_argjson.stdout_lines, [])
  @debug.assert_eq(bad_argjson.stderr_lines, [
    "jqx: invalid JSON text passed to --argjson", "Use jqx --help for help with command-line options,",
    "or see the jq manpage, or online docs at https://jqlang.org",
  ])
  @debug.assert_eq(bad_argjson.exit_code, Some(2))
  let bad_jsonargs = run_cli(["jqx", "-n", "--jsonargs", "$ARGS", "1", "b"], "")
  @debug.assert_eq(bad_jsonargs.stderr_lines, [
    "jqx: invalid JSON text passed to --jsonargs", "Use jqx --help for help with command-line options,",
    "or see the jq manpage, or online docs at https://jqlang.org",
  ])
  @debug.assert_eq(bad_jsonargs.exit_code, Some(2))
}

///|
test "run cli output formatting options match jq" {
  let input = "{\"b\":1,\"a\":[1,2]}"
  let indented = run_cli(["jqx", "--indent", "4", "."], input)
  @debug.assert_eq(
    indented.stdout,
    "{\n    \"b\": 1,\n    \"a\": [\n        1,\n        2\n    ]\n}\n",
  )
  let tabbed = run_cli(["jqx", "--tab", "."], input)
  @debug.assert_eq(
    tabbed.stdout,
    "{\n\t\"b\": 1,\n\t\"a\": [\n\t\t1,\n\t\t2\n\t]\n}\n",
  )
  let sorted = run_cli(["jqx", "-S", "-c", "."], input)
  @debug.assert_eq(sorted.stdout_lines, ["{\"a\":[1,2],\"b\":1}"])
  let ascii = run_cli(["jqx", "-a", "-c", "."], "\"\u{00E9}\u{1F600}\"")
  @debug.assert_eq(ascii.stdout_lines, ["\"\\u00e9\\ud83d\\ude00\""])
  let colored = run_cli(["jqx", "-C", "-c", "."], "{\"a\":1}")
  @debug.assert_eq(colored.stdout_lines, [
    "\u{001B}[1;39m{\u{001B}[0m\u{001B}[1;34m\"a\"\u{001B}[0m\u{001B}[1;39m:\u{001B}[0m\u{001B}[0;39m1\u{001B}[0m\u{001B}[1;39m}\u{001B}[0m",
  ])
  let monochrome = run_cli(["jqx", "-C", "-M", "-c", "."], "{\"a\":1}")
  @debug.assert_eq(monochrome.stdout_lines, ["{\"a\":1}"])
  let joined = run_cli(["jqx", "-j", "."], "\"a\"\n\"b\"\n")
  @debug.assert_eq(joined.stdout, "ab")
  let raw_zero = run_cli(["jqx", "--raw-output0", "."], "\"a\"\n\"b\"\n")
  @debug.assert_eq(raw_zero.stdout, "a\u{0000}b\u{0000}")
  let join_then_zero = run_cli(
    ["jqx", "-j", "--raw-output0", "."],
    "\"a\"\n\"b\"\n",
  )
  @debug.assert_eq(join_then_zero.stdout, "a\u{0000}b\u{0000}")
}

///|
test "run cli prints version, help, and build configuration" {
  let version = run_cli(["jqx", "-V"], "")
  @debug.assert_eq(version.stdout_lines, ["jqx-0.4.4"])
  @debug.assert_eq(version.stderr_lines, [])
  @debug.assert_eq(version.exit_code, Some(0))
  let help = run_cli(["jqx", "--help"], "")
  guard help.stdout_lines.length() > 0 &&
    help.stdout_lines[0].has_prefix("jqx - commandline JSON processor") else {
    fail("expected help header")
  }
  @debug.assert_eq(help.exit_code, Some(0))
  let build = run_cli(["jqx", "--build-configuration"], "")
  @debug.assert_eq(build.stdout_lines, ["--moonbit"])
  @debug.assert_eq(build.exit_code, Some(0))
}

///|
test "run cli rejects --indent=2 like jq" {
  let result = run_cli(["jqx", "--indent=2", "."], "null")
  @debug.assert_eq(result.stdout_lines, [])
  @debug.assert_eq(result.stderr_lines, [
    "jqx: Unknown option --indent=2", "Use jqx --help for help with command-line options,",
    "or see the jq manpage, or online docs at https://jqlang.org",
  ])
  @debug.assert_eq(result.exit_code, Some(2))
}

///|
test "run cli debug and stderr write through the stderr sink" {
  let debug = run_cli(["jqx", "-n", "-c", "debug"], "")
  @debug.assert_eq(debug.stdout_lines, ["null"])
  @debug.assert_eq(debug.stderr_lines, [])
  @debug.assert_eq(debug.stderr_chunks, ["[\"DEBUG:\",null]\n"])
  let sorted_ascii = run_cli(
    ["jqx", "-n", "-c", "-S", "-a", "{b:1,a:\"é\"}|debug"],
    "",
  )
  @debug.assert_eq(sorted_ascii.stderr_chunks, [
    "[\"DEBUG:\",{\"a\":\"\\u00e9\",\"b\":1}]\n",
  ])
  let text = run_cli(["jqx", "-n", "-c", "\"hi\" | stderr"], "")
  @debug.assert_eq(text.stdout_lines, ["\"hi\""])
  @debug.assert_eq(text.stderr_lines, [])
  @debug.assert_eq(text.stderr_chunks, ["hi"])
  let object = run_cli(["jqx", "-n", "-c", "{a:1} | stderr"], "")
  @debug.assert_eq(object.stderr_chunks, ["{\"a\":1}"])
}

///|
test "run cli prints usage for missing filter on a tty" {
  guard parse_cli_args(["jqx"]) is Ok(cfg) else { fail("expected Ok") }
  @debug.assert_eq(cli_should_print_usage(cfg, false), false)
  @debug.assert_eq(cli_should_print_usage(cfg, true), true)
  guard parse_cli_args(["jqx", "-f"]) is Ok(from_file) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cli_should_print_usage(from_file, false), true)
  guard parse_cli_args(["jqx", "-f", "program.jq"]) is Ok(program) else {
    fail("expected Ok")
  }
  @debug.assert_eq(cli_should_print_usage(program, true), false)
}

///|
test "run cli clamps halt_error status codes like jq" {
  for
    pair in [
      ("halt_error(-1)", 0),
      ("halt_error(0)", 0),
      ("halt_error(1)", 1),
      ("halt_error(1.9)", 1),
      ("halt_error(256)", 256),
      ("halt_error(2147483648)", 0),
      ("halt_error(infinite)", 0),
      ("halt_error(nan)", 0),
    ] {
    let result = run_cli(["jqx", "-n", pair.0], "")
    @debug.assert_eq(result.exit_code, Some(pair.1))
  }
}

///|
test "cli runtime host exposes origins and resolved search paths" {
  @debug.assert_eq(cli_jq_search_list(CliArgs::default(), "C:/work"), [
    "~/.jq", "$ORIGIN/../lib/jq", "$ORIGIN/../lib",
  ])
  let with_paths = {
    ..CliArgs::default(),
    module_search_paths: ["foo", "./bar"],
  }
  @debug.assert_eq(cli_jq_search_list(with_paths, "C:/work"), [
    "C:\\work\\foo", "C:\\work\\bar",
  ])
  let with_file = {
    ..CliArgs::default(),
    filter_file: Some("filters/main.jq"),
  }
  @debug.assert_eq(cli_prog_origin(with_file, "C:/work"), "C:\\work\\filters")
  @debug.assert_eq(cli_prog_origin(CliArgs::default(), "C:/work"), "C:/work")
  let host = cli_runtime_host(CliArgs::default(), "C:/bin/jqx", [], [], fn(
    _chunk,
  ) {
    ()
  })
  @debug.assert_eq(host.jq_origin, "C:\\bin")
  @debug.assert_eq(host.search_list, [
    "~/.jq", "$ORIGIN/../lib/jq", "$ORIGIN/../lib",
  ])
}

///|
test "run cli formats string EOF and unterminated try diagnostics" {
  let string_eof = run_cli(["jqx", "-n", "\"abc\\u12"], "")
  @debug.assert_eq(string_eof.stdout_lines, [])
  guard string_eof.stderr_lines.length() == 7 else {
    fail("expected two string diagnostics and summary")
  }
  guard string_eof.stderr_lines[0].contains("Invalid \\uXXXX escape") &&
    string_eof.stderr_lines[1] == "    \"abc\\u12" &&
    string_eof.stderr_lines[2] == "        ^^^^" &&
    string_eof.stderr_lines[3].contains(
      "syntax error, unexpected end of file, expecting QQSTRING_TEXT or QQSTRING_INTERP_START or QQSTRING_END",
    ) &&
    string_eof.stderr_lines[4] == "    \"abc\\u12" &&
    string_eof.stderr_lines[5] == "        ^^^^" &&
    string_eof.stderr_lines[6] == "jqx: 2 compile errors" else {
    fail("unexpected string EOF diagnostics")
  }
  @debug.assert_eq(string_eof.exit_code, Some(3))
  let try_eof = run_cli(["jqx", "-n", "try . catch"], "")
  @debug.assert_eq(try_eof.stderr_lines, [
    "jqx: error: syntax error, unexpected end of file at <top-level>, line 1, column 7:",
    "    try . catch", "          ^^^^^", "jqx: error: Possibly unterminated 'try' statement at <top-level>, line 1, column 1:",
    "    try . catch", "    ^^^^^^^^^^^", "jqx: 2 compile errors",
  ])
  @debug.assert_eq(try_eof.exit_code, Some(3))
}

///|
test "run cli drops scalar before an invalid JSON delimiter" {
  let result = run_cli(["jqx", "."], "1,2")
  @debug.assert_eq(result.stdout_lines, [])
  @debug.assert_eq(result.stderr_lines, [
    "jqx: parse error: Expected value before ',' at line 1, column 2",
  ])
  @debug.assert_eq(result.exit_code, Some(5))
}
