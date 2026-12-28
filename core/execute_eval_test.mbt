///|
// Source under test: core/execute_eval.mbt

///|
test "prefix consumers stop unbounded generators" {
  let null_json = Value::null()
  @debug.assert_eq(must_execute(compile("limit(5; repeat(1))"), null_json), [
    Value::number(1.0),
    Value::number(1.0),
    Value::number(1.0),
    Value::number(1.0),
    Value::number(1.0),
  ])
  @debug.assert_eq(
    must_execute(compile("first(range(1000000000))"), null_json),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile("limit(3; range(1000000000) | select(. > 5))"),
      null_json,
    ),
    [Value::number(6.0), Value::number(7.0), Value::number(8.0)],
  )
  @debug.assert_eq(must_execute(compile("nth(5; repeat(1))"), null_json), [
    Value::number(1.0),
  ])
  @debug.assert_eq(must_execute(compile("isempty(repeat(1))"), null_json), [
    Value::boolean(false),
  ])
  @debug.assert_eq(
    must_execute(compile("any(range(1000000000); . == 3)"), null_json),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("all(range(1000000000); . < 3)"), null_json),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(
      compile("limit(3; foreach range(1000000000) as $i (0; . + $i))"),
      null_json,
    ),
    [Value::number(0.0), Value::number(1.0), Value::number(3.0)],
  )
  @debug.assert_eq(
    must_execute(compile("limit(5; recurse(. + 1))"), Value::number(0.0)),
    [
      Value::number(0.0),
      Value::number(1.0),
      Value::number(2.0),
      Value::number(3.0),
      Value::number(4.0),
    ],
  )
}

///|
test "prefix consumers stop through user definitions and parameters" {
  let null_json = Value::null()
  @debug.assert_eq(
    must_execute(compile("def f: range(1000000000); first(f)"), null_json),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(compile("def f: range(1000000000); limit(3; f)"), null_json),
    [Value::number(0.0), Value::number(1.0), Value::number(2.0)],
  )
  @debug.assert_eq(
    must_execute(compile("def f(g): first(g); f(range(1000000000))"), null_json),
    [Value::number(0.0)],
  )
}

///|
test "try catch receives label ids and break propagates through try" {
  @debug.assert_eq(
    must_run_json_text("label $a | label $b | try (break $a) catch .", "null"),
    ["{\"__jq\":0}"],
  )
  @debug.assert_eq(
    must_run_json_text("label $a | label $b | try (break $b) catch .", "null"),
    ["{\"__jq\":1}"],
  )
  @debug.assert_eq(
    must_run_json_text(
      "label $a | [try (1, break $a) catch \"caught\"]", "null",
    ),
    ["[1,\"caught\"]"],
  )
  @debug.assert_eq(must_run_json_text("label $a | [try (break $a)]", "null"), [
    "[]",
  ])
  @debug.assert_eq(
    must_run_json_text("[range(3) | label $a | try (break $a) catch .]", "null"),
    ["[{\"__jq\":0},{\"__jq\":1},{\"__jq\":2}]"],
  )
  @debug.assert_eq(
    must_run_json_text(
      "label $a | (label $b | (try (break $a) catch .)), (label $c | try (break $c) catch .)",
      "null",
    ),
    ["{\"__jq\":0}", "{\"__jq\":2}"],
  )
  @debug.assert_eq(
    must_run_json_text(
      "label $out | . as [$a] ?// $b | {$a, $b}, break $out", "[7]",
    ),
    ["{\"a\":7,\"b\":null}"],
  )
}

///|
test "push-sink evaluation restores lexical state before downstream" {
  let null_json = Value::null()
  @debug.assert_eq(
    must_execute(compile("def f: 1; (def f: 2; f) | f"), null_json),
    [Value::number(1.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile("foreach (1,2,3) as $x (0; . + $x; [$x, .])"),
      null_json,
    ),
    [
      Value::array([Value::number(1.0), Value::number(1.0)]),
      Value::array([Value::number(2.0), Value::number(3.0)]),
      Value::array([Value::number(3.0), Value::number(6.0)]),
    ],
  )
}

///|
test "prefix consumers preserve partial output before errors" {
  let (values, message) = execute_for_cli(
    compile("limit(3; (1, 2, error(\"x\")))"),
    Value::null(),
  )
  @debug.assert_eq(values, [Value::number(1.0), Value::number(2.0)])
  @debug.assert_eq(message, Some("x"))
  let (first_values, first_message) = execute_for_cli(
    compile("first(1, error(\"x\"))"),
    Value::null(),
  )
  @debug.assert_eq(first_values, [Value::number(1.0)])
  @debug.assert_eq(first_message, None)
  let (nth_values, nth_message) = execute_for_cli(
    compile("nth(2; (1, 2, error(\"x\")))"),
    Value::null(),
  )
  @debug.assert_eq(nth_values, [])
  @debug.assert_eq(nth_message, Some("x"))
}

///|
test "full stream builtins preserve partial output before errors" {
  let (while_values, while_message) = execute_for_cli(
    compile("while(. < 3; . + 1 | if . == 2 then error(\"e\") else . end)"),
    Value::number(0.0),
  )
  @debug.assert_eq(while_values, [Value::number(0.0), Value::number(1.0)])
  @debug.assert_eq(while_message, Some("e"))
  let (until_values, until_message) = execute_for_cli(
    compile("until(. >= 3; . + 1 | if . == 2 then error(\"e\") else . end)"),
    Value::number(0.0),
  )
  @debug.assert_eq(until_values, [])
  @debug.assert_eq(until_message, Some("e"))
  let (recurse_values, recurse_message) = execute_for_cli(
    compile(
      "recurse(if . < 3 then . + 1 | if . == 2 then error(\"e\") else . end else empty end)",
    ),
    Value::number(0.0),
  )
  @debug.assert_eq(recurse_values, [Value::number(0.0), Value::number(1.0)])
  @debug.assert_eq(recurse_message, Some("e"))
}

///|
test "prefix try and catch do not catch downstream errors" {
  guard (try
    execute(
      compile(
        "limit(1; try 1 catch 2 | if . == 2 then 99 else error(\"x\") end)",
      ),
      Value::null(),
    )
  catch {
    err => err.to_string() == "x"
  } noraise {
    _ => false
  }) else {
    fail("expected downstream error to bypass try/catch")
  }
  guard (try
    execute(
      compile(
        "limit(1; try 1 catch 2 | if . == 1 then error(\"x\") else . end)",
      ),
      Value::null(),
    )
  catch {
    err => err.to_string() == "x"
  } noraise {
    _ => false
  }) else {
    fail("expected downstream error to bypass catch handler")
  }
  @debug.assert_eq(
    must_execute(
      compile("limit(2; try (1, error(\"x\")) catch \"caught\")"),
      Value::null(),
    ),
    [Value::number(1.0), Value::string("caught")],
  )
  @debug.assert_eq(
    must_execute(
      compile("limit(1; try (1, error(\"x\")) catch 2)"),
      Value::null(),
    ),
    [Value::number(1.0)],
  )
}

///|
test "prefix recurse evaluates next and condition lazily" {
  @debug.assert_eq(
    must_execute(
      compile(
        "limit(2; recurse(.[]?; if . == 2 then error(\"boom\") else true end))",
      ),
      must_parse("[1,2]"),
    ),
    [must_parse("[1,2]"), Value::number(1.0)],
  )
  @debug.assert_eq(
    must_execute(compile("limit(5; recurse(range(1000000000)))"), Value::null()),
    [
      Value::null(),
      Value::number(0.0),
      Value::number(0.0),
      Value::number(0.0),
      Value::number(0.0),
    ],
  )
}

///|
test "prefix repeat re-evaluates on original input" {
  @debug.assert_eq(
    must_execute(compile("limit(5; repeat(1, 2))"), Value::null()),
    [
      Value::number(1.0),
      Value::number(2.0),
      Value::number(1.0),
      Value::number(2.0),
      Value::number(1.0),
    ],
  )
  @debug.assert_eq(
    must_execute(compile("limit(3; repeat(. + 1))"), Value::number(1.0)),
    [Value::number(2.0), Value::number(2.0), Value::number(2.0)],
  )
  @debug.assert_eq(
    must_execute(compile("limit(2; repeat(.*2, error)?)"), Value::number(1.0)),
    [Value::number(2.0)],
  )
}

///|
test "prefix any and all short-circuit conditions" {
  @debug.assert_eq(
    must_execute(compile("any(true; repeat(true))"), Value::null()),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("all(false; repeat(false))"), Value::null()),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("any(true; (true, error(\"x\")))"), Value::null()),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("all(false; (false, error(\"x\")))"), Value::null()),
    [Value::boolean(false)],
  )
}

///|
test "prefix label breaks and stops stream" {
  @debug.assert_eq(
    must_execute(
      compile("first(label $out | (1, break $out) | . + 1)"),
      Value::null(),
    ),
    [Value::number(2.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile("limit(3; label $out | (1, break $out) | . + 1)"),
      Value::null(),
    ),
    [Value::number(2.0)],
  )
}

///|
test "prefix builtin dispatch respects user definitions and parameters" {
  let null_json = Value::null()
  @debug.assert_eq(
    must_execute(compile("def input: 1; first(input)"), null_json),
    [Value::number(1.0)],
  )
  @debug.assert_eq(
    must_execute(compile("def inputs: 2; first(inputs)"), null_json),
    [Value::number(2.0)],
  )
  @debug.assert_eq(
    must_execute(compile("def range($x): 99; first(range(1))"), null_json),
    [Value::number(99.0)],
  )
  @debug.assert_eq(
    must_execute(compile("def f(input): first(input); f(3)"), null_json),
    [Value::number(3.0)],
  )
}

///|
test "inputs pipeline keeps per-value input metadata" {
  let lines = [1, 2, 3]
  let index = [0]
  let next = fn() -> Result[Value?, String] {
    if index[0] >= lines.length() {
      Ok(None)
    } else {
      let line = lines[index[0]]
      index[0] += 1
      Ok(Some(Value::number(line.to_double())))
    }
  }
  let origin = fn() {
    let last = if index[0] == 0 { 0 } else { lines[index[0] - 1] }
    (Value::string("<stdin>"), last)
  }
  let out = execute_with_input(
    compile("inputs | [input_line_number, .]"),
    Value::null(),
    next,
    input_origin=origin,
  ) catch {
    err => fail("execute_with_input failed: " + err.to_string())
  }
  @debug.assert_eq(out, [
    Value::array([Value::number(1.0), Value::number(1.0)]),
    Value::array([Value::number(2.0), Value::number(2.0)]),
    Value::array([Value::number(3.0), Value::number(3.0)]),
  ])
}

///|
test "binary operators follow jq right-outer left-inner order" {
  let null_json = Value::null()
  @debug.assert_eq(must_execute(compile("(1, 2) + (10, 20, 30)"), null_json), [
    Value::number(11.0),
    Value::number(12.0),
    Value::number(21.0),
    Value::number(22.0),
    Value::number(31.0),
    Value::number(32.0),
  ])
  @debug.assert_eq(
    must_execute(compile("limit(100; (1, 2) == (1, 2))"), null_json),
    [
      Value::boolean(true),
      Value::boolean(false),
      Value::boolean(false),
      Value::boolean(true),
    ],
  )
}

///|
test "binary operator errors preserve earlier outputs" {
  let (values, message) = execute_for_cli(
    compile("(1, \"x\") + 1"),
    Value::null(),
  )
  @debug.assert_eq(values, [Value::number(2.0)])
  guard message is Some(text) else { fail("expected error message") }
  @debug.assert_eq(text.contains("cannot be added"), true)
}

///|
test "tail calls trampoline without consuming call depth" {
  let null_json = Value::null()
  @debug.assert_eq(
    must_execute(
      compile("def f: if . == 0 then 0 else . - 1 | f end; 10000 | f"),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile("def f($n): if $n == 0 then 0 else f($n - 1) end; f(10000)"),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def apply(g): g; def f($n): if $n == 0 then 0 else apply(f($n - 1)) end; f(10000)",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
}

///|
test "default tail call budget exceeds one million steps" {
  @debug.assert_eq(@core.DEFAULT_MAX_TAIL_CALL_STEPS > 1000000, true)
}

///|
test "tail calls propagate through generators, try, and label" {
  let null_json = Value::null()
  @debug.assert_eq(
    must_execute(
      compile("def f: if . == 0 then 0 else . - 1 | f end; (10000 | f, 1)"),
      null_json,
    ),
    [Value::number(0.0), Value::number(1.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def f: if . == 0 then 0 else . - 1 | f end; try (10000 | f) catch .",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def f: if . == 0 then 0 else . - 1 | f end; label $out | (10000 | f)",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
}

///|
test "tail calls stay conservative through multi-output generators" {
  let null_json = Value::null()
  @debug.assert_eq(
    must_execute(compile("def g: . + 1; def f: (1,2) | g; f"), null_json),
    [Value::number(2.0), Value::number(3.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile("def g: . + 1; def f: if (true,false) then g else g end; f"),
      null_json,
    ),
    [Value::number(1.0), Value::number(1.0)],
  )
}

///|
test "tail calls pass through single-output helper definitions" {
  let null_json = Value::null()
  @debug.assert_eq(
    must_execute(
      compile(
        "def id: .; def f: if . == 0 then 0 else . - 1 | id | f end; 10000 | f",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def b: .; def a: b; def f: if . == 0 then 0 else . - 1 | a | f end; 10000 | f",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def id: .; def f: if . == 0 then 0 else . - 1 | (if true then id else id end) | f end; 10000 | f",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def id: .; def f: if . == 0 then 0 else (id as $x | . - 1) | f end; 10000 | f",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def id: .; def f(g): if . == 0 then 0 else . - 1 | g | f(g) end; 10000 | f(id)",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def id: .; def apply(g): g; def f: if . == 0 then 0 else . - 1 | apply(id) | f end; 10000 | f",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def apply(g): g; def later: .; def f: if . == 0 then 0 else . - 1 | apply(later) | f end; 10000 | f",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def apply(g): g; def apply2(g): apply(g); def f: if . == 0 then 0 else . - 1 | apply2(.) | f end; 10000 | f",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def id: .; def apply(g): g; def f(g): if . == 0 then 0 else . - 1 | apply(g) | f(g) end; 10000 | f(id)",
      ),
      null_json,
    ),
    [Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def f(g): if . == 0 then 0 else . - 1 | g | f(g) end; 100 | f((0,0))",
      ),
      null_json,
    ),
    [Value::number(0.0), Value::number(0.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "def apply(g): g; def f($x): if . == 0 then 0 else . - 1 | apply($x) | f($x) end; 100 | f((0,0))",
      ),
      null_json,
    ),
    [Value::number(0.0), Value::number(0.0)],
  )
}

///|
test "tail call step budget allows exactly the configured steps" {
  let host = RuntimeHost::default().with_limits(
    max_call_depth=64,
    max_value_depth=10000,
    max_tail_call_steps=100,
  )
  @debug.assert_eq(
    execute_with_host(
      compile("def f: if . == 0 then 0 else . - 1 | f end; 100 | f"),
      Value::null(),
      host,
    ),
    [Value::number(0.0)],
  )
  guard (try
    execute_with_host(
      compile("def f: if . == 0 then 0 else . - 1 | f end; 101 | f"),
      Value::null(),
      host,
    )
  catch {
    err => err.to_string() == "Function call depth exceeded"
  } noraise {
    _ => false
  }) else {
    fail("expected tail call step budget error")
  }
}

///|
test "filter closure depth stays bounded" {
  let host = RuntimeHost::default().with_limits(
    max_call_depth=8,
    max_value_depth=10000,
    max_tail_call_steps=1000,
  )
  guard (try
    execute_with_host(
      compile(
        "def f(g): if . == 0 then 0 else . - 1 | g | f(g | . + 1) end; 2 | f(.)",
      ),
      Value::null(),
      host,
    )
  catch {
    err => err.to_string() == "Function call depth exceeded"
  } noraise {
    _ => false
  }) else {
    fail("expected filter closure depth limit error")
  }
}

///|
test "recurse walks deeply nested values iteratively" {
  let mut deep = Value::null()
  for _ in 0..<9000 {
    deep = Value::array([deep])
  }
  @debug.assert_eq(must_execute(compile("recurse(.[]?)"), deep).length(), 9001)
  @debug.assert_eq(
    must_execute(compile("limit(9001; recurse(.[0]?))"), deep).length(),
    9001,
  )
}

///|
test "generic multi-valued recurse enforces the value depth limit" {
  let host = RuntimeHost::default().with_limits(
    max_call_depth=64,
    max_value_depth=50,
  )
  guard (try
    execute_with_host(compile("recurse(1, 2)"), Value::null(), host)
  catch {
    err => err.to_string() == "Recursion too deep"
  } noraise {
    _ => false
  }) else {
    fail("expected recurse depth error")
  }
}

///|
test "format names allow digits and underscores in keys" {
  @debug.assert_eq(
    must_execute(compile(".@1 \"a\""), must_parse("{\"a\":1}")),
    [Value::number(1.0)],
  )
  @debug.assert_eq(
    must_execute(compile(".@9_x \"a\""), must_parse("{\"a\":3}")),
    [Value::number(3.0)],
  )
  @debug.assert_eq(must_execute(compile("{@1 \"a\": 1}"), Value::null()), [
    must_parse("{\"a\":1}"),
  ])
  @debug.assert_eq(
    must_execute(compile(". as {@9_x \"a\": $x} | $x"), must_parse("{\"a\":4}")),
    [Value::number(4.0)],
  )
}

///|
test "dot dynamic string keys evaluate against the original input" {
  @debug.assert_eq(
    must_execute(compile("{\"a\":\"b\",\"ab\":5}.\"a\\(.a)\""), Value::null()),
    [Value::null()],
  )
  @debug.assert_eq(
    must_execute(
      compile("{\"a\":\"b\",\"ab\":5} | .\"a\\(.a)\""),
      Value::null(),
    ),
    [Value::number(5.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile(". as {\"a\\(1)\": $x} | $x"),
      must_parse("{\"a1\":3}"),
    ),
    [Value::number(3.0)],
  )
}

///|
test "question and fallback operators stay distinct" {
  @debug.assert_eq(must_execute(compile("1? // 2"), Value::null()), [
    Value::number(1.0),
  ])
  @debug.assert_eq(must_execute(compile("1 ?// 2"), Value::null()), [
    Value::number(1.0),
  ])
  @debug.assert_eq(must_execute(compile("null ?// 2"), Value::null()), [
    Value::number(2.0),
  ])
  @debug.assert_eq(must_execute(compile("error(0) ?// 1"), Value::null()), [
    Value::number(1.0),
  ])
}
