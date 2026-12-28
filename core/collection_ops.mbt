///|
fn collection_values(input : Value) -> Array[Value] raise EvalError {
  match input {
    Array(a) => a
    Object(o) => {
      let out = []
      for kv in object_entries_in_order(o) {
        out.push(kv.1)
      }
      out
    }
    _ =>
      raise TypeError(
        "Cannot iterate over " + json_type_with_value_dump_trunc(input),
      )
  }
}

///|
fn flatten_sub_one(depth : Value) -> Value raise EvalError {
  match depth {
    Number(n, _) => json_number_value(n - 1.0)
    _ =>
      raise TypeError(
        json_type_with_value_dump_trunc(depth) +
        " and number (1) cannot be subtracted",
      )
  }
}

///|
fn flatten_collect(
  input : Value,
  depth : Value,
  check_negative : Bool,
) -> Value raise EvalError {
  if check_negative && compare_json(depth, Value::number(0.0)) < 0 {
    raise TypeError("flatten depth must not be negative")
  }
  let root = collection_values(input)
  let out = []
  let stack : Array[(Value, Value)] = []
  for i = root.length() - 1; i >= 0; i = i - 1 {
    stack.push((root[i], depth))
  }
  while stack.length() > 0 {
    let (item, current_depth) = stack.pop().unwrap()
    match item {
      Array(inner) =>
        if !json_equal_checked(current_depth, Value::number(0.0)) {
          let next_depth = flatten_sub_one(current_depth)
          for i = inner.length() - 1; i >= 0; i = i - 1 {
            stack.push((inner[i], next_depth))
          }
        } else {
          out.push(item)
        }
      _ => out.push(item)
    }
  }
  Value::array(out)
}

///|
fn flatten_default(input : Value) -> Value raise EvalError {
  flatten_collect(input, Value::number(-1.0), false)
}

///|
fn flatten_with_depth(input : Value, depth : Value) -> Value raise EvalError {
  flatten_collect(input, depth, true)
}

///|
fn reverse_json(input : Value) -> Value raise EvalError {
  let len = jq_length_number(input)
  let out = []
  let mut current = 0.0
  while !(current >= len) {
    let index = len - 1.0 - current
    out.push(jv_get_value(input, json_number_value(index)))
    current += 1.0
  }
  Value::array(out)
}

///|
fn transpose_json(input : Value) -> Value raise EvalError {
  let rows = collection_values(input)
  let lengths = []
  for row in rows {
    lengths.push(jq_length_value(row))
  }
  let max_value = if lengths.length() == 0 {
    Value::null()
  } else {
    max_json_array(lengths)
  }
  let max_len = match max_value {
    JNull | JFalse => 0.0
    Number(n, _) => n
    _ => 0.0
  }
  let out = []
  let mut i = 0.0
  while !(i >= max_len) {
    let key = json_number_value(i)
    let col = []
    for row in rows {
      col.push(jv_get_value(row, key))
    }
    out.push(Value::array(col))
    i += 1.0
  }
  Value::array(out)
}

///|
fn to_entries_json(input : Value) -> Value raise EvalError {
  match input {
    Object(o) => {
      let out = []
      for kv in object_entries_in_order(o) {
        out.push(
          Value::object_from_entries([
            ("key", Value::string(kv.0)),
            ("value", kv.1),
          ]),
        )
      }
      Value::array(out)
    }
    Array(a) => {
      let out = []
      for i in 0..<a.length() {
        out.push(
          Value::object_from_entries([
            ("key", Value::number(i.to_double())),
            ("value", a[i]),
          ]),
        )
      }
      Value::array(out)
    }
    _ => raise TypeError(json_type_with_value(input) + " has no keys")
  }
}

///|
fn entry_key_value(entry : Value) -> (Value, Value) raise EvalError {
  let key = match jv_field_access(entry, "key") {
    Some(v) if is_truthy(v) => v
    _ =>
      match jv_field_access(entry, "Key") {
        Some(v) if is_truthy(v) => v
        _ =>
          match jv_field_access(entry, "name") {
            Some(v) if is_truthy(v) => v
            _ => jv_field_access(entry, "Name").unwrap_or(Value::null())
          }
      }
  }
  let value = if has_key(entry, Value::string("value")) {
    jv_field_access(entry, "value").unwrap_or(Value::null())
  } else {
    jv_field_access(entry, "Value").unwrap_or(Value::null())
  }
  (key, value)
}

///|
fn from_entries_json(input : Value) -> Value raise EvalError {
  let entries = collection_values(input)
  let builder = JsonObjectBuilder::new()
  for entry in entries {
    let (key, value) = entry_key_value(entry)
    match key {
      String(name) => builder.set(name, value)
      _ =>
        raise TypeError(
          "Cannot use " +
          json_type_with_value_dump_trunc(key) +
          " as object key",
        )
    }
  }
  builder.build_value()
}

///|
fn json_sort_rank(j : Value) -> Int32 {
  match j {
    JNull => 0
    JFalse => 1
    JTrue => 2
    Number(_, _) => 3
    String(_) => 4
    Array(_) => 5
    Object(_) => 6
  }
}

///|
priv enum JsonCompareTask {
  CompareValues(Value, Value, Int32)
  CompareLengths(Int32, Int32)
}

///|
fn compare_json(
  a : Value,
  b : Value,
  max_depth~ : Int32 = MAX_VALUE_DEPTH,
) -> Int32 raise EvalError {
  let pending : Array[JsonCompareTask] = [CompareValues(a, b, 0)]
  while pending.length() > 0 {
    match pending.pop().unwrap() {
      CompareLengths(left, right) => {
        if left < right {
          return -1
        }
        if left > right {
          return 1
        }
      }
      CompareValues(left, right, depth) => {
        if depth > max_depth {
          raise TypeError("Comparison too deep")
        }
        let left_rank = json_sort_rank(left)
        let right_rank = json_sort_rank(right)
        if left_rank < right_rank {
          return -1
        }
        if left_rank > right_rank {
          return 1
        }
        match (left, right) {
          (JNull, JNull) | (JFalse, JFalse) | (JTrue, JTrue) => ()
          (Number(x, rx), Number(y, ry)) => {
            if x != x {
              return -1
            }
            if y != y {
              return 1
            }
            let cmp = match (rx, ry) {
              (Some(a), Some(b)) =>
                match decimal_compare_repr(a, b) {
                  Some(value) => value
                  None => if x < y { -1 } else if x > y { 1 } else { 0 }
                }
              _ => if x < y { -1 } else if x > y { 1 } else { 0 }
            }
            if cmp != 0 {
              return cmp
            }
          }
          (String(x), String(y)) => {
            let cmp = string_compare_jq(x, y)
            if cmp != 0 {
              return cmp
            }
          }
          (Array(x), Array(y)) => {
            let n = if x.length() < y.length() {
              x.length()
            } else {
              y.length()
            }
            pending.push(CompareLengths(x.length(), y.length()))
            for i = n - 1; i >= 0; i = i - 1 {
              pending.push(CompareValues(x[i], y[i], depth + 1))
            }
          }
          (Object(x), Object(y)) => {
            if depth + 1 > max_depth {
              raise TypeError("Comparison too deep")
            }
            let left_keys = object_keys_lex_sorted(x)
            let right_keys = object_keys_lex_sorted(y)
            let key_count = if left_keys.length() < right_keys.length() {
              left_keys.length()
            } else {
              right_keys.length()
            }
            for i in 0..<key_count {
              if depth + 2 > max_depth {
                raise TypeError("Comparison too deep")
              }
              let key_cmp = string_compare_jq(left_keys[i], right_keys[i])
              if key_cmp != 0 {
                return key_cmp
              }
            }
            if left_keys.length() < right_keys.length() {
              return -1
            }
            if left_keys.length() > right_keys.length() {
              return 1
            }
            for i = left_keys.length() - 1; i >= 0; i = i - 1 {
              let key = left_keys[i]
              let left_value = x.get(key).unwrap_or(Value::null())
              let right_value = y.get(key).unwrap_or(Value::null())
              pending.push(CompareValues(left_value, right_value, depth + 1))
            }
          }
          _ => ()
        }
      }
    }
  }
  0
}

///|
fn sort_json_array(a : Array[Value]) -> Array[Value] raise EvalError {
  fn merge_sorted_json(
    left : Array[Value],
    right : Array[Value],
  ) -> Array[Value] raise EvalError {
    let merged = []
    let mut i = 0
    let mut j = 0
    while i < left.length() && j < right.length() {
      if compare_json(left[i], right[j]) <= 0 {
        merged.push(left[i])
        i += 1
      } else {
        merged.push(right[j])
        j += 1
      }
    }
    for k in i..<left.length() {
      merged.push(left[k])
    }
    for k in j..<right.length() {
      merged.push(right[k])
    }
    merged
  }

  let n = a.length()
  if n <= 1 {
    return a.copy()
  }
  let mid = n / 2
  let left = []
  let right = []
  for i in 0..<mid {
    left.push(a[i])
  }
  for i in mid..<n {
    right.push(a[i])
  }
  merge_sorted_json(sort_json_array(left), sort_json_array(right))
}

///|
fn min_json_array(a : Array[Value]) -> Value raise EvalError {
  if a.length() == 0 {
    return Value::null()
  }
  let mut best = a[0]
  for i in 1..<a.length() {
    if compare_json(a[i], best) < 0 {
      best = a[i]
    }
  }
  best
}

///|
fn max_json_array(a : Array[Value]) -> Value raise EvalError {
  if a.length() == 0 {
    return Value::null()
  }
  let mut best = a[0]
  for i in 1..<a.length() {
    if compare_json(a[i], best) > 0 {
      best = a[i]
    }
  }
  best
}

///|
fn minmax_by_keyed(
  keyed : Array[(Value, Value)],
  choose_max~ : Bool,
) -> Value raise EvalError {
  if keyed.length() == 0 {
    return Value::null()
  }
  let mut best_value = keyed[0].1
  let mut best_key = keyed[0].0
  for i in 1..<keyed.length() {
    let value = keyed[i].1
    let key = keyed[i].0
    let cmp = compare_json(key, best_key)
    if choose_max {
      if cmp >= 0 {
        best_value = value
        best_key = key
      }
    } else if cmp < 0 {
      best_value = value
      best_key = key
    }
  }
  best_value
}

///|
fn unique_sorted_json_array(a : Array[Value]) -> Array[Value] raise EvalError {
  let out = []
  let mut prev = Value::null()
  let mut has_prev = false
  for v in a {
    if !has_prev || compare_json(prev, v) != 0 {
      out.push(v)
      prev = v
      has_prev = true
    }
  }
  out
}

///|
fn sort_keyed_pairs(
  items : Array[(Value, Value)],
) -> Array[(Value, Value)] raise EvalError {
  fn merge_sorted_pairs(
    left : Array[(Value, Value)],
    right : Array[(Value, Value)],
  ) -> Array[(Value, Value)] raise EvalError {
    let merged : Array[(Value, Value)] = []
    let mut i = 0
    let mut j = 0
    while i < left.length() && j < right.length() {
      if compare_json(left[i].0, right[j].0) <= 0 {
        merged.push(left[i])
        i += 1
      } else {
        merged.push(right[j])
        j += 1
      }
    }
    for k in i..<left.length() {
      merged.push(left[k])
    }
    for k in j..<right.length() {
      merged.push(right[k])
    }
    merged
  }

  let n = items.length()
  if n <= 1 {
    return items.copy()
  }
  let mid = n / 2
  let left : Array[(Value, Value)] = []
  let right : Array[(Value, Value)] = []
  for i in 0..<mid {
    left.push(items[i])
  }
  for i in mid..<n {
    right.push(items[i])
  }
  merge_sorted_pairs(sort_keyed_pairs(left), sort_keyed_pairs(right))
}

///|
fn bsearch_json_array(
  a : Array[Value],
  needle : Value,
) -> Int32 raise EvalError {
  let mut lo = 0
  let mut hi = a.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    let cmp = compare_json(a[mid], needle)
    if cmp < 0 {
      lo = mid + 1
    } else if cmp > 0 {
      hi = mid
    } else {
      return mid
    }
  }
  -(lo + 1)
}

///|
fn find_string_indices(haystack : String, pattern : String) -> Array[Int32] {
  let source_chars = []
  for ch in haystack {
    source_chars.push(ch)
  }
  let pattern_chars = []
  for ch in pattern {
    pattern_chars.push(ch)
  }
  if pattern_chars.length() == 0 {
    return []
  }
  if pattern_chars.length() > source_chars.length() {
    return []
  }
  let prefix = [0]
  let mut prefix_index = 1
  let mut prefix_length = 0
  while prefix_index < pattern_chars.length() {
    if pattern_chars[prefix_index] == pattern_chars[prefix_length] {
      prefix_length += 1
      prefix.push(prefix_length)
      prefix_index += 1
    } else if prefix_length > 0 {
      prefix_length = prefix[prefix_length - 1]
    } else {
      prefix.push(0)
      prefix_index += 1
    }
  }
  let out = []
  let mut source_index = 0
  let mut pattern_index = 0
  while source_index < source_chars.length() {
    if source_chars[source_index] == pattern_chars[pattern_index] {
      if pattern_index == pattern_chars.length() - 1 {
        out.push(source_index - pattern_chars.length() + 1)
        pattern_index = prefix[pattern_index]
      } else {
        pattern_index += 1
      }
      source_index += 1
    } else if pattern_index > 0 {
      pattern_index = prefix[pattern_index - 1]
    } else {
      source_index += 1
    }
  }
  out
}

///|
fn find_array_indices(
  haystack : Array[Value],
  pattern : Value,
) -> Array[Int32] raise EvalError {
  match pattern {
    Array(needle) => {
      let n = needle.length()
      if n == 0 || n > haystack.length() {
        return []
      }
      let out = []
      for i in 0..<(haystack.length() - n + 1) {
        let mut matched = true
        for j in 0..<n {
          if !json_equal_checked(haystack[i + j], needle[j]) {
            matched = false
            break
          }
        }
        if matched {
          out.push(i)
        }
      }
      out
    }
    _ => {
      let out = []
      for i in 0..<haystack.length() {
        if json_equal_checked(haystack[i], pattern) {
          out.push(i)
        }
      }
      out
    }
  }
}

///|
