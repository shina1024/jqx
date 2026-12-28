///|
// Source under test: core/json_reader.mbt

///|
fn read_all(
  mode : JsonReadMode,
  input : String,
  seq~ : Bool = false,
) -> (Array[Value], Array[String]) {
  let reader = JsonReader::new(mode~, seq~)
  reader.feed(input)
  reader.finish()
  let values = []
  let warnings = []
  while true {
    match reader.next() {
      Some(Value(value)) => values.push(value)
      Some(Warning(message)) => warnings.push(message)
      Some(Fatal(message)) => values.push(Value::string("FATAL:" + message))
      None => break
    }
  }
  (values, warnings)
}

///|
test "json reader reads multiple values" {
  let (values, warnings) = read_all(JsonReadMode::Values, "1\n2\n{\"a\":3}\n")
  @debug.assert_eq(values, [
    Value::number(1.0),
    Value::number(2.0),
    Value::object({ "a": Value::number(3.0) }),
  ])
  @debug.assert_eq(warnings, [])
}

///|
test "json reader emits jq stream events and preserves duplicate keys" {
  let (values, warnings) = read_all(
    JsonReadMode::Events,
    "{\"a\":1,\"a\":2,\"b\":[]}",
  )
  @debug.assert_eq(values, [
    Value::array([Value::array([Value::string("a")]), Value::number(1.0)]),
    Value::array([Value::array([Value::string("a")]), Value::number(2.0)]),
    Value::array([Value::array([Value::string("b")]), Value::array([])]),
    Value::array([Value::array([Value::string("b")])]),
  ])
  @debug.assert_eq(warnings, [])
}

///|
test "json reader reports stream errors and resyncs on the next line" {
  let (values, warnings) = read_all(
    JsonReadMode::Errors,
    "{\"a\":1, bad}\n{\"b\":2}\n",
  )
  @debug.assert_eq(values, [
    Value::array([Value::array([Value::string("a")]), Value::number(1.0)]),
    Value::array([
      Value::string("Invalid numeric literal at line 1, column 12"),
      Value::array([Value::null()]),
    ]),
    Value::array([Value::array([Value::string("b")]), Value::number(2.0)]),
    Value::array([Value::array([Value::string("b")])]),
  ])
  @debug.assert_eq(warnings, [])
}

///|
test "json reader seq warns and resyncs after parse errors" {
  let (values, warnings) = read_all(
    JsonReadMode::Values,
    "\u{001E}{\"a\":1}\n\u{001E}[1,2\n\u{001E}{\"b\":2}\n",
    seq=true,
  )
  @debug.assert_eq(values, [
    Value::object({ "a": Value::number(1.0) }),
    Value::object({ "b": Value::number(2.0) }),
  ])
  @debug.assert_eq(warnings.length(), 1)
}

///|
test "json reader seq reports abandoned input and truncated numeric EOF" {
  let (empty_values, empty_warnings) = read_all(
    JsonReadMode::Values,
    "",
    seq=true,
  )
  @debug.assert_eq(empty_values, [])
  @debug.assert_eq(empty_warnings, [
    "Unfinished abandoned text at EOF at line 1, column 0",
  ])
  let (truncated_values, truncated_warnings) = read_all(
    JsonReadMode::Values,
    "\u{001E}1",
    seq=true,
  )
  @debug.assert_eq(truncated_values, [])
  @debug.assert_eq(truncated_warnings, [
    "Potentially truncated top-level numeric value at EOF at line 1, column 2",
  ])
  let (resynced_values, resynced_warnings) = read_all(
    JsonReadMode::Values,
    "\u{001E}1\u{001E}2\n",
    seq=true,
  )
  @debug.assert_eq(resynced_values, [Value::number(2.0)])
  @debug.assert_eq(resynced_warnings, [
    "Potentially truncated top-level numeric value at line 1, column 3",
  ])
  let (error_values, error_warnings) = read_all(
    JsonReadMode::Errors,
    "",
    seq=true,
  )
  @debug.assert_eq(error_values, [
    Value::array([
      Value::string("Unfinished abandoned text at EOF at line 1, column 0"),
      Value::array([]),
    ]),
  ])
  @debug.assert_eq(error_warnings, [])
}

///|
test "json reader matches jq scalar delimiter and container errors" {
  let (comma, _) = read_all(JsonReadMode::Values, "1,2")
  @debug.assert_eq(comma, [
    Value::string("FATAL:Expected value before ',' at line 1, column 2"),
  ])
  let (close_array, _) = read_all(JsonReadMode::Values, "1]")
  @debug.assert_eq(close_array, [
    Value::string("FATAL:Unmatched ']' at line 1, column 2"),
  ])
  let (object_value, _) = read_all(JsonReadMode::Values, "{\"a\":}")
  @debug.assert_eq(object_value, [
    Value::string("FATAL:Unmatched '}' at line 1, column 6"),
  ])
  let (missing_colon, _) = read_all(JsonReadMode::Values, "{\"a\" 1}")
  @debug.assert_eq(missing_colon, [
    Value::string("FATAL:Expected separator between values at line 1, column 7"),
  ])
  let (array_comma, _) = read_all(JsonReadMode::Values, "[,1]")
  @debug.assert_eq(array_comma, [
    Value::string("FATAL:Expected value before ',' at line 1, column 2"),
  ])
}

///|
test "json reader reports unterminated containers ending in a scalar" {
  let (object, _) = read_all(JsonReadMode::Values, "{\"a\":1")
  @debug.assert_eq(object, [
    Value::string("FATAL:Unfinished JSON term at EOF at line 1, column 6"),
  ])
  let (array, _) = read_all(JsonReadMode::Values, "[1")
  @debug.assert_eq(array, [
    Value::string("FATAL:Unfinished JSON term at EOF at line 1, column 2"),
  ])
}
