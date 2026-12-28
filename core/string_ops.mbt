///|
fn join_values(a : Array[Value], sep : Value) -> Value raise EvalError {
  let mut acc = Value::string("")
  for i in 0..<a.length() {
    if i > 0 {
      acc = json_add_pair(acc, sep)
    }
    acc = json_add_pair(acc, join_item(a[i]))
  }
  acc
}

///|
fn string_codepoint_length(s : String) -> Int32 {
  let mut count = 0
  for _ in s {
    count += 1
  }
  count
}

///|
fn string_codepoint_slice(s : String, start : Int32, end : Int32) -> String {
  let buf = StringBuilder()
  let mut index = 0
  for ch in s {
    if index >= end {
      break
    }
    if index >= start {
      buf.write_char(ch)
    }
    index += 1
  }
  buf.to_string()
}

///|
fn string_compare_jq(a : String, b : String) -> Int32 {
  let left = []
  for ch in a {
    left.push(ch)
  }
  let right = []
  for ch in b {
    right.push(ch)
  }
  let common = if left.length() < right.length() {
    left.length()
  } else {
    right.length()
  }
  for i in 0..<common {
    let left_code = left[i].to_int()
    let right_code = right[i].to_int()
    if left_code < right_code {
      return -1
    }
    if left_code > right_code {
      return 1
    }
  }
  if left.length() < right.length() {
    -1
  } else if left.length() > right.length() {
    1
  } else {
    0
  }
}

///|
fn split_string(s : String, sep : String) -> Array[Value] {
  if s.length() == 0 {
    return []
  }
  if sep.length() == 0 {
    let out = []
    for ch in s {
      out.push(Value::string(char_to_string(ch)))
    }
    return out
  }
  let out = []
  let mut start = 0
  let sep_len = sep.length()
  while start <= s.length() {
    let rest = s.exact_view(start~)
    match rest.find(sep) {
      Some(i) => {
        out.push(Value::string(s.exact_view(start~, end=start + i).to_owned()))
        start = start + i + sep_len
        continue
      }
      None => {
        out.push(Value::string(s.exact_view(start~).to_owned()))
        return out
      }
    }
  }
  out
}

///|
fn char_to_string(ch : Char) -> String {
  let buf = StringBuilder()
  buf.write_char(ch)
  buf.to_string()
}

///|
fn explode_string(s : String) -> Array[Value] {
  let out = []
  for ch in s {
    out.push(Value::number(ch.to_int().to_double()))
  }
  out
}

///|
fn implode_array(a : Array[Value]) -> String raise EvalError {
  let buf = StringBuilder()
  for v in a {
    match v {
      Number(n, _) =>
        if n != n || n == @double.infinity || n == @double.neg_infinity {
          raise TypeError(
            json_type_with_value(v) +
            " can't be imploded, unicode codepoint needs to be numeric",
          )
        } else {
          let code = n.to_int()
          let ch = codepoint_or_replacement(code)
          buf.write_char(ch)
        }
      _ =>
        raise TypeError(
          json_type_with_value(v) +
          " can't be imploded, unicode codepoint needs to be numeric",
        )
    }
  }
  buf.to_string()
}

///|
fn codepoint_or_replacement(code : Int32) -> Char {
  if code < 0 || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF) {
    '\u{fffd}'
  } else {
    code.unsafe_to_char()
  }
}

///|
fn ascii_upcase_string(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    let code = ch.to_int()
    if code >= 'a'.to_int() && code <= 'z'.to_int() {
      buf.write_char((code - 32).unsafe_to_char())
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn ascii_downcase_string(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    let code = ch.to_int()
    if code >= 'A'.to_int() && code <= 'Z'.to_int() {
      buf.write_char((code + 32).unsafe_to_char())
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn join_item(v : Value) -> Value {
  match v {
    String(_) => v
    Number(n, repr) => Value::string(Value::number(n, repr?).to_json_string())
    JTrue => Value::string("true")
    JFalse => Value::string("false")
    JNull => Value::string("")
    _ => v
  }
}
