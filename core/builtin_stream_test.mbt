///|
// Source under test: core/builtin_stream.mbt, core/builtin_stream_nullary.mbt

///|
test "tostream emits jq-compatible tokens in order" {
  @debug.assert_eq(
    must_run_json_text("tostream", "[1,[2],{\"a\":3},\"x\",null,[],{}]"),
    [
      "[[0],1]", "[[1,0],2]", "[[1,0]]", "[[2,\"a\"],3]", "[[2,\"a\"]]", "[[3],\"x\"]",
      "[[4],null]", "[[5],[]]", "[[6],{}]", "[[6]]",
    ],
  )
  @debug.assert_eq(must_run_json_text("tostream", "{\"b\":1,\"a\":2}"), [
    "[[\"b\"],1]", "[[\"a\"],2]", "[[\"a\"]]",
  ])
  @debug.assert_eq(must_run_json_text("tostream", "{}"), ["[[],{}]"])
  @debug.assert_eq(must_run_json_text("tostream", "[]"), ["[[],[]]"])
  @debug.assert_eq(must_run_json_text("tostream", "1"), ["[[],1]"])
}

///|
test "tostream roundtrips through fromstream" {
  @debug.assert_eq(
    must_run_json_text(
      ". as $dot | fromstream($dot | tostream)", "{\"b\":1,\"a\":{\"d\":2,\"c\":[]}}",
    ),
    ["{\"b\":1,\"a\":{\"d\":2,\"c\":[]}}"],
  )
}

///|
test "limit skip and nth round fractional counts like jq" {
  @debug.assert_eq(must_run_json_text("[limit(1.5; 1,2,3)]", "null"), ["[1,2]"])
  @debug.assert_eq(must_run_json_text("[limit(0.5; 1,2,3)]", "null"), ["[1]"])
  @debug.assert_eq(must_run_json_text("[skip(1.5; 1,2,3)]", "null"), ["[2,3]"])
  @debug.assert_eq(must_run_json_text("[skip(0.5; 1,2,3)]", "null"), ["[1,2,3]"])
  @debug.assert_eq(must_run_json_text("[nth(1.5; 1,2,3)]", "null"), ["[2]"])
  @debug.assert_eq(must_run_json_text("[nth(0.5; 1,2,3)]", "null"), ["[1]"])
}

///|
test "fromstream emits each completed top-level stream value" {
  @debug.assert_eq(must_run_json_text("fromstream(empty)", "null"), [])
  @debug.assert_eq(
    must_run_json_text("[fromstream((1,2) | tostream)]", "null"),
    ["[1,2]"],
  )
  @debug.assert_eq(must_run_json_text("fromstream([[]])", "null"), [])
  @debug.assert_eq(must_run_json_text("fromstream([[0]])", "null"), ["null"])
  @debug.assert_eq(must_run_json_text("fromstream([[0],1],[[0]])", "null"), [
    "[1]",
  ])
  @debug.assert_eq(
    must_run_json_text("fromstream([[0],1],[[1],2],[[1]])", "null"),
    ["[1,2]"],
  )
}

///|
test "walk flattens array child outputs and keeps first object child output" {
  @debug.assert_eq(
    must_run_json_text(
      "walk(if type == \"number\" then ., .+1 else . end)", "[1,2]",
    ),
    ["[1,2,2,3]"],
  )
  @debug.assert_eq(
    must_run_json_text(
      "walk(if type == \"number\" then ., .+1 else . end)", "{\"a\":1,\"b\":2}",
    ),
    ["{\"a\":1,\"b\":2}"],
  )
  @debug.assert_eq(
    must_run_json_text(
      "[walk(if type == \"number\" then ., .+1 else . end)]", "[1,2]",
    ),
    ["[[1,2,2,3]]"],
  )
}

///|
test "repeat stops when its expression is empty" {
  // jq's repeat(empty) never terminates; jqx stops to avoid hanging.
  @debug.assert_eq(must_execute(compile("repeat(empty)"), Value::null()), [])
  @debug.assert_eq(
    must_execute(compile("limit(1; repeat(empty))"), Value::null()),
    [],
  )
}

///|
test "combinations handles many groups iteratively" {
  let groups = []
  for _ in 0..<10000 {
    groups.push(Value::array([Value::number(1.0)]))
  }
  let out = must_execute(compile("combinations"), Value::array(groups))
  guard out.length() == 1 else { fail("expected one combination") }
  match out[0] {
    Array(items) => @debug.assert_eq(items.length(), 10000)
    _ => fail("expected combination array")
  }
}
