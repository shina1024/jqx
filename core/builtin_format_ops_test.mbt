///|
// Source under test: core/builtin_format_ops.mbt

///|
test "csv and tsv render NaN as an empty field" {
  @debug.assert_eq(
    must_execute(compile("[1,nan,infinite,-infinite]|@csv"), Value::null()),
    [Value::string("1,,1.7976931348623157e+308,-1.7976931348623157e+308")],
  )
  @debug.assert_eq(
    must_execute(compile("[1,nan,infinite,-infinite]|@tsv"), Value::null()),
    [Value::string("1\t\t1.7976931348623157e+308\t-1.7976931348623157e+308")],
  )
}

///|
test "sh and html escape NUL as backslash zero" {
  let input = Value::string("a\u{0}b")
  @debug.assert_eq(must_execute(compile("@sh"), input), [
    Value::string("'a\\0b'"),
  ])
  @debug.assert_eq(must_execute(compile("@html"), input), [
    Value::string("a\\0b"),
  ])
}
