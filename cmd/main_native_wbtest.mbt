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
test "run cli native module data imports includes and modulemeta" {
  let modules = "third_party/jq-tests/tests/modules"
  let data = run_cli(
    ["jqx", "-n", "-c", "-L", modules, "import \"data\" as $d; [$d, $d::d]"],
    "",
  )
  @debug.assert_eq(data.stdout_lines, [
    "[[{\"this\":\"is a test\",\"that\":\"is too\"}],[{\"this\":\"is a test\",\"that\":\"is too\"}]]",
  ])
  @debug.assert_eq(data.stderr_lines, [])
  let included = run_cli(
    ["jqx", "-n", "-c", "-L", modules, "include \"c\"; [a, c]"],
    "",
  )
  @debug.assert_eq(included.stdout_lines, ["[0,\"acmehbah\"]"])
  @debug.assert_eq(included.stderr_lines, [])
  let meta = run_cli(["jqx", "-c", "-L", modules, "modulemeta"], "\"c\"")
  @debug.assert_eq(meta.stdout_lines, [
    "{\"whatever\":null,\"deps\":[{\"as\":\"foo\",\"is_data\":false,\"relpath\":\"a\"},{\"search\":\"./\",\"as\":\"d\",\"is_data\":false,\"relpath\":\"d\"},{\"search\":\"./\",\"as\":\"d2\",\"is_data\":false,\"relpath\":\"d\"},{\"search\":\"./../lib/jq\",\"as\":\"e\",\"is_data\":false,\"relpath\":\"e\"},{\"search\":\"./../lib/jq\",\"as\":\"f\",\"is_data\":false,\"relpath\":\"f\"},{\"as\":\"d\",\"is_data\":true,\"relpath\":\"data\"}],\"defs\":[\"a/0\",\"c/0\"]}",
  ])
  @debug.assert_eq(meta.stderr_lines, [])
  let missing = run_cli(
    ["jqx", "-c", "-L", modules, "modulemeta"],
    "\"missing\"",
  )
  @debug.assert_eq(missing.stdout_lines, [])
  @debug.assert_eq(missing.exit_code, Some(5))
  @debug.assert_eq(
    missing.stderr_lines.length() == 1 &&
    missing.stderr_lines[0].contains("module not found: missing"),
    true,
  )
  let invalid_name = run_cli(
    ["jqx", "-n", "-c", "-L", modules, "import \"b/b\" as foo; 1"],
    "",
  )
  @debug.assert_eq(invalid_name.stdout_lines, [])
  @debug.assert_eq(invalid_name.stderr_lines, [
    "jqx: error: module names must not have equal consecutive components: b/b", "",
    "jqx: 1 compile error",
  ])
  @debug.assert_eq(invalid_name.exit_code, Some(3))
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
  let first_missing = run_cli(
    ["jqx", "-c", ".", "cmd/testdata/missing.json", "cmd/testdata/first.json"],
    "",
  )
  @debug.assert_eq(first_missing.stdout_lines, ["1", "2"])
  @debug.assert_eq(first_missing.stderr_lines, [
    "jqx: error: Could not open file cmd/testdata/missing.json: No such file or directory",
  ])
  @debug.assert_eq(first_missing.exit_code, Some(2))
  let middle_missing = run_cli(
    [
      "jqx", "-c", ".", "cmd/testdata/first.json", "cmd/testdata/missing.json", "cmd/testdata/second.json",
    ],
    "",
  )
  @debug.assert_eq(middle_missing.stdout_lines, ["1", "2", "3"])
  @debug.assert_eq(middle_missing.stderr_lines, first_missing.stderr_lines)
  @debug.assert_eq(middle_missing.exit_code, Some(2))
  let two_missing = run_cli(
    [
      "jqx", "-c", ".", "cmd/testdata/missing.json", "cmd/testdata/missing2.json",
    ],
    "",
  )
  @debug.assert_eq(two_missing.stdout_lines, [])
  @debug.assert_eq(two_missing.stderr_lines.length(), 2)
  @debug.assert_eq(two_missing.exit_code, Some(2))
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
  let slurped_first_missing = run_cli(
    [
      "jqx", "-s", "-c", ".", "cmd/testdata/missing.json", "cmd/testdata/first.json",
    ],
    "",
  )
  @debug.assert_eq(slurped_first_missing.stdout_lines, ["[1,2]"])
  @debug.assert_eq(
    slurped_first_missing.stderr_lines,
    first_missing.stderr_lines,
  )
  @debug.assert_eq(slurped_first_missing.exit_code, Some(2))
}

///|
test "run cli native file-backed options load filters and named files" {
  let from_file = run_cli(["jqx", "-f", "cmd/testdata/add_ten.jq"], "1\n2\n")
  @debug.assert_eq(from_file.stdout_lines, ["11", "12"])
  @debug.assert_eq(from_file.stderr_lines, [])
  @debug.assert_eq(from_file.exit_code, None)
  let from_file_flag_order = run_cli(
    ["jqx", "-f", "-c", "cmd/testdata/add_ten.jq", "cmd/testdata/first.json"],
    "",
  )
  @debug.assert_eq(from_file_flag_order.stdout_lines, ["11", "12"])
  @debug.assert_eq(from_file_flag_order.stderr_lines, [])
  @debug.assert_eq(from_file_flag_order.exit_code, None)
  let repeated_from_file = run_cli(
    ["jqx", "-f", "cmd/testdata/add_ten.jq", "-f", "cmd/testdata/second.json"],
    "",
  )
  @debug.assert_eq(repeated_from_file.stdout_lines, ["13"])
  @debug.assert_eq(repeated_from_file.stderr_lines, [])
  @debug.assert_eq(repeated_from_file.exit_code, None)
  let repeated_from_file_no_input = run_cli(
    ["jqx", "-f", "-f", "cmd/testdata/add_ten.jq"],
    "",
  )
  @debug.assert_eq(repeated_from_file_no_input.stdout_lines, [])
  @debug.assert_eq(repeated_from_file_no_input.stderr_lines, [])
  @debug.assert_eq(repeated_from_file_no_input.exit_code, None)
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
    "jqx: Could not open cmd/testdata/missing.jq: No such file or directory",
  ])
  @debug.assert_eq(missing_filter.exit_code, Some(2))
  let missing_slurpfile = run_cli(
    ["jqx", "-n", "--slurpfile", "s", "cmd/testdata/missing.json", "$s"],
    "",
  )
  @debug.assert_eq(missing_slurpfile.exit_code, Some(2))
  @debug.assert_eq(missing_slurpfile.stderr_lines, [
    "jqx: Bad JSON in --slurpfile s cmd/testdata/missing.json: Could not open cmd/testdata/missing.json: No such file or directory",
  ])
  let missing_rawfile = run_cli(
    ["jqx", "-n", "--rawfile", "r", "cmd/testdata/missing.txt", "$r"],
    "",
  )
  @debug.assert_eq(missing_rawfile.exit_code, Some(2))
  @debug.assert_eq(missing_rawfile.stderr_lines, [
    "jqx: Bad JSON in --rawfile r cmd/testdata/missing.txt: Could not open cmd/testdata/missing.txt: No such file or directory",
  ])
}

///|
test "run cli native deep non-tail recursion uses the large stack budget" {
  let outputs : Array[Array[String]] = []
  let errors : Array[Array[String]] = []
  let exits : Array[Int32?] = []
  let code = run_with_large_stack(fn() {
    let result = run_cli(
      [
        "jqx", "-n", "-c", "def f: if . == 0 then 0 else (. - 1) | 1 + f end; 20000 | f",
      ],
      "",
    )
    outputs.push(result.stdout_lines)
    errors.push(result.stderr_lines)
    exits.push(result.exit_code)
    0
  })
  @debug.assert_eq(code, 0)
  @debug.assert_eq(outputs, [["20000"]])
  @debug.assert_eq(errors, [[]])
  @debug.assert_eq(exits, [None])
}
