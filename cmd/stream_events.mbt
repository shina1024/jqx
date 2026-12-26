///|
/// Produces jq `--stream` events from a validated JSON value span while
/// retaining each event's source offset for line tracking. Walking the source
/// also preserves duplicate object keys, which a materialized Value cannot.
fn stream_events_with_positions(
  text : String,
  start : Int32,
  end_ : Int32,
) -> Array[(@lib.Value, Int32)] raise @lib.ParseError {
  let out = []
  ignore(append_stream_value(text, start, end_, [], out, top_level=true))
  out
}

///|
fn append_stream_value(
  text : String,
  start : Int32,
  end_ : Int32,
  path : Array[@lib.Value],
  out : Array[(@lib.Value, Int32)],
  top_level~ : Bool,
) -> Int32 raise @lib.ParseError {
  let i = skip_ascii_ws_offset(text, start)
  let ch = text.unsafe_get(i).to_int().unsafe_to_char()
  if ch == '{' {
    append_stream_object(text, i, end_, path, out)
  } else if ch == '[' {
    append_stream_array(text, i, end_, path, out)
  } else {
    let value_end = if ch == '"' {
      parse_string_value_end(text, i)
    } else {
      scan_container_scalar_end(text, i, end_)
    }
    let value = parse_json_piece(text, i, value_end)
    let event_pos = if top_level {
      value_end
    } else {
      skip_ascii_ws_offset(text, value_end)
    }
    out.push((@lib.Value::array([@lib.Value::array(path), value]), event_pos))
    value_end
  }
}

///|
fn append_stream_object(
  text : String,
  open : Int32,
  end_ : Int32,
  path : Array[@lib.Value],
  out : Array[(@lib.Value, Int32)],
) -> Int32 raise @lib.ParseError {
  let mut i = skip_ascii_ws_offset(text, open + 1)
  if i < end_ && text.unsafe_get(i) == '}' {
    out.push(
      (
        @lib.Value::array([@lib.Value::array(path), @lib.Value::object(Map([]))]),
        i,
      ),
    )
    return i + 1
  }
  let mut last_path : Array[@lib.Value] = []
  while i < end_ {
    i = skip_ascii_ws_offset(text, i)
    let key_end = parse_string_value_end(text, i)
    let key = match parse_json_piece(text, i, key_end) {
      String(s) => s
      _ => abort("unreachable")
    }
    i = skip_ascii_ws_offset(text, key_end)
    i += 1
    let child_path = path.copy()
    child_path.push(@lib.Value::string(key))
    i = append_stream_value(text, i, end_, child_path, out, top_level=false)
    last_path = child_path
    i = skip_ascii_ws_offset(text, i)
    let ch = text.unsafe_get(i).to_int().unsafe_to_char()
    if ch == ',' {
      i += 1
      continue
    } else if ch == '}' {
      out.push((@lib.Value::array([@lib.Value::array(last_path)]), i))
      return i + 1
    }
  }
  i
}

///|
fn append_stream_array(
  text : String,
  open : Int32,
  end_ : Int32,
  path : Array[@lib.Value],
  out : Array[(@lib.Value, Int32)],
) -> Int32 raise @lib.ParseError {
  let mut i = skip_ascii_ws_offset(text, open + 1)
  if i < end_ && text.unsafe_get(i) == ']' {
    out.push(
      (@lib.Value::array([@lib.Value::array(path), @lib.Value::array([])]), i),
    )
    return i + 1
  }
  let mut index = 0
  let mut last_path : Array[@lib.Value] = []
  while i < end_ {
    let child_path = path.copy()
    child_path.push(@lib.Value::number(index.to_double()))
    i = append_stream_value(text, i, end_, child_path, out, top_level=false)
    last_path = child_path
    index += 1
    i = skip_ascii_ws_offset(text, i)
    let ch = text.unsafe_get(i).to_int().unsafe_to_char()
    if ch == ',' {
      i += 1
      continue
    } else if ch == ']' {
      out.push((@lib.Value::array([@lib.Value::array(last_path)]), i))
      return i + 1
    }
  }
  i
}

///|
fn scan_container_scalar_end(
  text : String,
  start : Int32,
  end_ : Int32,
) -> Int32 {
  let mut i = start
  while i < end_ {
    let ch = text.unsafe_get(i).to_int().unsafe_to_char()
    if is_ascii_ws(ch) || ch == ',' || ch == ']' || ch == '}' {
      return i
    }
    i += 1
  }
  i
}
