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
test "repeat stops when its expression is empty" {
  // jq's repeat(empty) never terminates; jqx stops to avoid hanging.
  @debug.assert_eq(must_execute(compile("repeat(empty)"), Value::null()), [])
  @debug.assert_eq(
    must_execute(compile("limit(1; repeat(empty))"), Value::null()),
    [],
  )
}
