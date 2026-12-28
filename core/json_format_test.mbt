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

///|
test "json format sort keys uses jq codepoint order" {
  let value = Value::object_from_entries([
    ("10", Value::number(1.0)),
    ("2", Value::number(2.0)),
    ("a", Value::number(3.0)),
    ("1", Value::number(4.0)),
  ])
  @debug.assert_eq(
    value.to_json_string_with_options(
      @core.JsonFormatOptions::new(pretty=false, sort_keys=true),
    ),
    "{\"1\":4,\"10\":1,\"2\":2,\"a\":3}",
  )
}

///|
test "json formatting uses custom color palette and jq container colors" {
  let palette = @core.JsonColorPalette::new(
    null_color="1",
    false_color="2",
    true_color="3",
    number_color="4",
    string_color="5",
    array_color="6",
    object_color="7",
    object_key_color="8",
  )
  let options = @core.JsonFormatOptions::new(
    pretty=false,
    color=true,
    color_palette=Some(palette),
  )
  let value = Value::array([
    Value::object_from_entries([("k", Value::number(0.0))]),
    Value::array([]),
    Value::object(Map([])),
    Value::number(@double.not_a_number),
  ])
  @debug.assert_eq(
    value.to_json_string_with_options(options),
    "\u{001B}[6m[\u{001B}[0m\u{001B}[7m{\u{001B}[0m\u{001B}[8m\"k\"\u{001B}[0m\u{001B}[7m:\u{001B}[0m\u{001B}[4m0\u{001B}[0m\u{001B}[7m}\u{001B}[0m\u{001B}[6m,\u{001B}[0m\u{001B}[6m[]\u{001B}[0m\u{001B}[6m,\u{001B}[0m\u{001B}[7m{}\u{001B}[0m\u{001B}[6m,\u{001B}[0m\u{001B}[4m\u{001B}[1mnull\u{001B}[0m\u{001B}[0m\u{001B}[6m]\u{001B}[0m",
  )
}
