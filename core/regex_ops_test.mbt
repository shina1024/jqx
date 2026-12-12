///|
// Source under test: core/regex_ops.mbt

///|
test "regex global lookaround can capture adjacent matches" {
  let filter = compile(
    (
      #|[capture("(?<=(?<prev>.))(?<here>.)(?=(?<next>.))"; "g")]
    ),
  )
  @debug.assert_eq(must_execute(filter, Value::string("abcd")), [
    must_parse(
      (
        #|[{"prev":"a","here":"b","next":"c"},{"prev":"b","here":"c","next":"d"}]
      ),
    ),
  ])
}

///|
test "regex lookaround requires both contexts" {
  let filter = compile(
    (
      #|[match("(?<=a)b(?=c)"; "g") | .offset]
    ),
  )
  @debug.assert_eq(must_execute(filter, Value::string("bc ab ac")), [
    must_parse("[]"),
  ])
}

///|
test "regex global zero-width lookbehind advances through the input end" {
  let filter = compile(
    (
      #|[match("(?<=a)"; "g") | .offset]
    ),
  )
  @debug.assert_eq(must_execute(filter, Value::string("aa")), [
    must_parse("[1,2]"),
  ])
}
