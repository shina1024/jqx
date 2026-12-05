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
fn set_slice_on_input(
  input : Value,
  start : Int32?,
  end : Int32?,
  value : Value,
) -> Value raise EvalError {
  match input {
    Array(a) => {
      let replacement = match value {
        Array(v) => v
        _ =>
          raise TypeError(
            "A slice of an array can only be assigned another array",
          )
      }
      Value::array(set_slice_array(a, start, end, replacement))
    }
    JNull => {
      let replacement = match value {
        Array(v) => v
        _ =>
          raise TypeError(
            "A slice of an array can only be assigned another array",
          )
      }
      Value::array(set_slice_array([], start, end, replacement))
    }
    String(_) => raise TypeError("Cannot update string slices")
    _ => index_type_error(input, Value::object(Map([])))
  }
}

///|
fn execute_slice_string(s : String, start : Int32?, end : Int32?) -> String {
  let len = s.length()
  let lo = normalize_slice_index(start, len, 0)
  let hi = normalize_slice_index(end, len, len)
  if hi <= lo {
    ""
  } else {
    s.exact_view(start=lo, end=hi).to_owned()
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
        raise TypeError(
          "Cannot index " + json_type_name(input) + " with object",
        )
      }
  }
}
