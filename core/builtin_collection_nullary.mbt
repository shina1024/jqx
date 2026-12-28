///|
fn dispatch_nullary_collection_builtin(
  name : String,
  input : Value,
) -> Array[Value]? raise EvalError {
  let out = match name {
    "length" => [jq_length_value(input)]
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
    "combinations" => combinations_nullary(input)
    "transpose" => [transpose_json(input)]
    "to_entries" => [to_entries_json(input)]
    "from_entries" => [from_entries_json(input)]
    "sort" =>
      match input {
        Array(a) => [Value::array(sort_json_array(a))]
        _ =>
          raise TypeError(
            json_type_with_value_dump_trunc(input) +
            " cannot be sorted, as it is not an array",
          )
      }
    "min" =>
      match input {
        Array(a) => [min_json_array(a)]
        _ =>
          raise TypeError(
            json_type_with_value_dump_trunc(input) +
            " and " +
            json_type_with_value_dump_trunc(input) +
            " cannot be iterated over",
          )
      }
    "max" =>
      match input {
        Array(a) => [max_json_array(a)]
        _ =>
          raise TypeError(
            json_type_with_value_dump_trunc(input) +
            " and " +
            json_type_with_value_dump_trunc(input) +
            " cannot be iterated over",
          )
      }
    "unique" =>
      match input {
        Array(a) => [Value::array(unique_sorted_json_array(sort_json_array(a)))]
        _ =>
          raise TypeError(
            json_type_with_value_dump_trunc(input) +
            " cannot be sorted, as it is not an array",
          )
      }
    "reverse" => [reverse_json(input)]
    _ => return None
  }
  Some(out)
}
