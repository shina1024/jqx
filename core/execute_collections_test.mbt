///|
// Source under test: core/collection_ops.mbt, core/builtin_collection.mbt, core/builtin_string.mbt,
// core/builtin_collection_nullary.mbt, core/slice_ops.mbt

///|
test "execute contains jq semantics" {
  let array_input = must_parse("[1,{\"x\":2},3]")
  @debug.assert_eq(must_execute(compile("contains([1,3])"), array_input), [
    Value::boolean(true),
  ])
  @debug.assert_eq(
    must_execute(compile("contains([{\"x\":2}])"), array_input),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("contains([{\"x\":9}])"), array_input),
    [Value::boolean(false)],
  )
  @debug.assert_eq(must_execute(compile("contains(([],[3]))"), array_input), [
    Value::boolean(true),
    Value::boolean(true),
  ])
  let repeated_input = must_parse("[1]")
  @debug.assert_eq(must_execute(compile("contains([1,1])"), repeated_input), [
    Value::boolean(true),
  ])
  let object_input = must_parse("{\"a\":1,\"b\":{\"c\":2,\"d\":3}}")
  @debug.assert_eq(
    must_execute(compile("contains({\"b\":{\"c\":2}})"), object_input),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("contains({\"b\":{\"c\":9}})"), object_input),
    [Value::boolean(false)],
  )
  @debug.assert_eq(must_execute(compile("contains({\"z\":1})"), object_input), [
    Value::boolean(false),
  ])
  @debug.assert_eq(must_execute(compile("contains(1)"), must_parse("1")), [
    Value::boolean(true),
  ])
  @debug.assert_eq(must_execute(compile("contains(2)"), must_parse("1")), [
    Value::boolean(false),
  ])
  @debug.assert_eq(
    must_execute(compile("contains(true)"), must_parse("true")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("contains(null)"), must_parse("null")),
    [Value::boolean(true)],
  )
}

///|
test "execute contains/startswith/endswith type errors" {
  let array_input = must_parse("[1,2,3]")
  guard (try execute(compile("contains(2)"), array_input) catch {
    err =>
      err.to_string() ==
      "array ([1,2,3]) and number (2) cannot have their containment checked"
  } noraise {
    _ => false
  }) else {
    fail("expected jq-compatible contains type error for array/number")
  }
  guard (try execute(compile("contains(false)"), must_parse("true")) catch {
    err =>
      err.to_string() ==
      "boolean (true) and boolean (false) cannot have their containment checked"
  } noraise {
    _ => false
  }) else {
    fail("expected jq-compatible contains type error for boolean mismatch")
  }
  let s = must_parse("\"hello\"")
  guard (try execute(compile("startswith(1)"), s) catch {
    err => err.to_string() == "startswith() requires string inputs"
  } noraise {
    _ => false
  }) else {
    fail("expected startswith type error")
  }
  guard (try execute(compile("endswith(1)"), s) catch {
    err => err.to_string() == "endswith() requires string inputs"
  } noraise {
    _ => false
  }) else {
    fail("expected endswith type error")
  }
  let n = must_parse("1")
  guard (try execute(compile("startswith(\"1\")"), n) catch {
    err => err.to_string() == "startswith() requires string inputs"
  } noraise {
    _ => false
  }) else {
    fail("expected startswith type error for non-string input")
  }
}

///|
test "execute inside jq semantics" {
  @debug.assert_eq(must_execute(compile("inside(1)"), must_parse("1")), [
    Value::boolean(true),
  ])
  @debug.assert_eq(must_execute(compile("inside(2)"), must_parse("1")), [
    Value::boolean(false),
  ])
  @debug.assert_eq(
    must_execute(compile("inside([0,1,2,3])"), must_parse("[1,2]")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("inside([0,1,2,3])"), must_parse("[1,4]")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("inside({\"a\":1,\"b\":2})"), must_parse("{\"a\":1}")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("inside({\"a\":1,\"b\":2})"), must_parse("{\"a\":2}")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("inside(\"hello\")"), must_parse("\"ell\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(must_execute(compile("inside((1,2))"), must_parse("1")), [
    Value::boolean(true),
    Value::boolean(false),
  ])
  @debug.assert_eq(must_execute(compile("inside(empty)"), must_parse("1")), [])
}

///|
test "execute inside type errors" {
  guard (try execute(compile("inside(false)"), must_parse("true")) catch {
    err =>
      err.to_string() ==
      "boolean (false) and boolean (true) cannot have their containment checked"
  } noraise {
    _ => false
  }) else {
    fail("expected inside boolean mismatch error")
  }
  guard (try execute(compile("inside(1)"), must_parse("[1]")) catch {
    err =>
      err.to_string() ==
      "number (1) and array ([1]) cannot have their containment checked"
  } noraise {
    _ => false
  }) else {
    fail("expected inside number/array mismatch error")
  }
  guard (try execute(compile("inside([1])"), must_parse("1")) catch {
    err =>
      err.to_string() ==
      "array ([1]) and number (1) cannot have their containment checked"
  } noraise {
    _ => false
  }) else {
    fail("expected inside array/number mismatch error")
  }
}

///|
test "execute has jq semantics" {
  let obj = must_parse("{\"a\":1}")
  @debug.assert_eq(must_execute(compile("has(\"a\")"), obj), [
    Value::boolean(true),
  ])
  @debug.assert_eq(must_execute(compile("has(\"z\")"), obj), [
    Value::boolean(false),
  ])
  @debug.assert_eq(must_execute(compile("has((\"a\",\"z\"))"), obj), [
    Value::boolean(true),
    Value::boolean(false),
  ])
  @debug.assert_eq(must_execute(compile("has(empty)"), obj), [])
  let arr = must_parse("[1,2]")
  @debug.assert_eq(must_execute(compile("has(0)"), arr), [Value::boolean(true)])
  @debug.assert_eq(must_execute(compile("has(2)"), arr), [Value::boolean(false)])
  @debug.assert_eq(must_execute(compile("has((-1,1.9,-0.9))"), arr), [
    Value::boolean(false),
    Value::boolean(true),
    Value::boolean(true),
  ])
  @debug.assert_eq(must_execute(compile("has(empty)"), arr), [])
  let n = must_parse("null")
  @debug.assert_eq(must_execute(compile("has((0,\"a\",true))"), n), [
    Value::boolean(false),
    Value::boolean(false),
    Value::boolean(false),
  ])
}

///|
test "execute has type errors" {
  let obj = must_parse("{\"a\":1}")
  guard (try execute(compile("has(0)"), obj) catch {
    err => err.to_string() == "Cannot check whether object has a number key"
  } noraise {
    _ => false
  }) else {
    fail("expected object has(number) type error")
  }
  let arr = must_parse("[1,2]")
  guard (try execute(compile("has(\"0\")"), arr) catch {
    err => err.to_string() == "Cannot check whether array has a string key"
  } noraise {
    _ => false
  }) else {
    fail("expected array has(string) type error")
  }
  let s = must_parse("\"abc\"")
  guard (try execute(compile("has(0)"), s) catch {
    err => err.to_string() == "Cannot check whether string has a number key"
  } noraise {
    _ => false
  }) else {
    fail("expected string has(number) type error")
  }
}

///|
test "execute in jq semantics" {
  @debug.assert_eq(
    must_execute(compile("\"a\" | in({\"a\":1})"), must_parse("null")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("2 | in([10,20])"), must_parse("null")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(
      compile("\"a\" | in(({\"a\":1},{\"b\":2}))"),
      must_parse("null"),
    ),
    [Value::boolean(true), Value::boolean(false)],
  )
  @debug.assert_eq(must_execute(compile("0 | in(null)"), must_parse("null")), [
    Value::boolean(false),
  ])
  @debug.assert_eq(must_execute(compile("0 | in(empty)"), must_parse("null")), [])
}

///|
test "execute in type errors" {
  guard (try execute(compile("\"a\" | in(1)"), must_parse("null")) catch {
    err => err.to_string() == "Cannot check whether number has a string key"
  } noraise {
    _ => false
  }) else {
    fail("expected in(number, string) type error")
  }
  guard (try execute(compile("1 | in({\"a\":1})"), must_parse("null")) catch {
    err => err.to_string() == "Cannot check whether object has a number key"
  } noraise {
    _ => false
  }) else {
    fail("expected in(object, number) type error")
  }
  guard (try execute(compile("\"a\" | in([1,2])"), must_parse("null")) catch {
    err => err.to_string() == "Cannot check whether array has a string key"
  } noraise {
    _ => false
  }) else {
    fail("expected in(array, string) type error")
  }
}

///|
test "execute iter non-array errors" {
  let j = must_parse("1")
  let f = compile(".[]")
  guard (try execute(f, j) catch {
    _ => true
  } noraise {
    _ => false
  }) else {
    fail("expected error for iter over non-array/object")
  }
}

///|
test "execute index negative" {
  let j = must_parse("[1,2]")
  @debug.assert_eq(must_execute(compile(".[-1]"), j), [Value::number(2.0)])
  @debug.assert_eq(must_execute(compile(".[-1]?"), j), [Value::number(2.0)])
  @debug.assert_eq(must_execute(compile(".[-3]"), j), [Value::null()])
}

///|
test "execute slice compatibility" {
  let arr = must_parse("[1,2,3]")
  @debug.assert_eq(must_execute(compile(".[1:2]"), arr), [
    Value::array([Value::number(2.0)]),
  ])
  @debug.assert_eq(must_execute(compile(".[1:9]"), arr), [
    Value::array([Value::number(2.0), Value::number(3.0)]),
  ])
  @debug.assert_eq(must_execute(compile(".[-2:]"), arr), [
    Value::array([Value::number(2.0), Value::number(3.0)]),
  ])
  @debug.assert_eq(must_execute(compile(".[:2]"), arr), [
    Value::array([Value::number(1.0), Value::number(2.0)]),
  ])
  @debug.assert_eq(must_execute(compile(".[0:-0.5]"), arr), [
    Value::array([Value::number(1.0), Value::number(2.0), Value::number(3.0)]),
  ])
  @debug.assert_eq(must_execute(compile(".[1:-0.5]"), arr), [
    Value::array([Value::number(2.0), Value::number(3.0)]),
  ])
  @debug.assert_eq(must_execute(compile(".[{\"start\":0,\"end\":1}]"), arr), [
    Value::array([Value::number(1.0)]),
  ])
  @debug.assert_eq(must_execute(compile(".[[1,2]]"), must_parse("[1,2,1,2]")), [
    must_parse("[0,2]"),
  ])
  let s = must_parse("\"abcd\"")
  @debug.assert_eq(must_execute(compile(".[1:3]"), s), [Value::string("bc")])
  @debug.assert_eq(must_execute(compile(".[-2:]"), s), [Value::string("cd")])
  @debug.assert_eq(must_execute(compile(".[:2]"), s), [Value::string("ab")])
  @debug.assert_eq(must_execute(compile(".[2:2]"), s), [Value::string("")])
  let n = must_parse("null")
  @debug.assert_eq(must_execute(compile(".[1:2]"), n), [Value::null()])
  @debug.assert_eq(must_execute(compile(".[1:2]?"), n), [Value::null()])
  let num = must_parse("1")
  guard (try execute(compile(".[1:2]"), num) catch {
    err =>
      err.to_string() ==
      "Cannot index number with object ({\"start\":1,\"end\":2})"
  } noraise {
    _ => false
  }) else {
    fail("expected type error for number slice")
  }
  guard (try execute(compile(".[{\"start\":0}]"), arr) catch {
    err => err.to_string() == "Array/string slice indices must be integers"
  } noraise {
    _ => false
  }) else {
    fail("expected missing slice bound error")
  }
  @debug.assert_eq(must_execute(compile(".[1:2]?"), num), [])
}

///|
test "execute unicode string length and slice compatibility" {
  @debug.assert_eq(
    must_execute(compile("length"), must_parse("\"\\uD83D\\uDE00\"")),
    [Value::number(1.0)],
  )
  @debug.assert_eq(
    must_execute(compile("length"), must_parse("\"\\u00E9\\uD83D\\uDE00\"")),
    [Value::number(2.0)],
  )
  let s = must_parse("\"\\u00E9\\uD83D\\uDE00a\"")
  @debug.assert_eq(must_execute(compile(".[1:2]"), s), [
    Value::string("\u{1F600}"),
  ])
  @debug.assert_eq(must_execute(compile(".[0:3]"), s), [
    Value::string("\u{00E9}\u{1F600}a"),
  ])
  @debug.assert_eq(must_execute(compile(".[:2]"), s), [
    Value::string("\u{00E9}\u{1F600}"),
  ])
  @debug.assert_eq(must_execute(compile(".[2:]"), s), [Value::string("a")])
  @debug.assert_eq(must_execute(compile(".[-2:]"), s), [
    Value::string("\u{1F600}a"),
  ])
  @debug.assert_eq(must_execute(compile(".[-2:-1]"), s), [
    Value::string("\u{1F600}"),
  ])
}

///|
test "execute dynamic slice compatibility" {
  @debug.assert_eq(
    must_execute(compile(".[:rindex(\"x\")]"), must_parse("\"正xyz\"")),
    [Value::string("正")],
  )
  @debug.assert_eq(
    must_execute(
      compile("map([1,2][0:.])"),
      must_parse("[-1, 1, 2, 3, 1000000000000000000]"),
    ),
    [
      Value::array([
        Value::array([Value::number(1.0)]),
        Value::array([Value::number(1.0)]),
        Value::array([Value::number(1.0), Value::number(2.0)]),
        Value::array([Value::number(1.0), Value::number(2.0)]),
        Value::array([Value::number(1.0), Value::number(2.0)]),
      ]),
    ],
  )
  @debug.assert_eq(
    must_execute(compile("[range(3)] | .[nan:1]"), must_parse("null")),
    [Value::array([Value::number(0.0)])],
  )
  @debug.assert_eq(
    must_execute(compile("[range(3)] | .[1:nan]"), must_parse("null")),
    [Value::array([Value::number(1.0), Value::number(2.0)])],
  )
  guard (try
    execute(compile("[range(3)] | .[\"x\":1]"), must_parse("null"))
  catch {
    err => err.to_string() == "Array/string slice indices must be integers"
  } noraise {
    _ => false
  }) else {
    fail("expected dynamic slice endpoint type error")
  }
}

///|
test "execute length compatibility" {
  @debug.assert_eq(must_execute(compile("length"), must_parse("null")), [
    Value::number(0.0),
  ])
  @debug.assert_eq(must_execute(compile("length"), must_parse("-3")), [
    Value::number(3.0),
  ])
  @debug.assert_eq(must_execute(compile("length"), must_parse("3.14")), [
    Value::number(3.14),
  ])
}

///|
test "execute keys array compatibility" {
  let j = must_parse("[10,20]")
  @debug.assert_eq(must_execute(compile("keys"), j), [
    Value::array([Value::number(0.0), Value::number(1.0)]),
  ])
}

///|
test "execute unicode object key ordering compatibility" {
  let obj = must_parse("{\"10\":1,\"2\":2,\"a\":3,\"1\":4}")
  @debug.assert_eq(must_execute(compile("keys"), obj), [
    Value::array([
      Value::string("1"),
      Value::string("10"),
      Value::string("2"),
      Value::string("a"),
    ]),
  ])
  @debug.assert_eq(must_execute(compile("keys_unsorted"), obj), [
    Value::array([
      Value::string("10"),
      Value::string("2"),
      Value::string("a"),
      Value::string("1"),
    ]),
  ])
}
