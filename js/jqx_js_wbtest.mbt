///|
// Source under test: js/jqx_js.mbt

///|
test "offset_from_line_column handles valid and invalid positions" {
  let input = "a\nbc"
  @debug.assert_eq(offset_from_line_column(input, 1, 1), 0)
  @debug.assert_eq(offset_from_line_column(input, 1, 2), 1)
  @debug.assert_eq(offset_from_line_column(input, 2, 1), 2)
  @debug.assert_eq(offset_from_line_column(input, 2, 3), 4)
  @debug.assert_eq(offset_from_line_column(input, 3, 1), -1)
  @debug.assert_eq(offset_from_line_column(input, 0, 1), -1)
}

///|
fn expect_parse_error(
  input : String,
  max_nesting_depth~ : Int32 = 10000,
) -> @core.ParseError {
  try @core.parse(input, max_nesting_depth~) catch {
    err => err
  } noraise {
    _ => abort("expected parse error: " + input)
  }
}

///|
fn expect_filter_error(input : String) -> @core.FilterError {
  try @core.compile(input) catch {
    err => err
  } noraise {
    _ => abort("expected filter error: " + input)
  }
}

///|
test "parse_error_to_jqx_error maps parse variants" {
  let invalid_numeric_input = "Nax]"
  let invalid_numeric = expect_parse_error(invalid_numeric_input)
  let mapped_invalid_numeric = parse_error_to_jqx_error(
    invalid_numeric_input, invalid_numeric,
  )
  @debug.assert_eq(mapped_invalid_numeric.code, "parse_invalid_numeric_literal")
  @debug.assert_eq(mapped_invalid_numeric.line, 1)
  @debug.assert_eq(mapped_invalid_numeric.column, 4)
  @debug.assert_eq(mapped_invalid_numeric.offset, 3)

  let invalid_numeric_eof_input = "NaN10"
  let invalid_numeric_eof = expect_parse_error(invalid_numeric_eof_input)
  let mapped_invalid_numeric_eof = parse_error_to_jqx_error(
    invalid_numeric_eof_input, invalid_numeric_eof,
  )
  @debug.assert_eq(
    mapped_invalid_numeric_eof.code,
    "parse_invalid_numeric_literal_at_eof",
  )
  @debug.assert_eq(mapped_invalid_numeric_eof.line, 1)
  @debug.assert_eq(mapped_invalid_numeric_eof.column, 5)
  @debug.assert_eq(mapped_invalid_numeric_eof.offset, 4)

  let invalid_string_input = "'a'b"
  let invalid_string = expect_parse_error(invalid_string_input)
  let mapped_invalid_string = parse_error_to_jqx_error(
    invalid_string_input, invalid_string,
  )
  @debug.assert_eq(
    mapped_invalid_string.code,
    "parse_invalid_string_literal_at_eof",
  )
  @debug.assert_eq(mapped_invalid_string.line, 1)
  @debug.assert_eq(mapped_invalid_string.column, 4)
  @debug.assert_eq(mapped_invalid_string.offset, 3)

  let invalid_string_eof_input = "'a"
  let invalid_string_eof = expect_parse_error(invalid_string_eof_input)
  let mapped_invalid_string_eof = parse_error_to_jqx_error(
    invalid_string_eof_input, invalid_string_eof,
  )
  @debug.assert_eq(
    mapped_invalid_string_eof.code,
    "parse_invalid_string_literal_at_eof",
  )
  @debug.assert_eq(mapped_invalid_string_eof.line, 1)
  @debug.assert_eq(mapped_invalid_string_eof.column, 2)
  @debug.assert_eq(mapped_invalid_string_eof.offset, 1)

  let deep_input_buf = StringBuilder()
  for _ in 0..<4 {
    deep_input_buf.write_char('[')
  }
  for _ in 0..<4 {
    deep_input_buf.write_char(']')
  }
  let deep_input = deep_input_buf.to_string()
  let depth = expect_parse_error(deep_input, max_nesting_depth=3)
  @debug.assert_eq(
    parse_error_to_jqx_error(deep_input, depth),
    jqx_error("parse_depth_limit_exceeded", depth.to_string()),
  )
}

///|
test "filter_error_to_jqx_error maps filter variants" {
  let invalid_number_input = "1 . [99999999999999999999]"
  ignore(@core.compile(invalid_number_input))

  let invalid_char_input = ".['x']"
  let invalid_char = expect_filter_error(invalid_char_input)
  let mapped_invalid_char = filter_error_to_jqx_error(
    invalid_char_input, invalid_char,
  )
  @debug.assert_eq(mapped_invalid_char.code, "filter_invalid_char")
  @debug.assert_eq(mapped_invalid_char.line, 1)
  @debug.assert_eq(mapped_invalid_char.column, 3)
  @debug.assert_eq(mapped_invalid_char.offset, 2)

  let invalid_eof_input = ".["
  let invalid_eof = expect_filter_error(invalid_eof_input)
  @debug.assert_eq(
    filter_error_to_jqx_error(invalid_eof_input, invalid_eof),
    jqx_error(
      "filter_invalid_eof",
      invalid_eof.to_string(),
      line=1,
      column=2,
      offset=1,
    ),
  )

  let diagnostics_input = "def f: g; def g: .; f"
  let diagnostics = expect_filter_error(diagnostics_input)
  @debug.assert_eq(
    filter_error_to_jqx_error(diagnostics_input, diagnostics),
    jqx_error("filter_diagnostics", diagnostics.to_string()),
  )
}
