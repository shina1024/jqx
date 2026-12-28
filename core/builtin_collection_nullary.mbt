///|
fn dispatch_nullary_collection_builtin(
  name : String,
  input : Value,
) -> Array[Value]? raise EvalError {
  let out = match name {
    "length" =>
      match input {
        Array(a) => [Value::number(a.length().to_double())]
        Object(o) => [Value::number(o.length().to_double())]
        String(s) => [Value::number(string_codepoint_length(s).to_double())]
        JNull => [Value::number(0.0)]
        Number(n, repr) => [json_number_abs_value(n, repr)]
        _ =>
          raise TypeError("Cannot get length of " + json_type_with_value(input))
      }
    "keys" =>
      match input {
        Object(o) => {
          let out = []
          for k in object_keys_lex_sorted(o) {
            out.push(Value::string(k))
          }
          [Value::array(out)]
        }
        Array(a) => {
          let out = []
          for i in 0..<a.length() {
            out.push(Value::number(i.to_double()))
          }
          [Value::array(out)]
        }
        _ => raise TypeError(json_type_with_value(input) + " has no keys")
      }
    "keys_unsorted" =>
      match input {
        Object(o) => {
          let out = []
          for k in o.keys() {
            out.push(Value::string(k))
          }
          [Value::array(out)]
        }
        Array(a) => {
          let out = []
          for i in 0..<a.length() {
            out.push(Value::number(i.to_double()))
          }
          [Value::array(out)]
        }
        _ => raise TypeError(json_type_with_value(input) + " has no keys")
      }
    "add" =>
      match input {
        Array(a) => {
          let mut acc = Value::null()
          for v in a {
            acc = json_add_pair(acc, v)
          }
          [acc]
        }
        Object(o) => {
          let mut acc = Value::null()
          for kv in object_entries_in_order(o) {
            acc = json_add_pair(acc, kv.1)
          }
          [acc]
        }
        _ =>
          raise TypeError("Cannot iterate over " + json_type_with_value(input))
      }
    "first" => [nth_on_input(input, Value::number(0.0))]
    "last" => [nth_on_input(input, Value::number(-1.0))]
    "any" => {
      let values = collection_values(input)
      let mut ok = false
      for v in values {
        if is_truthy(v) {
          ok = true
          break
        }
      }
      [Value::boolean(ok)]
    }
    "all" => {
      let values = collection_values(input)
      let mut ok = true
      for v in values {
        if !is_truthy(v) {
          ok = false
          break
        }
      }
      [Value::boolean(ok)]
    }
    "flatten" => [flatten_default(input)]
    "combinations" =>
      match input {
        Array(groups_raw) => {
          let groups = []
          for entry in groups_raw {
            match entry {
              Array(group) => groups.push(group)
              _ =>
                raise TypeError("combinations input must be an array of arrays")
            }
          }
          combinations_from_groups(groups)
        }
        _ => raise TypeError("combinations input must be an array")
      }
    "transpose" => [transpose_json(input)]
    "to_entries" => [to_entries_json(input)]
    "from_entries" => [from_entries_json(input)]
    "sort" =>
      match input {
        Array(a) => [Value::array(sort_json_array(a))]
        _ =>
          raise TypeError(
            json_type_with_value(input) +
            " cannot be sorted, as it is not an array",
          )
      }
    "min" =>
      match input {
        Array(a) => [min_json_array(a)]
        _ =>
          raise TypeError(
            json_type_with_value(input) +
            " and " +
            json_type_with_value(input) +
            " cannot be iterated over",
          )
      }
    "max" =>
      match input {
        Array(a) => [max_json_array(a)]
        _ =>
          raise TypeError(
            json_type_with_value(input) +
            " and " +
            json_type_with_value(input) +
            " cannot be iterated over",
          )
      }
    "unique" =>
      match input {
        Array(a) => [Value::array(unique_sorted_json_array(sort_json_array(a)))]
        _ =>
          raise TypeError(
            json_type_with_value(input) +
            " cannot be sorted, as it is not an array",
          )
      }
    "reverse" =>
      match input {
        Array(a) => {
          let out = []
          for i in 0..<a.length() {
            out.push(a[a.length() - 1 - i])
          }
          [Value::array(out)]
        }
        JNull => [Value::array([])]
        Number(n, _) =>
          if n == 0.0 {
            [Value::array([])]
          } else {
            index_type_error(input, Value::number(0.0))
          }
        String(s) => {
          let len = string_codepoint_length(s)
          if len == 0 {
            [Value::array([])]
          } else {
            index_type_error(input, Value::number((len - 1).to_double()))
          }
        }
        Object(o) =>
          if o.length() == 0 {
            [Value::array([])]
          } else {
            index_type_error(input, Value::number(0.0))
          }
        JTrue | JFalse =>
          raise TypeError(json_type_with_value(input) + " has no length")
      }
    _ => return None
  }
  Some(out)
}
