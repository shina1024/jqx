///|
// Source under test: core/json_format.mbt

///|
test "pretty json formatting matches jq layout" {
  let value = Value::object_from_entries([
    (
      "foo",
      Value::array([
        Value::number(1.0),
        Value::object_from_entries([("bar", Value::number(2.0))]),
      ]),
    ),
  ])
  @debug.assert_eq(
    value.to_json_string_pretty(),
    "{\n  \"foo\": [\n    1,\n    {\n      \"bar\": 2\n    }\n  ]\n}",
  )
  @debug.assert_eq(Value::array([]).to_json_string_pretty(), "[]")
  @debug.assert_eq(Value::object(Map([])).to_json_string_pretty(), "{}")
}

///|
test "json formatting handles jq maximum depth without host stack overflow" {
  let mut value = Value::null()
  for _ in 0..<10001 {
    value = Value::array([value])
  }
  let rendered = value.to_json_string()
  guard rendered.contains("<skipped: too deep>") else {
    fail("expected jq maximum-depth sentinel")
  }
}

///|
test "json format options match jq indent, tab, sort, ascii, and color" {
  let value = Value::object_from_entries([
    ("b", Value::number(1.0)),
    ("a", Value::array([Value::number(1.0), Value::number(2.0)])),
  ])
  @debug.assert_eq(
    value.to_json_string_with_options(
      @core.JsonFormatOptions::new(pretty=true, indent=4),
    ),
    "{\n    \"b\": 1,\n    \"a\": [\n        1,\n        2\n    ]\n}",
  )
  @debug.assert_eq(
    value.to_json_string_with_options(
      @core.JsonFormatOptions::new(pretty=true, indent=-1),
    ),
    "{\n\t\"b\": 1,\n\t\"a\": [\n\t\t1,\n\t\t2\n\t]\n}",
  )
  @debug.assert_eq(
    value.to_json_string_with_options(
      @core.JsonFormatOptions::new(pretty=true, indent=0),
    ),
    "{\n\"b\": 1,\n\"a\": [\n1,\n2\n]\n}",
  )
  @debug.assert_eq(
    value.to_json_string_with_options(
      @core.JsonFormatOptions::new(pretty=false, sort_keys=true),
    ),
    "{\"a\":[1,2],\"b\":1}",
  )
  @debug.assert_eq(
    Value::string("\u{00E9}\u{1F600}").to_json_string_with_options(
      @core.JsonFormatOptions::new(pretty=false, ascii_only=true),
    ),
    "\"\\u00e9\\ud83d\\ude00\"",
  )
  @debug.assert_eq(
    Value::object_from_entries([("a", Value::number(1.0))]).to_json_string_with_options(
      @core.JsonFormatOptions::new(pretty=false, color=true),
    ),
    "\u{001B}[1;39m{\u{001B}[0m\u{001B}[1;34m\"a\"\u{001B}[0m\u{001B}[1;39m:\u{001B}[0m\u{001B}[0;39m1\u{001B}[0m\u{001B}[1;39m}\u{001B}[0m",
  )
}
