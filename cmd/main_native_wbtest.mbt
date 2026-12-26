///|
// Source under test: cmd/main_cli.mbt

///|
test "run cli native module path parity case" {
  @lib.clear_module_sources()
  @lib.clear_module_search_paths()
  let result = run_cli(
    [
      "jqx", "-n", "-L", "third_party/jq-tests/tests/modules", "import \"a\" as foo; foo::a",
    ],
    "",
  )
  @debug.assert_eq(result.stdout_lines, ["\"a\""])
  @debug.assert_eq(result.stderr_lines, [])
  @debug.assert_eq(result.exit_code, None)
  @lib.clear_module_search_paths()
  @lib.clear_module_sources()
}

///|
test "run cli native file operands track filename and line numbers" {
  let result = run_cli(
    [
      "jqx", "-c", "[input_filename,input_line_number,.]", "cmd/testdata/first.json",
      "cmd/testdata/second.json",
    ],
    "",
  )
  @debug.assert_eq(result.stdout_lines, [
    "[\"cmd/testdata/first.json\",1,1]", "[\"cmd/testdata/first.json\",2,2]", "[\"cmd/testdata/second.json\",1,3]",
  ])
  @debug.assert_eq(result.stderr_lines, [])
  @debug.assert_eq(result.exit_code, None)
  let pulled = run_cli(
    [
      "jqx", "-n", "-c", "input | [input_filename,input_line_number,.]", "cmd/testdata/first.json",
      "cmd/testdata/second.json",
    ],
    "",
  )
  @debug.assert_eq(pulled.stdout_lines, ["[\"cmd/testdata/first.json\",1,1]"])
  @debug.assert_eq(pulled.stderr_lines, [])
}

///|
test "run cli native file operands support slurp, raw, stream, and stdin" {
  let slurped = run_cli(
    [
      "jqx", "-s", "-c", "[input_filename,input_line_number,.]", "cmd/testdata/first.json",
      "cmd/testdata/second.json",
    ],
    "",
  )
  @debug.assert_eq(slurped.stdout_lines, [
    "[\"cmd/testdata/second.json\",1,[1,2,3]]",
  ])
  @debug.assert_eq(slurped.stderr_lines, [])
  let raw = run_cli(
    [
      "jqx", "-R", "-s", "-c", "[input_filename,input_line_number,.]", "cmd/testdata/first.json",
      "cmd/testdata/second.json",
    ],
    "",
  )
  @debug.assert_eq(raw.stdout_lines, [
    "[\"cmd/testdata/second.json\",1,\"1\\n2\\n3\\n\"]",
  ])
  @debug.assert_eq(raw.stderr_lines, [])
  let stream = run_cli(
    [
      "jqx", "-c", "--stream", "[input_filename,input_line_number,.]", "cmd/testdata/first.json",
      "cmd/testdata/second.json",
    ],
    "",
  )
  @debug.assert_eq(stream.stdout_lines, [
    "[\"cmd/testdata/first.json\",1,[[],1]]", "[\"cmd/testdata/first.json\",2,[[],2]]",
    "[\"cmd/testdata/second.json\",1,[[],3]]",
  ])
  @debug.assert_eq(stream.stderr_lines, [])
  let stdin = run_cli(
    ["jqx", "-c", "[input_filename,input_line_number,.]", "-"],
    "7\n",
  )
  @debug.assert_eq(stdin.stdout_lines, ["[\"<stdin>\",1,7]"])
  @debug.assert_eq(stdin.stderr_lines, [])
}

///|
test "run cli native file operands report missing files lazily" {
  let missing = run_cli(
    ["jqx", "-c", ".", "cmd/testdata/first.json", "cmd/testdata/missing.json"],
    "",
  )
  @debug.assert_eq(missing.stdout_lines, ["1", "2"])
  @debug.assert_eq(missing.stderr_lines, [
    "jqx: error: Could not open file cmd/testdata/missing.json: No such file or directory",
  ])
  @debug.assert_eq(missing.exit_code, Some(2))
  let slurped = run_cli(
    [
      "jqx", "-s", "-c", "[input_filename,input_line_number,.]", "cmd/testdata/first.json",
      "cmd/testdata/missing.json",
    ],
    "",
  )
  @debug.assert_eq(slurped.stdout_lines, [
    "[\"cmd/testdata/missing.json\",0,[1,2]]",
  ])
  @debug.assert_eq(slurped.stderr_lines, missing.stderr_lines)
  @debug.assert_eq(slurped.exit_code, Some(2))
  let pulled = run_cli(
    [
      "jqx", "-n", "-c", "inputs", "cmd/testdata/first.json", "cmd/testdata/missing.json",
    ],
    "",
  )
  @debug.assert_eq(pulled.stdout_lines, ["1", "2"])
  @debug.assert_eq(pulled.stderr_lines, missing.stderr_lines)
  @debug.assert_eq(pulled.exit_code, Some(2))
  let unused = run_cli(
    ["jqx", "-n", "-c", ".", "cmd/testdata/missing.json"],
    "",
  )
  @debug.assert_eq(unused.stdout_lines, ["null"])
  @debug.assert_eq(unused.stderr_lines, [])
  @debug.assert_eq(unused.exit_code, None)
}

///|
test "run cli native file-backed options load filters and named files" {
  let from_file = run_cli(["jqx", "-f", "cmd/testdata/add_ten.jq"], "1\n2\n")
  @debug.assert_eq(from_file.stdout_lines, ["11", "12"])
  @debug.assert_eq(from_file.stderr_lines, [])
  @debug.assert_eq(from_file.exit_code, None)
  let named = run_cli(
    [
      "jqx", "-n", "-c", "--slurpfile", "s", "cmd/testdata/first.json", "--rawfile",
      "r", "cmd/testdata/second.json", "$s, $r, $ARGS.named",
    ],
    "",
  )
  @debug.assert_eq(named.stdout_lines, [
    "[1,2]", "\"3\\n\"", "{\"s\":[1,2],\"r\":\"3\\n\"}",
  ])
  @debug.assert_eq(named.stderr_lines, [])
  @debug.assert_eq(named.exit_code, None)
  let missing_filter = run_cli(["jqx", "-f", "cmd/testdata/missing.jq"], "1\n")
  @debug.assert_eq(missing_filter.stdout_lines, [])
  @debug.assert_eq(missing_filter.stderr_lines, [
    "jqx: error: Could not open file cmd/testdata/missing.jq: No such file or directory",
  ])
  @debug.assert_eq(missing_filter.exit_code, Some(2))
  let missing_slurpfile = run_cli(
    ["jqx", "-n", "--slurpfile", "s", "cmd/testdata/missing.json", "$s"],
    "",
  )
  @debug.assert_eq(missing_slurpfile.exit_code, Some(2))
  guard missing_slurpfile.stderr_lines.length() == 1 &&
    missing_slurpfile.stderr_lines[0].has_prefix(
      "jqx: error: Bad JSON in --slurpfile s cmd/testdata/missing.json:",
    ) else {
    fail("expected slurpfile open error")
  }
}
