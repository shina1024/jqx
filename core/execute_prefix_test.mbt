///|
// Source under test: core/execute_prefix.mbt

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
