///|
#derive(Debug)
pub enum Value {
  JNull
  JTrue
  JFalse
  Number(Double, String?)
  String(String)
  Array(Array[Value])
  Object(JsonObject)
}

///|
/// Objects stay immutable across the CLI, MoonBit, and JS/TS surfaces.
/// Input and update order live in `key_order`; lookups use the shared
/// immutable hash map rather than a mutable per-object index.
#derive(Debug)
struct JsonObject {
  map : @immut_hashmap.HashMap[String, Value]
  key_order : Array[String]
}

///|
priv struct JsonObjectBuilder {
  map : Map[String, Value]
  key_order : Array[String]
}

///|
fn JsonObjectBuilder::new() -> JsonObjectBuilder {
  { map: Map([]), key_order: [], }
}

///|
fn JsonObjectBuilder::from_map(map : Map[String, Value]) -> JsonObjectBuilder {
  { map, key_order: Array::from_iter(map.keys()), }
}

///|
fn JsonObjectBuilder::from_object(obj : JsonObject) -> JsonObjectBuilder {
  { map: obj.to_map(), key_order: obj.keys(), }
}

///|
fn JsonObjectBuilder::copy(self : JsonObjectBuilder) -> JsonObjectBuilder {
  { map: self.map.copy(), key_order: self.key_order.copy(), }
}

///|
fn JsonObjectBuilder::get(self : JsonObjectBuilder, key : String) -> Value? {
  self.map.get(key)
}

///|
fn JsonObjectBuilder::set(
  self : JsonObjectBuilder,
  key : String,
  value : Value,
) -> Unit {
  if !self.map.contains(key) {
    self.key_order.push(key)
  }
  self.map[key] = value
}

///|
fn JsonObjectBuilder::build(self : JsonObjectBuilder) -> JsonObject {
  {
    map: @immut_hashmap.HashMap::from_iter(self.map.iter()),
    key_order: self.key_order.copy(),
  }
}

///|
fn JsonObjectBuilder::build_value(self : JsonObjectBuilder) -> Value {
  Object(self.build())
}

///|
fn JsonObject::from_map(map : Map[String, Value]) -> JsonObject {
  JsonObjectBuilder::from_map(map).build()
}

///|
fn JsonObject::get(self : JsonObject, key : String) -> Value? {
  self.map.get(key)
}

///|
fn JsonObject::contains(self : JsonObject, key : String) -> Bool {
  self.map.contains(key)
}

///|
fn JsonObject::length(self : JsonObject) -> Int32 {
  self.map.length()
}

///|
fn JsonObject::keys(self : JsonObject) -> Array[String] {
  self.key_order.copy()
}

///|
pub fn JsonObject::iter(self : JsonObject) -> Array[(String, Value)] {
  object_entries_in_order(self)
}

///|
fn JsonObject::to_map(self : JsonObject) -> Map[String, Value] {
  Map::from_iter(self.map.iter())
}

///|
fn JsonObject::set(
  self : JsonObject,
  key : String,
  value : Value,
) -> JsonObject {
  let existed = self.map.contains(key)
  let next_map = self.map.insert(key, value)
  if existed {
    { map: next_map, key_order: self.key_order, }
  } else {
    let next_order = self.key_order.copy()
    next_order.push(key)
    { map: next_map, key_order: next_order, }
  }
}

///|
fn json_equal(a : Value, b : Value) -> Bool {
  let pending = [(a, b, 0)]
  while pending.length() > 0 {
    let current = pending.pop().unwrap()
    let left = current.0
    let right = current.1
    let depth = current.2
    match (left, right) {
      (Number(x, _), Number(y, _)) => if x != x || y != y { return false }
      _ => ()
    }
    if physical_equal(left, right) {
      continue
    }
    if depth > MAX_VALUE_DEPTH {
      return false
    }
    match (left, right) {
      (JNull, JNull) | (JTrue, JTrue) | (JFalse, JFalse) => ()
      (Number(x, rx), Number(y, ry)) => {
        let equal = match (rx, ry) {
          (Some(a), Some(b)) =>
            match decimal_compare_repr(a, b) {
              Some(cmp) => cmp == 0
              None => x == y
            }
          _ => x == y
        }
        if !equal {
          return false
        }
      }
      (String(x), String(y)) => if x != y { return false }
      (Array(x), Array(y)) => {
        if x.length() != y.length() {
          return false
        }
        for offset in 0..<x.length() {
          let i = x.length() - offset - 1
          pending.push((x[i], y[i], depth + 1))
        }
      }
      (Object(x), Object(y)) => {
        if x.length() != y.length() {
          return false
        }
        let entries = x.iter()
        for offset in 0..<entries.length() {
          let kv = entries[entries.length() - offset - 1]
          match y.get(kv.0) {
            Some(v) => pending.push((kv.1, v, depth + 1))
            None => return false
          }
        }
      }
      _ => return false
    }
  }
  true
}

///|
fn json_equal_checked(
  a : Value,
  b : Value,
  max_depth~ : Int32 = MAX_VALUE_DEPTH,
) -> Bool raise EvalError {
  let pending = [(a, b, 0)]
  while pending.length() > 0 {
    let current = pending.pop().unwrap()
    let left = current.0
    let right = current.1
    let depth = current.2
    match (left, right) {
      (Number(x, _), Number(y, _)) => if x != x || y != y { return false }
      _ => ()
    }
    if physical_equal(left, right) {
      continue
    }
    if depth > max_depth {
      raise TypeError("Equality check too deep")
    }
    match (left, right) {
      (JNull, JNull) | (JTrue, JTrue) | (JFalse, JFalse) => ()
      (Number(x, rx), Number(y, ry)) => {
        let equal = match (rx, ry) {
          (Some(a), Some(b)) =>
            match decimal_compare_repr(a, b) {
              Some(cmp) => cmp == 0
              None => x == y
            }
          _ => x == y
        }
        if !equal {
          return false
        }
      }
      (String(x), String(y)) => if x != y { return false }
      (Array(x), Array(y)) => {
        if x.length() != y.length() {
          return false
        }
        for offset in 0..<x.length() {
          let i = x.length() - offset - 1
          pending.push((x[i], y[i], depth + 1))
        }
      }
      (Object(x), Object(y)) => {
        if x.length() != y.length() {
          return false
        }
        let entries = x.iter()
        for offset in 0..<entries.length() {
          let kv = entries[entries.length() - offset - 1]
          match y.get(kv.0) {
            Some(v) => pending.push((kv.1, v, depth + 1))
            None => return false
          }
        }
      }
      _ => return false
    }
  }
  true
}

///|
pub impl Eq for Value with fn equal(self, other) {
  json_equal(self, other)
}

///|
pub impl Eq for Value with fn not_equal(self, other) {
  !json_equal(self, other)
}

///|
pub fn Value::null() -> Value {
  JNull
}

///|
pub fn Value::boolean(b : Bool) -> Value {
  if b {
    JTrue
  } else {
    JFalse
  }
}

///|
pub fn Value::number(n : Double, repr? : String) -> Value {
  Number(n, repr)
}

///|
pub fn Value::string(s : String) -> Value {
  String(s)
}

///|
pub fn Value::array(a : Array[Value]) -> Value {
  Array(a)
}

///|
pub fn Value::object(o : Map[String, Value]) -> Value {
  Object(JsonObject::from_map(o))
}

///|
pub fn Value::object_from_entries(entries : Array[(String, Value)]) -> Value {
  let builder = JsonObjectBuilder::new()
  for kv in entries {
    builder.set(kv.0, kv.1)
  }
  builder.build_value()
}

///|
priv enum FromJsonWork {
  FConvert(Json)
  FCollectArray(Int32)
  FCollectObject(Array[String])
}

///|
pub fn Value::from_json(input : Json) -> Value {
  let work : Array[FromJsonWork] = [FConvert(input)]
  let results : Array[Value] = []
  while work.length() > 0 {
    match work.pop() {
      Some(FConvert(json)) =>
        match json {
          Null => results.push(Value::null())
          True => results.push(Value::boolean(true))
          False => results.push(Value::boolean(false))
          Number(n, repr~) => results.push(Value::number(n, repr?))
          String(s) => results.push(Value::string(s))
          Array(values) => {
            work.push(FCollectArray(values.length()))
            for i = values.length() - 1; i >= 0; i = i - 1 {
              work.push(FConvert(values[i]))
            }
          }
          Object(obj) => {
            let keys = []
            let vals = []
            for key, value in obj {
              keys.push(key)
              vals.push(value)
            }
            work.push(FCollectObject(keys))
            for i = vals.length() - 1; i >= 0; i = i - 1 {
              work.push(FConvert(vals[i]))
            }
          }
        }
      Some(FCollectArray(n)) => {
        let start = results.length() - n
        let items = []
        for i in start..<results.length() {
          items.push(results[i])
        }
        while results.length() > start {
          let _ = results.pop()
        }
        results.push(Value::array(items))
      }
      Some(FCollectObject(keys)) => {
        let n = keys.length()
        let start = results.length() - n
        let entries = []
        for i in 0..<n {
          entries.push((keys[i], results[start + i]))
        }
        while results.length() > start {
          let _ = results.pop()
        }
        results.push(Value::object_from_entries(entries))
      }
      None => ()
    }
  }
  results[0]
}

///|
priv enum ToJsonWork {
  TConvert(Value)
  TCollectArray(Int32)
  TCollectObject(Array[String])
}

///|
pub fn Value::to_json(self : Value) -> Json {
  let work : Array[ToJsonWork] = [TConvert(self)]
  let results : Array[Json] = []
  while work.length() > 0 {
    match work.pop() {
      Some(TConvert(value)) =>
        match value {
          JNull => results.push(null)
          JTrue => results.push(Json::boolean(true))
          JFalse => results.push(Json::boolean(false))
          Number(n, repr) => results.push(Json::number(n, repr?))
          String(s) => results.push(Json::string(s))
          Array(values) => {
            work.push(TCollectArray(values.length()))
            for i = values.length() - 1; i >= 0; i = i - 1 {
              work.push(TConvert(values[i]))
            }
          }
          Object(obj) => {
            let keys = []
            let vals = []
            for kv in obj.iter() {
              keys.push(kv.0)
              vals.push(kv.1)
            }
            work.push(TCollectObject(keys))
            for i = vals.length() - 1; i >= 0; i = i - 1 {
              work.push(TConvert(vals[i]))
            }
          }
        }
      Some(TCollectArray(n)) => {
        let start = results.length() - n
        let items = []
        for i in start..<results.length() {
          items.push(results[i])
        }
        while results.length() > start {
          let _ = results.pop()
        }
        results.push(Json::array(items))
      }
      Some(TCollectObject(keys)) => {
        let n = keys.length()
        let start = results.length() - n
        let out = Map([])
        for i in 0..<n {
          out[keys[i]] = results[start + i]
        }
        while results.length() > start {
          let _ = results.pop()
        }
        results.push(Json::object(out))
      }
      None => ()
    }
  }
  results[0]
}

///|
pub fn values_to_json(values : Array[Value]) -> Array[Json] {
  values.map(value => Value::to_json(value))
}

///|
pub fn values_to_json_text(values : Array[Value]) -> Array[String] {
  values.map(value => value.to_json_string())
}

///|
fn decimal_expand_positive_exponent(raw : String) -> String? {
  let mut exp_index = -1
  for i in 0..<raw.length() {
    let ch = raw.unsafe_get(i).to_int().unsafe_to_char()
    if ch == 'e' || ch == 'E' {
      exp_index = i
      break
    }
  }
  if exp_index < 0 {
    return None
  }
  let mantissa = raw.exact_view(start=0, end=exp_index).to_owned()
  let exp_part = raw
    .exact_view(start=exp_index + 1, end=raw.length())
    .to_owned()
  let exp_value = try @string.parse_int64(exp_part) catch {
    _ => return None
  } noraise {
    v => v.to_int()
  }
  if exp_value < 0 {
    return None
  }
  let mut negative = false
  let mut pos = 0
  if mantissa.length() > 0 {
    let first = mantissa.unsafe_get(0).to_int().unsafe_to_char()
    if first == '-' {
      negative = true
      pos = 1
    } else if first == '+' {
      pos = 1
    }
  }
  let mut dot_index = -1
  for i in pos..<mantissa.length() {
    let ch = mantissa.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '.' {
      if dot_index >= 0 {
        return None
      }
      dot_index = i
      continue
    }
    if !is_ascii_digit(ch) {
      return None
    }
  }
  let int_end = if dot_index >= 0 { dot_index } else { mantissa.length() }
  let frac_start = if dot_index >= 0 { dot_index + 1 } else { int_end }
  let int_part = mantissa.exact_view(start=pos, end=int_end).to_owned()
  let frac_part = mantissa
    .exact_view(start=frac_start, end=mantissa.length())
    .to_owned()
  let digits = int_part + frac_part
  if digits.length() == 0 {
    return None
  }
  let frac_len = frac_part.length()
  let exp_nonneg = exp_value
  let sign = if negative { "-" } else { "" }
  if exp_nonneg >= frac_len {
    let zero_count = exp_nonneg - frac_len
    let buf = StringBuilder()
    buf.write_string(sign)
    buf.write_string(digits)
    for _ in 0..<zero_count {
      buf.write_char('0')
    }
    Some(buf.to_string())
  } else {
    let integer_len = digits.length() - (frac_len - exp_nonneg)
    let buf = StringBuilder()
    buf.write_string(sign)
    if integer_len > 0 {
      buf.write_string(digits.exact_view(start=0, end=integer_len).to_owned())
    } else {
      buf.write_char('0')
    }
    buf.write_char('.')
    buf.write_string(
      digits.exact_view(start=integer_len, end=digits.length()).to_owned(),
    )
    Some(buf.to_string())
  }
}

///|
fn sort_strings_lex(input : Array[String]) -> Array[String] {
  fn merge_sorted_strings(
    left : Array[String],
    right : Array[String],
  ) -> Array[String] {
    let merged = []
    let mut i = 0
    let mut j = 0
    while i < left.length() && j < right.length() {
      if string_compare_jq(left[i], right[j]) <= 0 {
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

  let n = input.length()
  if n <= 1 {
    return input.copy()
  }
  let mid = n / 2
  let left = []
  let right = []
  for i in 0..<mid {
    left.push(input[i])
  }
  for i in mid..<n {
    right.push(input[i])
  }
  merge_sorted_strings(sort_strings_lex(left), sort_strings_lex(right))
}

///|
fn object_keys_lex_sorted(o : JsonObject) -> Array[String] {
  sort_strings_lex(o.key_order)
}

///|
fn object_entries_in_order(o : JsonObject) -> Array[(String, Value)] {
  let out = []
  for key in o.key_order {
    match o.get(key) {
      Some(value) => out.push((key, value))
      None => ()
    }
  }
  out
}
