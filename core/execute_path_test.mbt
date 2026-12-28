///|
// Source under test: core/path_ops.mbt, core/builtin_path.mbt,
// core/slice_ops.mbt, core/builtin_stream_nullary.mbt

///|
test "execute getpath compatibility" {
  let j = must_parse("{\"a\":[1,2],\"b\":{\"c\":3}}")
  @debug.assert_eq(must_execute(compile("getpath([\"a\",1])"), j), [
    Value::number(2.0),
  ])
  @debug.assert_eq(must_execute(compile("getpath([\"b\",\"c\"])"), j), [
    Value::number(3.0),
  ])
  @debug.assert_eq(must_execute(compile("getpath([\"a\",9])"), j), [
    Value::null(),
  ])
  @debug.assert_eq(must_execute(compile("getpath([\"x\"])"), j), [Value::null()])
  @debug.assert_eq(
    must_execute(compile("getpath(( [\"a\",0], [\"a\",1] ))"), j),
    [Value::number(1.0), Value::number(2.0)],
  )
  @debug.assert_eq(must_execute(compile("getpath([])"), j), [j])
  @debug.assert_eq(must_execute(compile("getpath(empty)"), j), [])
  @debug.assert_eq(
    must_execute(compile("getpath([1.9])"), must_parse("[10,20,30]")),
    [Value::number(20.0)],
  )
  @debug.assert_eq(
    must_execute(compile("getpath([\"a\"])"), must_parse("null")),
    [Value::null()],
  )
  @debug.assert_eq(must_execute(compile("getpath([0])"), must_parse("null")), [
    Value::null(),
  ])
  @debug.assert_eq(must_execute(compile("getpath([{}])"), must_parse("null")), [
    Value::null(),
  ])
}

///|
test "execute getpath errors" {
  guard (try execute(compile("getpath(\"a\")"), must_parse("{\"a\":1}")) catch {
    err => err.to_string() == "Path must be specified as an array"
  } noraise {
    _ => false
  }) else {
    fail("expected getpath path-array type error")
  }
  guard (try execute(compile("getpath([\"a\"])"), must_parse("1")) catch {
    err => err.to_string() == "Cannot index number with string (\"a\")"
  } noraise {
    _ => false
  }) else {
    fail("expected getpath number string-index error")
  }
  guard (try execute(compile("getpath([0])"), must_parse("{\"a\":1}")) catch {
    err => err.to_string() == "Cannot index object with number (0)"
  } noraise {
    _ => false
  }) else {
    fail("expected getpath object number-index error")
  }
  guard (try execute(compile("getpath([\"a\"])"), must_parse("[1,2]")) catch {
    err => err.to_string() == "Cannot index array with string (\"a\")"
  } noraise {
    _ => false
  }) else {
    fail("expected getpath array string-index error")
  }
  guard (try execute(compile("getpath([true])"), must_parse("null")) catch {
    err => err.to_string() == "Cannot index null with boolean (true)"
  } noraise {
    _ => false
  }) else {
    fail("expected getpath null boolean-index error")
  }
  guard (try execute(compile("getpath([[]])"), must_parse("null")) catch {
    err => err.to_string() == "Cannot index null with array ([])"
  } noraise {
    _ => false
  }) else {
    fail("expected getpath null array-index error")
  }
}

///|
test "execute setpath compatibility" {
  @debug.assert_eq(
    must_execute(compile("setpath([\"a\"];2)"), must_parse("{\"a\":1}")),
    [Value::object({ "a": Value::number(2.0) })],
  )
  @debug.assert_eq(
    must_execute(compile("setpath([\"a\",\"b\"];1)"), must_parse("{}")),
    [Value::object({ "a": Value::object({ "b": Value::number(1.0) }) })],
  )
  @debug.assert_eq(must_execute(compile("setpath([2];1)"), must_parse("[]")), [
    Value::array([Value::null(), Value::null(), Value::number(1.0)]),
  ])
  @debug.assert_eq(
    must_execute(compile("setpath([-1];9)"), must_parse("[0,1]")),
    [Value::array([Value::number(0.0), Value::number(9.0)])],
  )
  @debug.assert_eq(
    must_execute(compile("setpath([1.9];9)"), must_parse("[0,1]")),
    [Value::array([Value::number(0.0), Value::number(9.0)])],
  )
  @debug.assert_eq(
    must_execute(compile("setpath([\"a\"];2)"), must_parse("null")),
    [Value::object({ "a": Value::number(2.0) })],
  )
  @debug.assert_eq(
    must_execute(compile("setpath([0];2)"), must_parse("null")),
    [Value::array([Value::number(2.0)])],
  )
  @debug.assert_eq(
    must_execute(compile("setpath([];2)"), must_parse("{\"a\":1}")),
    [Value::number(2.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile("setpath(([\"a\"],[\"b\"]);(2,3))"),
      must_parse("{\"a\":1}"),
    ),
    [
      Value::object({ "a": Value::number(2.0) }),
      Value::object({ "a": Value::number(1.0), "b": Value::number(2.0) }),
      Value::object({ "a": Value::number(3.0) }),
      Value::object({ "a": Value::number(1.0), "b": Value::number(3.0) }),
    ],
  )
  @debug.assert_eq(
    must_execute(compile("setpath(empty;2)"), must_parse("{\"a\":1}")),
    [],
  )
  @debug.assert_eq(
    must_execute(compile("setpath([\"a\"];empty)"), must_parse("{\"a\":1}")),
    [],
  )
  @debug.assert_eq(
    must_execute(compile("setpath((empty,[\"a\"]);2)"), must_parse("{\"a\":1}")),
    [Value::object({ "a": Value::number(2.0) })],
  )
  @debug.assert_eq(
    must_execute(compile("setpath([\"a\",2];1)"), must_parse("{}")),
    [
      Value::object({
        "a": Value::array([Value::null(), Value::null(), Value::number(1.0)]),
      }),
    ],
  )
  @debug.assert_eq(
    must_execute(compile("setpath([0,\"a\"];1)"), must_parse("[]")),
    [Value::array([Value::object({ "a": Value::number(1.0) })])],
  )
}

///|
test "execute setpath errors" {
  guard (try
    execute(compile("setpath(\"a\";2)"), must_parse("{\"a\":1}"))
  catch {
    err => err.to_string() == "Path must be specified as an array"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath path-array error")
  }
  guard (try
    execute(compile("setpath([{}];2)"), must_parse("{\"a\":1}"))
  catch {
    err => err.to_string() == "Cannot index object with object ({})"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath object-key type error")
  }
  guard (try
    execute(compile("setpath([[\"a\"]];2)"), must_parse("{\"a\":1}"))
  catch {
    err => err.to_string() == "Cannot index object with array ([\"a\"])"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath array-key type error")
  }
  guard (try execute(compile("setpath([\"a\"];2)"), must_parse("[1,2]")) catch {
    err => err.to_string() == "Cannot index array with string (\"a\")"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath array string-index error")
  }
  guard (try execute(compile("setpath([0];2)"), must_parse("{\"a\":1}")) catch {
    err => err.to_string() == "Cannot index object with number (0)"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath object number-index error")
  }
  guard (try execute(compile("setpath([\"a\"];2)"), must_parse("1")) catch {
    err => err.to_string() == "Cannot index number with string (\"a\")"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath number string-index error")
  }
  guard (try execute(compile("setpath([0];2)"), must_parse("1")) catch {
    err => err.to_string() == "Cannot index number with number (0)"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath number index error")
  }
  guard (try execute(compile("setpath([true];2)"), must_parse("null")) catch {
    err => err.to_string() == "Cannot index null with boolean (true)"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath null boolean-index error")
  }
  guard (try execute(compile("setpath([[]];2)"), must_parse("null")) catch {
    err => err.to_string() == "Cannot index null with array ([])"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath null array-index error")
  }
  guard (try
    execute(compile("setpath([(1e308 * 10)];2)"), must_parse("[]"))
  catch {
    err => err.to_string() == "Array index too large"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath array index too large error")
  }
  guard (try
    execute(compile("setpath([134217728];2)"), must_parse("null"))
  catch {
    err => err.to_string() == "Array index too large"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath expansion-limit array index too large error")
  }
  guard (try
    execute(compile("setpath([999999999];2)"), must_parse("null"))
  catch {
    err => err.to_string() == "Array index too large"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath huge array index too large error")
  }
  guard (try
    execute(
      compile("setpath([((1e308 * 10) - (1e308 * 10))];2)"),
      must_parse("[]"),
    )
  catch {
    err => err.to_string() == "Cannot set array element at NaN index"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath NaN index error")
  }
  guard (try execute(compile("setpath([-1];2)"), must_parse("[]")) catch {
    err => err.to_string() == "Out of bounds negative array index"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath negative index error")
  }
  guard (try
    execute(compile("setpath([-999999999];2)"), must_parse("null"))
  catch {
    err => err.to_string() == "Out of bounds negative array index"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath huge negative index error")
  }
  guard (try execute(compile("setpath([\"a\",-1];1)"), must_parse("{}")) catch {
    err => err.to_string() == "Out of bounds negative array index"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath nested negative index error")
  }
  guard (try execute(compile("setpath([{}];2)"), must_parse("[1,2]")) catch {
    err => err.to_string() == "Array/string slice indices must be integers"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath object index-in-array error")
  }
  guard (try execute(compile("setpath([[]];2)"), must_parse("[1,2]")) catch {
    err => err.to_string() == "Cannot update field at array index of array"
  } noraise {
    _ => false
  }) else {
    fail("expected setpath array index-in-array error")
  }
  @debug.assert_eq(
    must_execute(compile("setpath(.foo;empty)"), must_parse("1")),
    [],
  )
  @debug.assert_eq(
    must_execute(compile("setpath(\"a\";empty)"), must_parse("1")),
    [],
  )
}

///|
test "slice paths retain the view until deletion indices are resolved" {
  let input = must_parse("[[0,1,2,3,4],[5,6,7]]")
  @debug.assert_eq(must_execute(compile("path(.[:1][-1][1])"), input), [
    must_parse("[{\"start\":null,\"end\":1},-1,1]"),
  ])
  @debug.assert_eq(must_execute(compile("del(.[0:1][0][1], .[0][0])"), input), [
    must_parse("[[2,3,4],[5,6,7]]"),
  ])
}

///|
test "execute delpaths compatibility" {
  @debug.assert_eq(
    must_execute(
      compile("delpaths([[\"a\"]])"),
      must_parse("{\"a\":1,\"b\":2}"),
    ),
    [Value::object({ "b": Value::number(2.0) })],
  )
  @debug.assert_eq(
    must_execute(
      compile("delpaths([[\"a\",\"b\"],[\"d\"]])"),
      must_parse("{\"a\":{\"b\":1,\"c\":2},\"d\":3}"),
    ),
    [Value::object({ "a": Value::object({ "c": Value::number(2.0) }) })],
  )
  @debug.assert_eq(
    must_execute(compile("delpaths([[1]])"), must_parse("[10,20,30]")),
    [Value::array([Value::number(10.0), Value::number(30.0)])],
  )
  @debug.assert_eq(
    must_execute(compile("delpaths([[1],[0]])"), must_parse("[10,20,30]")),
    [Value::array([Value::number(30.0)])],
  )
  @debug.assert_eq(
    must_execute(compile("delpaths([[-1]])"), must_parse("[10,20,30]")),
    [Value::array([Value::number(10.0), Value::number(20.0)])],
  )
  @debug.assert_eq(
    must_execute(compile("delpaths([[9]])"), must_parse("[10,20,30]")),
    [
      Value::array([
        Value::number(10.0),
        Value::number(20.0),
        Value::number(30.0),
      ]),
    ],
  )
  @debug.assert_eq(
    must_execute(compile("delpaths([[\"a\"],[0],[true]])"), must_parse("null")),
    [Value::null()],
  )
  @debug.assert_eq(
    must_execute(compile("delpaths([[]])"), must_parse("{\"a\":1}")),
    [Value::null()],
  )
  @debug.assert_eq(must_execute(compile("delpaths([[]])"), must_parse("1")), [
    Value::null(),
  ])
  @debug.assert_eq(
    must_execute(
      compile("delpaths([[\"a\",\"x\"]])"),
      must_parse("{\"a\":{\"b\":1}}"),
    ),
    [Value::object({ "a": Value::object({ "b": Value::number(1.0) }) })],
  )
  @debug.assert_eq(
    must_execute(
      compile("delpaths([[\"a\",\"x\"]])"),
      must_parse("{\"a\":null}"),
    ),
    [Value::object({ "a": Value::null() })],
  )
  @debug.assert_eq(
    must_execute(compile("delpaths(empty)"), must_parse("{\"a\":1}")),
    [],
  )
  @debug.assert_eq(
    must_execute(compile("delpaths(([[\"a\"]],[]))"), must_parse("{\"a\":1}")),
    [Value::object(Map([])), Value::object({ "a": Value::number(1.0) })],
  )
}

///|
test "execute delpaths errors" {
  guard (try
    execute(compile("delpaths(\"a\")"), must_parse("{\"a\":1}"))
  catch {
    err => err.to_string() == "Paths must be specified as an array"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths paths-array error")
  }
  guard (try
    execute(compile("delpaths([\"a\"])"), must_parse("{\"a\":1}"))
  catch {
    err => err.to_string() == "Path must be specified as array, not string"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths path type error")
  }
  guard (try execute(compile("delpaths([1])"), must_parse("{\"a\":1}")) catch {
    err => err.to_string() == "Path must be specified as array, not number"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths numeric path type error")
  }
  guard (try execute(compile("delpaths([[\"a\"]])"), must_parse("1")) catch {
    err => err.to_string() == "Cannot delete fields from number"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths scalar delete error")
  }
  guard (try execute(compile("delpaths([[0]])"), must_parse("\"x\"")) catch {
    err => err.to_string() == "Cannot delete fields from string"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths string delete error")
  }
  guard (try execute(compile("delpaths([[0]])"), must_parse("true")) catch {
    err => err.to_string() == "Cannot delete fields from boolean"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths boolean delete error")
  }
  guard (try
    execute(compile("delpaths([[0]])"), must_parse("{\"a\":1}"))
  catch {
    err => err.to_string() == "Cannot delete number field of object"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths object number-field error")
  }
  guard (try
    execute(compile("delpaths([[true]])"), must_parse("{\"a\":1}"))
  catch {
    err => err.to_string() == "Cannot delete boolean field of object"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths object boolean-field error")
  }
  guard (try
    execute(compile("delpaths([[{}]])"), must_parse("{\"a\":1}"))
  catch {
    err => err.to_string() == "Cannot delete object field of object"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths object object-field error")
  }
  guard (try
    execute(compile("delpaths([[[]]])"), must_parse("{\"a\":1}"))
  catch {
    err => err.to_string() == "Cannot delete array field of object"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths object array-field error")
  }
  guard (try
    execute(compile("delpaths([[null]])"), must_parse("{\"a\":1}"))
  catch {
    err => err.to_string() == "Cannot delete null field of object"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths object null-field error")
  }
  guard (try
    execute(compile("delpaths([[\"a\"]])"), must_parse("[1,2]"))
  catch {
    err => err.to_string() == "Cannot delete string element of array"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths array string-element error")
  }
  guard (try execute(compile("delpaths([[true]])"), must_parse("[1,2]")) catch {
    err => err.to_string() == "Cannot delete boolean element of array"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths array boolean-element error")
  }
  guard (try execute(compile("delpaths([[null]])"), must_parse("[1,2]")) catch {
    err => err.to_string() == "Cannot delete null element of array"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths array null-element error")
  }
  guard (try execute(compile("delpaths([[[]]])"), must_parse("[1,2]")) catch {
    err => err.to_string() == "Cannot delete array element of array"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths array array-element error")
  }
  guard (try execute(compile("delpaths([[{}]])"), must_parse("[1,2]")) catch {
    err => err.to_string() == "Array/string slice indices must be integers"
  } noraise {
    _ => false
  }) else {
    fail("expected delpaths array object-index error")
  }
}

///|
test "execute path compatibility" {
  @debug.assert_eq(
    must_execute(compile("path(.foo[0,1])"), must_parse("null")),
    [
      Value::array([Value::string("foo"), Value::number(0.0)]),
      Value::array([Value::string("foo"), Value::number(1.0)]),
    ],
  )
  @debug.assert_eq(
    must_execute(compile("path(.[] | select(.>3))"), must_parse("[1,5,3]")),
    [Value::array([Value::number(1.0)])],
  )
  @debug.assert_eq(must_execute(compile("path(.)"), must_parse("42")), [
    Value::array([]),
  ])
  @debug.assert_eq(must_execute(compile("path(.a[0].b)"), must_parse("null")), [
    Value::array([Value::string("a"), Value::number(0.0), Value::string("b")]),
  ])
  @debug.assert_eq(
    must_execute(
      compile("path(.a[path(.b)[0]])"),
      must_parse("{\"a\":{\"b\":0}}"),
    ),
    [Value::array([Value::string("a"), Value::string("b")])],
  )
  @debug.assert_eq(
    must_execute(compile("[path(..)]"), must_parse("{\"a\":[{\"b\":1}]}")),
    [
      Value::array([
        Value::array([]),
        Value::array([Value::string("a")]),
        Value::array([Value::string("a"), Value::number(0.0)]),
        Value::array([
          Value::string("a"),
          Value::number(0.0),
          Value::string("b"),
        ]),
      ]),
    ],
  )
}

///|
test "execute path destructuring keeps tracked paths" {
  // Upstream #3602; jq 1.8.2 rejects these path expressions.
  @debug.assert_eq(
    must_execute(
      compile("[path({} as {$a} | .), path(. as {$a} | .)]"),
      must_parse("null"),
    ),
    [Value::array([Value::array([]), Value::array([])])],
  )
  @debug.assert_eq(
    must_execute(
      compile("path({meta: {key: \"a\"}} as {meta: {$key}} | .[$key])"),
      must_parse("{\"a\": 1}"),
    ),
    [Value::array([Value::string("a")])],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "[path({key: \"a\"} as {$key} ?// [$key] | .[$key]), path([\"a\"] as {$key} ?// [$key] | .[$key])]",
      ),
      must_parse("{\"a\": 1}"),
    ),
    [
      Value::array([
        Value::array([Value::string("a")]),
        Value::array([Value::string("a")]),
      ]),
    ],
  )
}

///|
test "execute path invalid expression errors" {
  guard (try
    execute(
      compile("path(.a | map(select(.b == 0)))"),
      must_parse("{\"a\":[{\"b\":0}]}"),
    )
  catch {
    err => err.to_string() == "Invalid path expression with result [{\"b\":0}]"
  } noraise {
    _ => false
  }) else {
    fail("expected invalid path expression result error")
  }
  guard (try
    execute(
      compile("path(.a | map(select(.b == 0)) | .[0])"),
      must_parse("{\"a\":[{\"b\":0}]}"),
    )
  catch {
    err =>
      err.to_string() ==
      "Invalid path expression near attempt to access element 0 of [{\"b\":0}]"
  } noraise {
    _ => false
  }) else {
    fail("expected invalid path expression index access error")
  }
  guard (try
    execute(
      compile("path(.a | map(select(.b == 0)) | .c)"),
      must_parse("{\"a\":[{\"b\":0}]}"),
    )
  catch {
    err =>
      err.to_string() ==
      "Invalid path expression near attempt to access element \"c\" of [{\"b\":0}]"
  } noraise {
    _ => false
  }) else {
    fail("expected invalid path expression field access error")
  }
  guard (try
    execute(
      compile("path(.a | map(select(.b == 0)) | .[])"),
      must_parse("{\"a\":[{\"b\":0}]}"),
    )
  catch {
    err =>
      err.to_string() ==
      "Invalid path expression near attempt to iterate through [{\"b\":0}]"
  } noraise {
    _ => false
  }) else {
    fail("expected invalid path expression iterate error")
  }
}

///|
test "execute del compatibility" {
  @debug.assert_eq(
    must_execute(
      compile("del(.[2:4],.[0],.[-2:])"),
      must_parse("[0,1,2,3,4,5,6,7]"),
    ),
    [Value::array([Value::number(1.0), Value::number(4.0), Value::number(5.0)])],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "del(.), del(empty), del((.foo,.bar,.baz) | .[2,3,0]), del(.foo[0], .bar[0], .foo, .baz.bar[0].x)",
      ),
      must_parse("{\"foo\": [0,1,2,3,4], \"bar\": [0,1]}"),
    ),
    [
      Value::null(),
      Value::object({
        "bar": Value::array([Value::number(0.0), Value::number(1.0)]),
        "foo": Value::array([
          Value::number(0.0),
          Value::number(1.0),
          Value::number(2.0),
          Value::number(3.0),
          Value::number(4.0),
        ]),
      }),
      Value::object({
        "bar": Value::array([Value::number(1.0)]),
        "foo": Value::array([Value::number(1.0), Value::number(4.0)]),
      }),
      Value::object({ "bar": Value::array([Value::number(1.0)]) }),
    ],
  )
  @debug.assert_eq(
    must_execute(
      compile("del(.[1], .[-6], .[2], .[-3:9])"),
      must_parse("[0, 1, 2, 3, 4, 5, 6, 7, 8, 9]"),
    ),
    [
      Value::array([
        Value::number(0.0),
        Value::number(3.0),
        Value::number(5.0),
        Value::number(6.0),
        Value::number(9.0),
      ]),
    ],
  )
  @debug.assert_eq(
    must_execute(
      compile("del(.foo)"),
      must_parse("{\"foo\": 42, \"bar\": 9001, \"baz\": 42}"),
    ),
    [
      Value::object({ "bar": Value::number(9001.0), "baz": Value::number(42.0) }),
    ],
  )
  @debug.assert_eq(
    must_execute(
      compile("del(.[1, 2])"),
      must_parse("[\"foo\", \"bar\", \"baz\"]"),
    ),
    [Value::array([Value::string("foo")])],
  )
  @debug.assert_eq(must_execute(compile("del(empty)"), must_parse("1")), [
    Value::number(1.0),
  ])
}

///|
test "execute paths compatibility" {
  let obj = must_parse("{\"a\":1,\"b\":[2,3]}")
  @debug.assert_eq(must_execute(compile("paths"), obj), [
    Value::array([Value::string("a")]),
    Value::array([Value::string("b")]),
    Value::array([Value::string("b"), Value::number(0.0)]),
    Value::array([Value::string("b"), Value::number(1.0)]),
  ])
  @debug.assert_eq(must_execute(compile("paths(type==\"number\")"), obj), [
    Value::array([Value::string("a")]),
    Value::array([Value::string("b"), Value::number(0.0)]),
    Value::array([Value::string("b"), Value::number(1.0)]),
  ])
  @debug.assert_eq(
    must_execute(compile("paths(type==\"array\" or .==3)"), obj),
    [
      Value::array([Value::string("b")]),
      Value::array([Value::string("b"), Value::number(1.0)]),
    ],
  )
  @debug.assert_eq(
    must_execute(compile("paths"), must_parse("[1,[2],{\"a\":3}]")),
    [
      Value::array([Value::number(0.0)]),
      Value::array([Value::number(1.0)]),
      Value::array([Value::number(1.0), Value::number(0.0)]),
      Value::array([Value::number(2.0)]),
      Value::array([Value::number(2.0), Value::string("a")]),
    ],
  )
  @debug.assert_eq(must_execute(compile("paths"), must_parse("1")), [])
  @debug.assert_eq(must_execute(compile("paths"), must_parse("null")), [])
  @debug.assert_eq(must_execute(compile("paths"), must_parse("{}")), [])
  @debug.assert_eq(must_execute(compile("paths"), must_parse("[]")), [])
  @debug.assert_eq(must_execute(compile("paths(.)"), must_parse("1")), [])
  @debug.assert_eq(
    must_execute(compile("paths(values)"), must_parse("{\"a\":null,\"b\":1}")),
    [Value::array([Value::string("b")])],
  )
  @debug.assert_eq(must_execute(compile("paths(empty)"), obj), [])
  @debug.assert_eq(
    must_execute(compile("paths((true,true))"), must_parse("{\"a\":1}")),
    [Value::array([Value::string("a")])],
  )
}

///|
test "execute paths errors" {
  guard (try execute(compile("paths(.foo)"), must_parse("{\"a\":1}")) catch {
    err => err.to_string() == "Cannot index number with string (\"foo\")"
  } noraise {
    _ => false
  }) else {
    fail("expected paths predicate string-index error")
  }
  guard (try execute(compile("paths(.[0])"), must_parse("{\"a\":1}")) catch {
    err => err.to_string() == "Cannot index number with number (0)"
  } noraise {
    _ => false
  }) else {
    fail("expected paths predicate number-index error")
  }
}

///|
test "path preserves raw index and slice keys" {
  let arr = must_parse("[1,2,3]")
  let cases = [
    ("path(.[1.5])", "[1.5]"),
    ("path(.[1.0])", "[1.0]"),
    ("path(.[1e2])", "[1E+2]"),
    ("path(.[1.5]?)", "[1.5]"),
    ("path(.[1.5:2.5])", "[{\"start\":1.5,\"end\":2.5}]"),
    ("path(.[1.0:2.0])", "[{\"start\":1.0,\"end\":2.0}]"),
    ("path(.[null:2])", "[{\"start\":null,\"end\":2}]"),
    ("path(.[1:null])", "[{\"start\":1,\"end\":null}]"),
    ("path(.[{\"start\":0,\"end\":1}])", "[{\"start\":0,\"end\":1}]"),
    (
      "path(.[{\"start\":0,\"end\":1,\"extra\":2}])", "[{\"start\":0,\"end\":1,\"extra\":2}]",
    ),
    ("path(getpath([1.5]))", "[1.5]"),
    ("path(getpath([{\"start\":0,\"end\":1}]))", "[{\"start\":0,\"end\":1}]"),
    (
      "path(getpath([{\"start\":0,\"end\":1}, 0]))", "[{\"start\":0,\"end\":1},0]",
    ),
  ]
  for c in cases {
    @debug.assert_eq(
      must_execute(compile(c.0), arr).map(v => v.to_json_string()),
      [c.1],
    )
  }
}

///|
test "getpath setpath and delpaths support slice object keys" {
  let arr = must_parse("[1,2,3]")
  let text = must_parse("\"abcdef\"")
  @debug.assert_eq(
    must_execute(compile("getpath([{\"start\":0,\"end\":1}])"), arr),
    [must_parse("[1]")],
  )
  @debug.assert_eq(
    must_execute(compile("getpath([{\"start\":1.5,\"end\":2.5}])"), text),
    [must_parse("\"bc\"")],
  )
  @debug.assert_eq(
    must_execute(compile("getpath([[1,2]])"), must_parse("[1,2,1,2]")),
    [must_parse("[0,2]")],
  )
  @debug.assert_eq(
    must_execute(compile("setpath([{\"start\":0,\"end\":1}]; [9])"), arr),
    [must_parse("[9,2,3]")],
  )
  @debug.assert_eq(
    must_execute(
      compile("setpath([{\"start\":0,\"end\":1}]; [9])"),
      must_parse("null"),
    ),
    [must_parse("[9]")],
  )
  @debug.assert_eq(
    must_execute(compile("setpath([{\"start\":0,\"end\":1}, 0]; 9)"), arr),
    [must_parse("[9,2,3]")],
  )
  @debug.assert_eq(
    must_execute(compile("delpaths([[{\"start\":0,\"end\":-0.5}]])"), arr),
    [must_parse("[]")],
  )
  @debug.assert_eq(
    must_execute(compile("del(.[{\"start\":0,\"end\":1}])"), arr),
    [must_parse("[2,3]")],
  )
  @debug.assert_eq(
    must_execute(compile(".[{\"start\":0,\"end\":1}] = [9]"), arr),
    [must_parse("[9,2,3]")],
  )
  @debug.assert_eq(
    must_execute(compile("pick(.[{\"start\":0,\"end\":1}])"), arr),
    [must_parse("[1]")],
  )
}

///|
test "execute path control flow compatibility" {
  let obj = must_parse("{\"a\":[1,2,3],\"b\":4}")
  @debug.assert_eq(must_execute(compile("path(first(.[]))"), obj), [
    Value::array([Value::string("a")]),
  ])
  @debug.assert_eq(must_execute(compile("path(limit(2; .[]))"), obj), [
    Value::array([Value::string("a")]),
    Value::array([Value::string("b")]),
  ])
  @debug.assert_eq(must_execute(compile("path(skip(1; .[]))"), obj), [
    Value::array([Value::string("b")]),
  ])
  @debug.assert_eq(must_execute(compile("path(nth(1; .[]))"), obj), [
    Value::array([Value::string("b")]),
  ])
  @debug.assert_eq(
    must_execute(
      compile("path(recurse(.[]?))"),
      must_parse("{\"a\":{\"b\":1}}"),
    ),
    [
      Value::array([]),
      Value::array([Value::string("a")]),
      Value::array([Value::string("a"), Value::string("b")]),
    ],
  )
  @debug.assert_eq(
    must_execute(
      compile("path(if true then .a else .b end)"),
      must_parse("{\"a\":1,\"b\":2}"),
    ),
    [Value::array([Value::string("a")])],
  )
  @debug.assert_eq(
    must_execute(compile("path(.a // .b)"), must_parse("{\"a\":null,\"b\":2}")),
    [Value::array([Value::string("b")])],
  )
  @debug.assert_eq(
    must_execute(
      compile("path(label $x | .a, break $x)"),
      must_parse("{\"a\":1,\"b\":2}"),
    ),
    [Value::array([Value::string("a")])],
  )
  @debug.assert_eq(
    must_execute(
      compile("path(reduce .[] as $x (.; .))"),
      must_parse("{\"a\":1,\"b\":2}"),
    ),
    [Value::array([])],
  )
  @debug.assert_eq(
    must_execute(
      compile("path(foreach (1) as $x (.; .))"),
      must_parse("{\"a\":1,\"b\":2}"),
    ),
    [Value::array([])],
  )
  @debug.assert_eq(must_execute(compile("path(first)"), must_parse("[1,2]")), [
    Value::array([Value::number(0.0)]),
  ])
  @debug.assert_eq(must_execute(compile("path(last)"), must_parse("[1,2]")), [
    Value::array([Value::number(-1.0)]),
  ])
  @debug.assert_eq(
    must_execute(compile("path(nth(-1))"), must_parse("[1,2]")),
    [Value::array([Value::number(-1.0)])],
  )
  @debug.assert_eq(
    must_execute(
      compile("path(def f: .a; f | .b)"),
      must_parse("{\"a\":{\"b\":1}}"),
    ),
    [Value::array([Value::string("a"), Value::string("b")])],
  )
  @debug.assert_eq(
    must_execute(compile("path(select(true,true))"), must_parse("{\"a\":1}")),
    [Value::array([]), Value::array([])],
  )
  guard (try
    execute(compile("path(.a as $x | $x)"), must_parse("{\"a\":1}"))
  catch {
    err => err.to_string() == "Invalid path expression with result 1"
  } noraise {
    _ => false
  }) else {
    fail("expected invalid path expression for variable result")
  }
  guard (try
    execute(compile("path(try error(\"x\") catch .a)"), must_parse("{\"a\":1}"))
  catch {
    err =>
      err.to_string() ==
      "Invalid path expression near attempt to access element \"a\" of \"x\""
  } noraise {
    _ => false
  }) else {
    fail("expected invalid path expression in catch handler")
  }
}
