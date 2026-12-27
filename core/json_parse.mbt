///|
fn strip_leading_bom(input : StringView) -> StringView {
  if input.length() > 0 && input.unsafe_get(0) == '\u{FEFF}' {
    input.exact_view(start=1)
  } else {
    input
  }
}

///|
pub fn valid(input : StringView) -> Bool {
  try {
    parse(strip_leading_bom(input)) |> ignore
    true
  } catch {
    _ => return false
  }
}

///|
pub fn parse_json(
  input : StringView,
  max_nesting_depth~ : Int32 = MAX_PARSE_DEPTH,
) -> Json raise ParseError {
  Value::to_json(parse(strip_leading_bom(input), max_nesting_depth~))
}

///|
pub fn parse(
  input : StringView,
  max_nesting_depth~ : Int32 = MAX_PARSE_DEPTH,
) -> Value raise ParseError {
  let reader = JsonReader::new_parse(max_nesting_depth)
  reader.feed(input)
  reader.finish()
  let first = match reader.next() {
    Some(Value(value)) => value
    Some(Fatal(_)) =>
      match reader.take_parse_error() {
        Some(err) => raise err
        None => raise ExpectedJsonValue
      }
    Some(Warning(_)) => raise ExpectedJsonValue
    None => raise ExpectedJsonValue
  }
  match reader.next() {
    None => first
    Some(Value(_)) => raise UnexpectedExtraJsonValues
    Some(Fatal(_)) =>
      match reader.take_parse_error() {
        Some(err) => raise err
        None => raise ExpectedJsonValue
      }
    Some(Warning(_)) => raise UnexpectedExtraJsonValues
  }
}
