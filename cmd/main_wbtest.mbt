///|
// Source under test: cmd/main.mbt, cmd/main_cli.mbt

///|
fn parse_cli_inputs(
  cfg : CliArgs,
  stdin_text : String,
) -> Array[@lib.Value] raise @lib.ParseError {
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: ["{\"a\":1}"],
  }
  let parsed = parse_cli_inputs(cfg, "")
  @debug.assert_eq(parsed, [
    @lib.Value::object({ "a": @lib.Value::number(1.0) }),
  ])
}

///|
test "parse cli inputs direct input overrides stdin" {
  let cfg = {
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: ["{\"a\":2}"],
  }
  let parsed = parse_cli_inputs(cfg, "{\"a\":1}")
  @debug.assert_eq(parsed, [
    @lib.Value::object({ "a": @lib.Value::number(2.0) }),
  ])
}

///|
test "parse cli inputs json stream accepts leading bom" {
  let cfg = {
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: true,
    stream: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: ["{\"a\":1}"],
  }
  let parsed = parse_cli_inputs(cfg, "")
  @debug.assert_eq(parsed, [
    @lib.Value::array([@lib.Value::object({ "a": @lib.Value::number(1.0) })]),
  ])
}

///|
test "parse cli inputs json slurp ndjson" {
  let cfg = {
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: true,
    stream: false,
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: true,
    stream: false,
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: true,
    stream: false,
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: true,
    exit_status: false,
    slurp: true,
    stream: false,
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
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
test "parse cli inputs raw lines trim crlf" {
  let cfg = {
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "a\r\nb\r\n")
  @debug.assert_eq(parsed, [@lib.Value::string("a"), @lib.Value::string("b")])
}

///|
test "parse cli inputs raw slurp" {
  let cfg = {
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: false,
    exit_status: false,
    slurp: true,
    stream: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "a\nb\n")
  @debug.assert_eq(parsed, [@lib.Value::string("a\nb\n")])
}

///|
test "parse cli inputs raw direct input slurp" {
  let cfg = {
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: false,
    exit_status: false,
    slurp: true,
    stream: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: ["a\nb\n"],
  }
  let parsed = parse_cli_inputs(cfg, "ignored\n")
  @debug.assert_eq(parsed, [@lib.Value::string("a\nb\n")])
}

///|
test "parse cli inputs raw no-input takes precedence" {
  let cfg = {
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: true,
    exit_status: false,
    slurp: true,
    stream: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  let parsed = parse_cli_inputs(cfg, "a\n")
  @debug.assert_eq(parsed, [@lib.Value::null()])
}

///|
test "split error lines keeps trailing empty line" {
  @debug.assert_eq(split_error_lines("line1\nline2\n"), ["line1", "line2", ""])
  @debug.assert_eq(split_error_lines("single"), ["single"])
}

///|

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
test "run cli reports arg parse errors with short usage" {
  let result = run_cli(["jqx", "-L"], "")
  @debug.assert_eq(result.stdout_lines, [])
  @debug.assert_eq(result.stderr_lines, [
    "jqx: error: missing argument for -L",
    usage_summary_line(),
  ])
  @debug.assert_eq(exit_code_matches(result.exit_code, Some(2)), true)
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
  @debug.assert_eq(shared.stderr_lines, ["jqx: error: break"])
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
  guard bad.stdout_lines.length() == 1 &&
    bad.stdout_lines[0].contains("Invalid character") else {
    fail("expected caught parse error message")
  }
  let partial = run_cli(["jqx", "-n", "inputs"], "1\n{bad}\n")
  @debug.assert_eq(partial.stdout_lines, ["1"])
  @debug.assert_eq(partial.exit_code, Some(5))
  guard partial.stderr_lines.length() == 1 &&
    partial.stderr_lines[0].contains("Invalid character") else {
    fail("expected partial inputs output before parse error")
  }
  let caught_inputs = run_cli(
    ["jqx", "-c", "-n", "try inputs catch ."],
    "1\n{bad}\n",
  )
  @debug.assert_eq(caught_inputs.stderr_lines, [])
  @debug.assert_eq(caught_inputs.stdout_lines.length(), 2)
  @debug.assert_eq(caught_inputs.stdout_lines[0], "1")
  guard caught_inputs.stdout_lines[1].contains("Invalid character") else {
    fail("expected caught inputs parse error after prefix output")
  }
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
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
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
test "run cli direct input raw string parity case" {
  @debug.assert_eq(format_output(true, false, @lib.Value::string("bar")), "bar")
  let result = run_cli(["jqx", "-r", ".foo", "{\"foo\":\"bar\"}"], "")
  @debug.assert_eq(result.stdout_lines, ["bar"])
  @debug.assert_eq(result.stderr_lines, [])
  @debug.assert_eq(exit_code_matches(result.exit_code, None), true)
}

///|
test "run cli computes -e exit status" {
  let result = run_cli(["jqx", "-e", ".", "null"], "")
  @debug.assert_eq(result.stdout_lines, ["null"])
  @debug.assert_eq(result.stderr_lines, [])
  @debug.assert_eq(exit_code_matches(result.exit_code, Some(1)), true)
}

///|
test "run cli formats compile errors" {
  let result = run_cli(["jqx", ".['x']", "null"], "")
  @debug.assert_eq(exit_code_matches(result.exit_code, Some(3)), true)
  @debug.assert_eq(result.stdout_lines, [])
  guard result.stderr_lines.length() == 1 &&
    result.stderr_lines[0].contains("jqx: error (at <stdin>:1:3):") &&
    result.stderr_lines[0].contains("Invalid character") else {
    fail("expected formatted compile error line")
  }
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
    @debug.assert_eq(r.stderr_lines, ["jqx: error: e"])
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
    @debug.assert_eq(r.stderr_lines, ["jqx: error: e"])
  }
}

///|
test "raw-output0 rejects embedded NUL and processes the next input" {
  let r = run_cli(["jqx", "--raw-output0", "."], "\"a\\u0000b\"\n\"ok\"")
  @debug.assert_eq(r.stdout_lines, ["ok"])
  @debug.assert_eq(r.stderr_lines, [
    "jqx: error: Cannot dump a string containing NUL with --raw-output0 option",
  ])
  @debug.assert_eq(r.exit_code, Some(5))
}

///|
test "run cli runtime error parity corpus case" {
  let result = run_cli(["jqx", ".[] | tonumber", "[1,\"x\"]"], "")
  @debug.assert_eq(exit_code_matches(result.exit_code, Some(5)), true)
  guard result.stdout_lines == ["1"] &&
    result.stderr_lines.length() == 1 &&
    result.stderr_lines[0].contains("cannot be parsed as a number") else {
    fail("expected partial output on stdout and runtime error on stderr")
  }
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
    mid.stderr_lines[0].contains("Invalid character") else {
    fail("expected mid-stream BOM parse error")
  }
}

///|
test "run cli emits earlier inputs before a later parse error" {
  let result = run_cli(["jqx", "."], "1\n{")
  @debug.assert_eq(result.stdout_lines, ["1"])
  @debug.assert_eq(result.stderr_lines, ["jqx: error: Unexpected end of file"])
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
    "jqx: error: e", "jqx: error: Unexpected end of file",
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
test "parse json value end reports structured and string eof errors" {
  guard (try parse_json_value_end("{\"a\":1", 0) catch {
    _ => true
  } noraise {
    _ => false
  }) else {
    fail("expected parse error for unclosed object")
  }
  guard (try parse_json_value_end("{]", 0) catch {
    _ => true
  } noraise {
    _ => false
  }) else {
    fail("expected parse error for mismatched braces")
  }
  guard (try parse_json_value_end("\"abc", 0) catch {
    _ => true
  } noraise {
    _ => false
  }) else {
    fail("expected parse error for unclosed string")
  }
}

///|
test "parse json value end handles escaped quotes" {
  let structured = "{\"a\":\"b\\\"c\"}"
  let string_value = "\"a\\\"b\""
  @debug.assert_eq(parse_json_value_end(structured, 0), structured.length())
  @debug.assert_eq(parse_json_value_end(string_value, 0), string_value.length())
}

///|
test "parse raw lines handles empty and no-trailing-newline" {
  let cfg = {
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: true,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    seq: false,
    module_search_paths: [],
    filter: ".",
    inputs: [],
  }
  @debug.assert_eq(parse_cli_inputs(cfg, ""), [])
  @debug.assert_eq(parse_cli_inputs(cfg, "last"), [@lib.Value::string("last")])
}

///|
test "render error lines skips empties and falls back on blank input" {
  @debug.assert_eq(render_error_lines("line1\n\nline2\n"), [
    "jqx: error: line1", "jqx: error: line2",
  ])
  @debug.assert_eq(render_error_lines(""), ["jqx: error: "])
}

///|
test "cli reads stdin only for parsed stdin input" {
  @debug.assert_eq(cli_needs_stdin(["jqx"]), true)
  @debug.assert_eq(cli_needs_stdin(["jqx", "."]), true)
  @debug.assert_eq(cli_needs_stdin(["jqx", ".", "1"]), false)
  @debug.assert_eq(cli_needs_stdin(["jqx", "-n", "."]), false)
  @debug.assert_eq(cli_needs_stdin(["jqx", "-n", "inputs"]), true)
  @debug.assert_eq(cli_needs_stdin(["jqx", "-n", "def input: 1; input"]), false)
  @debug.assert_eq(
    cli_needs_stdin(["jqx", "-n", "def f(input): first(input); f(3)"]),
    false,
  )
  @debug.assert_eq(cli_needs_stdin(["jqx", "-n", "def f: input; f"]), true)
  @debug.assert_eq(
    cli_needs_stdin(["jqx", ".", "cmd/testdata/first.json"]),
    false,
  )
  @debug.assert_eq(cli_needs_stdin(["jqx", ".", "-"]), true)
  @debug.assert_eq(
    cli_needs_stdin(["jqx", "-n", "inputs", "cmd/testdata/first.json"]),
    false,
  )
  @debug.assert_eq(cli_needs_stdin(["jqx", "-n", "inputs", "-"]), true)
  @debug.assert_eq(cli_needs_stdin(["jqx", "-n", ".", "-"]), false)
  @debug.assert_eq(cli_needs_stdin(["jqx", "-L"]), false)
}

///|
test "configure module search paths accepts explicit paths" {
  configure_module_search_paths({
    raw: false,
    raw_zero: false,
    compact: false,
    raw_input: false,
    no_input: false,
    exit_status: false,
    slurp: false,
    stream: false,
    seq: false,
    module_search_paths: ["third_party/jq-tests/tests/modules"],
    filter: ".",
    inputs: [],
  })
  @lib.clear_module_search_paths()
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
