///|
fn clamp_slice_index(i : Int32, len : Int32) -> Int32 {
  if i < 0 {
    0
  } else if i > len {
    len
  } else {
    i
  }
}

///|
fn normalize_slice_index(i : Int32?, len : Int32, default : Int32) -> Int32 {
  match i {
    Some(v) => {
      let idx = if v < 0 { len + v } else { v }
      clamp_slice_index(idx, len)
    }
    None => default
  }
}

///|
/// Slice object key as jq stores it in paths: both `start` and `end` are
/// present, with `null` for omitted bounds.
fn slice_bounds_value(start_value : Value, end_value : Value) -> Value {
  Value::object_from_entries([("start", start_value), ("end", end_value)])
}

///|
/// Resolve slice endpoints the way jq's `parse_slice` does: `null` selects the
/// default bound, negative bounds are relative to `len`, start rounds down, and
/// end rounds up after the relative adjustment.
fn resolve_slice_bounds(
  len : Int32,
  start_value : Value,
  end_value : Value,
) -> (Int32, Int32) raise EvalError {
  let start_d = match start_value {
    JNull => 0.0
    Number(n, _) => n
    _ => raise TypeError("Array/string slice indices must be integers")
  }
  let end_d = match end_value {
    JNull => len.to_double()
    Number(n, _) => n
    _ => raise TypeError("Array/string slice indices must be integers")
  }
  let len_d = len.to_double()
  let mut dstart = if start_d != start_d { 0.0 } else { start_d }
  if dstart < 0.0 {
    dstart += len_d
  }
  if dstart < 0.0 {
    dstart = 0.0
  }
  if dstart > len_d {
    dstart = len_d
  }
  let start = dstart.to_int()
  let mut dend = if end_d != end_d { len_d } else { end_d }
  if dend < 0.0 {
    dend += len_d
  }
  if dend < 0.0 {
    dend = start.to_double()
  }
  let mut end = if dend > int32_max_double { int32_max } else { dend.to_int() }
  if end > len {
    end = len
  }
  if end < len && end.to_double() < dend {
    end += 1
  }
  if end < start {
    end = start
  }
  (start, end)
}

///|
fn parse_slice_bounds(
  len : Int32,
  bounds : JsonObject,
) -> (Int32, Int32) raise EvalError {
  let start_value = match bounds.get("start") {
    Some(v) => v
    None => raise TypeError("Array/string slice indices must be integers")
  }
  let end_value = match bounds.get("end") {
    Some(v) => v
    None => raise TypeError("Array/string slice indices must be integers")
  }
  resolve_slice_bounds(len, start_value, end_value)
}

///|
fn execute_slice_array(
  a : Array[Value],
  start : Int32?,
  end : Int32?,
) -> Array[Value] {
  let len = a.length()
  let lo = normalize_slice_index(start, len, 0)
  let hi = normalize_slice_index(end, len, len)
  if hi <= lo {
    []
  } else {
    let out = []
    for i in lo..<hi {
      out.push(a[i])
    }
    out
  }
}

///|
fn set_slice_array(
  a : Array[Value],
  start : Int32?,
  end : Int32?,
  replacement : Array[Value],
) -> Array[Value] {
  let len = a.length()
  let lo = normalize_slice_index(start, len, 0)
  let hi0 = normalize_slice_index(end, len, len)
  let hi = if hi0 < lo { lo } else { hi0 }
  let out = []
  for i in 0..<lo {
    out.push(a[i])
  }
  for v in replacement {
    out.push(v)
  }
  for i in hi..<len {
    out.push(a[i])
  }
  out
}

///|
fn set_slice_with_bounds(
  input : Value,
  start_value : Value,
  end_value : Value,
  value : Value,
) -> Value raise EvalError {
  match input {
    Array(a) => {
      let (start, end) = resolve_slice_bounds(
        a.length(),
        start_value,
        end_value,
      )
      let replacement = match value {
        Array(v) => v
        _ =>
          raise TypeError(
            "A slice of an array can only be assigned another array",
          )
      }
      Value::array(set_slice_array(a, Some(start), Some(end), replacement))
    }
    JNull => {
      let (start, end) = resolve_slice_bounds(0, start_value, end_value)
      let replacement = match value {
        Array(v) => v
        _ =>
          raise TypeError(
            "A slice of an array can only be assigned another array",
          )
      }
      Value::array(set_slice_array([], Some(start), Some(end), replacement))
    }
    String(_) => raise TypeError("Cannot update string slices")
    _ => index_type_error(input, slice_bounds_value(start_value, end_value))
  }
}

///|
fn execute_slice_string(s : String, start : Int32?, end : Int32?) -> String {
  let len = string_codepoint_length(s)
  let lo = normalize_slice_index(start, len, 0)
  let hi = normalize_slice_index(end, len, len)
  if hi <= lo {
    ""
  } else {
    string_codepoint_slice(s, lo, hi)
  }
}

///|
fn execute_slice_values(
  start_value : Value,
  end_value : Value,
  input : Value,
  optional~ : Bool,
) -> Array[Value] raise EvalError {
  match input {
    Array(a) => {
      let (start, end) = resolve_slice_bounds(
        a.length(),
        start_value,
        end_value,
      )
      [Value::array(execute_slice_array(a, Some(start), Some(end)))]
    }
    String(s) => {
      let (start, end) = resolve_slice_bounds(
        string_codepoint_length(s),
        start_value,
        end_value,
      )
      [Value::string(execute_slice_string(s, Some(start), Some(end)))]
    }
    JNull => [Value::null()]
    _ =>
      if optional {
        []
      } else {
        index_type_error(input, slice_bounds_value(start_value, end_value))
      }
  }
}

///|
fn execute_slice(
  start : Int32?,
  end : Int32?,
  input : Value,
  optional~ : Bool,
) -> Array[Value] raise EvalError {
  match input {
    Array(a) => [Value::array(execute_slice_array(a, start, end))]
    String(s) => [Value::string(execute_slice_string(s, start, end))]
    JNull => [Value::null()]
    _ =>
      if optional {
        []
      } else {
        index_type_error(
          input,
          slice_bounds_value(
            path_slice_bound_value(start),
            path_slice_bound_value(end),
          ),
        )
      }
  }
}
