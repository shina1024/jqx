///|
// Source under test: core/value_access.mbt, core/json_ops.mbt, core/execute_eval.mbt,
// core/path_ops.mbt, core/collection_ops.mbt

///|
fn value_access_error(filter : String, input : String) -> String {
  try {
    ignore(execute(compile(filter), must_parse(input)))
    ""
  } catch {
    err => err.to_string()
  } noraise {
    _ => ""
  }
}

///|
test "value access static and dynamic forms agree" {
  @debug.assert_eq(
    must_execute(compile(".a, .[\"a\"]"), must_parse("{\"a\":1}")),
    [Value::number(1.0), Value::number(1.0)],
  )
  @debug.assert_eq(
    must_execute(compile(".b, .[\"b\"]"), must_parse("{\"a\":1}")),
    [Value::null(), Value::null()],
  )
  @debug.assert_eq(
    must_execute(
      compile(".[0], .[0.0], .[1.5], .[-1.5], .[nan]"),
      must_parse("[10,20,30]"),
    ),
    [
      Value::number(10.0),
      Value::number(10.0),
      Value::number(20.0),
      Value::number(30.0),
      Value::null(),
    ],
  )
  @debug.assert_eq(
    must_execute(
      compile(".a, .[\"a\"], .[0], .[0.0], .[nan]"),
      must_parse("null"),
    ),
    [Value::null(), Value::null(), Value::null(), Value::null(), Value::null()],
  )
  @debug.assert_eq(
    must_execute(
      compile(".foo?, .[\"foo\"]?, .[0]?, .[true]?"),
      must_parse("1"),
    ),
    [],
  )
  @debug.assert_eq(must_execute(compile(".[{}]?"), must_parse("null")), [
    Value::null(),
  ])
  @debug.assert_eq(
    must_execute(
      compile(".[1.5:2.5], .[{\"start\":1,\"end\":3}]"),
      must_parse("\"abcd\""),
    ),
    [Value::string("bc"), Value::string("bc")],
  )
  @debug.assert_eq(
    must_execute(
      compile(".[{\"start\":1,\"end\":2}], getpath([{\"start\":1,\"end\":2}])"),
      must_parse("\"\\u00E9\\uD83D\\uDE00a\""),
    ),
    [Value::string("\u{1F600}"), Value::string("\u{1F600}")],
  )
}

///|
test "value access errors are shared across static and dynamic paths" {
  @debug.assert_eq(
    value_access_error(".[\"foo\"]", "[10,20,30]"),
    "Cannot index array with string (\"foo\")",
  )
  @debug.assert_eq(
    value_access_error(".[0]", "\"abcd\""),
    "Cannot index string with number (0)",
  )
  @debug.assert_eq(
    value_access_error(".[0]", "{\"a\":1}"),
    "Cannot index object with number (0)",
  )
  @debug.assert_eq(
    value_access_error(".[true]", "null"),
    "Cannot index null with boolean (true)",
  )
  @debug.assert_eq(
    value_access_error(".[\"a\"]", "1"),
    "Cannot index number with string (\"a\")",
  )
}

///|
test "value access parity for has and path helpers" {
  @debug.assert_eq(
    must_execute(
      compile("[has(1.5), has(-0.5), has(-1.5), has(1e100), has(nan)]"),
      must_parse("[10,20,30]"),
    ),
    [
      Value::array([
        Value::boolean(true),
        Value::boolean(true),
        Value::boolean(false),
        Value::boolean(false),
        Value::boolean(false),
      ]),
    ],
  )
  @debug.assert_eq(
    must_execute(
      compile("path(.[1.5]), getpath([1.5])"),
      must_parse("[10,20,30]"),
    ),
    [Value::array([Value::number(1.5)]), Value::number(20.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "(path(.[nan]) | tojson), (path(.[nan])[0] | type), getpath([nan])",
      ),
      must_parse("[10,20,30]"),
    ),
    [Value::string("[null]"), Value::string("number"), Value::null()],
  )
  @debug.assert_eq(
    must_execute(
      compile("getpath([{\"start\":1,\"end\":3}])"),
      must_parse("[10,20,30]"),
    ),
    [Value::array([Value::number(20.0), Value::number(30.0)])],
  )
}
