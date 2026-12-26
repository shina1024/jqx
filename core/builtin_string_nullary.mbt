///|
fn apply_builtin_format_name(
  name : String,
  input : Value,
) -> Value raise EvalError {
  match name {
    "text" => Value::string(format_filter_input_string(input))
    "json" => Value::string(input.to_json_string())
    "csv" => Value::string(format_csv_row(input))
    "tsv" => Value::string(format_tsv_row(input))
    "html" =>
      Value::string(format_html_escape(format_filter_input_string(input)))
    "sh" => Value::string(format_sh_quote(format_filter_input_string(input)))
    "uri" => Value::string(format_uri_encode(format_filter_input_string(input)))
    "urid" => {
      let s = format_filter_input_string(input)
      match format_uri_decode(s) {
        Some(decoded) => Value::string(decoded)
        None =>
          raise TypeError(
            format_filter_string_type_with_value(s) +
            " is not a valid uri encoding",
          )
      }
    }
    "base64" =>
      Value::string(format_base64_encode(format_filter_input_string(input)))
    "base64d" => {
      let s = format_filter_input_string(input)
      match format_base64_decode(s) {
        Ok(bytes) => Value::string(utf8_decode_bytes_lossy(bytes))
        Err(InvalidData) =>
          raise TypeError(
            format_filter_string_type_with_preview(s) +
            " is not valid base64 data",
          )
        Err(TrailingByte) =>
          raise TypeError(
            format_filter_string_type_with_preview(s) +
            " trailing base64 byte found",
          )
      }
    }
    _ => raise TypeError(name + " is not a valid format")
  }
}

///|
fn dispatch_nullary_string_builtin(
  name : String,
  input : Value,
) -> Array[Value]? raise EvalError {
  if name.has_prefix("@") {
    let format_name = name.exact_view(start=1).to_owned()
    return Some([apply_builtin_format_name(format_name, input)])
  }
  let out = match name {
    "toboolean" => [builtin_to_boolean(input)]
    "utf8bytelength" =>
      match input {
        String(s) => [Value::number(builtin_utf8_byte_length(s).to_double())]
        _ =>
          raise TypeError(
            json_type_with_value(input) + " only strings have UTF-8 byte length",
          )
      }
    "trim" =>
      match input {
        String(s) => [Value::string(builtin_trim_ascii_ws(s))]
        _ => raise TypeError("trim input must be a string")
      }
    "ltrim" =>
      match input {
        String(s) => [Value::string(builtin_ltrim_ascii_ws(s))]
        _ => raise TypeError("trim input must be a string")
      }
    "rtrim" =>
      match input {
        String(s) => [Value::string(builtin_rtrim_ascii_ws(s))]
        _ => raise TypeError("trim input must be a string")
      }
    "tostring" =>
      match input {
        String(_) => [input]
        Number(_, _) => [Value::string(input.to_json_string())]
        _ => [Value::string(input.to_json_string())]
      }
    "tojson" =>
      match input {
        Number(_, _) => [Value::string(input.to_json_string())]
        _ => [Value::string(input.to_json_string())]
      }
    "fromjson" =>
      match input {
        String(s) => [parse_fromjson_string(s)]
        _ =>
          raise TypeError(
            json_type_with_value(input) + " only strings can be parsed",
          )
      }
    "explode" =>
      match input {
        String(s) => [Value::array(explode_string(s))]
        _ => raise TypeError("explode input must be a string")
      }
    "ascii_upcase" =>
      match input {
        String(s) => [Value::string(ascii_upcase_string(s))]
        _ => raise TypeError("ascii_upcase input must be a string")
      }
    "ascii_downcase" =>
      match input {
        String(s) => [Value::string(ascii_downcase_string(s))]
        _ => raise TypeError("ascii_downcase input must be a string")
      }
    "implode" =>
      match input {
        Array(a) => [Value::string(implode_array(a))]
        _ => raise TypeError("implode input must be an array")
      }
    _ => return None
  }
  Some(out)
}
