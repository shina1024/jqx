///|
/// Convert a JSON number to jq's C-style array index after clamping to the
/// Int32 range. Callers that care about NaN handle it before calling this.
fn jv_number_to_int32(n : Double) -> Int32 {
  if n < int32_min_double {
    int32_min
  } else if n > int32_max_double {
    int32_max
  } else {
    n.to_int()
  }
}

///|
/// Single source of truth for jq's `jv_get` access semantics.
///
/// Returns `None` only when `optional` is true and the key/input pair would
/// otherwise raise a type error. Missing members and out-of-range indices
/// return `Some(null)`.
fn jv_access_optional(
  input : Value,
  key : Value,
  optional~ : Bool = false,
) -> Value? raise EvalError {
  match input {
    Array(a) =>
      match key {
        Number(n, _) =>
          if n != n {
            Some(Value::null())
          } else {
            let i = jv_number_to_int32(n)
            let idx = if i < 0 { a.length() + i } else { i }
            if idx >= 0 && idx < a.length() {
              Some(a[idx])
            } else {
              Some(Value::null())
            }
          }
        Object(bounds) => {
          let (start, end) = parse_slice_bounds(a.length(), bounds)
          Some(Value::array(execute_slice_array(a, Some(start), Some(end))))
        }
        Array(_) => {
          let out = []
          for i in find_array_indices(a, key) {
            out.push(Value::number(i.to_double()))
          }
          Some(Value::array(out))
        }
        _ => if optional { None } else { index_type_error(input, key) }
      }
    Object(o) =>
      match key {
        String(name) =>
          Some(
            match o.get(name) {
              Some(v) => v
              None => Value::null()
            },
          )
        _ => if optional { None } else { index_type_error(input, key) }
      }
    String(s) =>
      match key {
        Object(bounds) => {
          let (start, end) = parse_slice_bounds(
            string_codepoint_length(s),
            bounds,
          )
          Some(Value::string(execute_slice_string(s, Some(start), Some(end))))
        }
        _ => if optional { None } else { index_type_error(input, key) }
      }
    JNull =>
      match key {
        String(_) | Number(_, _) | Object(_) => Some(Value::null())
        _ => if optional { None } else { index_type_error(input, key) }
      }
    _ => if optional { None } else { index_type_error(input, key) }
  }
}

///|
fn jv_get_value(input : Value, key : Value) -> Value raise EvalError {
  match jv_access_optional(input, key) {
    Some(value) => value
    None => abort("unreachable: non-optional access returned empty")
  }
}

///|
fn jv_field_access(
  input : Value,
  name : String,
  optional~ : Bool = false,
) -> Value? raise EvalError {
  jv_access_optional(input, Value::string(name), optional~)
}

///|
fn jv_index_access(
  input : Value,
  index : Int32,
  optional~ : Bool = false,
) -> Value? raise EvalError {
  jv_access_optional(input, Value::number(index.to_double()), optional~)
}
