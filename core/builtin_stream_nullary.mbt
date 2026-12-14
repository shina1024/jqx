///|
fn dispatch_nullary_stream_builtin(
  runtime : RuntimeContext,
  name : String,
  input : Value,
) -> Array[Value]? raise EvalError {
  let out = match name {
    "have_decnum" => [Value::boolean(true)]
    "modulemeta" =>
      match input {
        String(name) => raise TypeError("module not found: " + name)
        _ =>
          [
            Value::object_from_entries([
              ("deps", Value::array([])),
              ("defs", Value::object(Map([]))),
            ]),
          ]
      }
    "env" => [Value::object(Map([]))]
    "builtins" => [Value::array(builtin_list())]
    "error" => raise Thrown(input)
    "halt" => raise HaltSignal(0, Value::null(), [])
    "halt_error" => raise HaltSignal(5, input, [])
    "debug" => [input, Value::array([Value::string("DEBUG:"), input])]
    "input" => raise TypeError("break")
    "type" => [Value::string(json_type_name(input))]
    "values" =>
      match input {
        JNull => []
        _ => [input]
      }
    "nulls" =>
      match input {
        JNull => [input]
        _ => []
      }
    "booleans" =>
      match input {
        JTrue | JFalse => [input]
        _ => []
      }
    "numbers" =>
      match input {
        Number(_, _) => [input]
        _ => []
      }
    "strings" =>
      match input {
        String(_) => [input]
        _ => []
      }
    "arrays" =>
      match input {
        Array(_) => [input]
        _ => []
      }
    "objects" =>
      match input {
        Object(_) => [input]
        _ => []
      }
    "iterables" =>
      match input {
        Array(_) | Object(_) => [input]
        _ => []
      }
    "scalars" =>
      match input {
        Array(_) | Object(_) => []
        _ => [input]
      }
    "paths" => collect_paths(runtime, input, [], None, Map([]))
    "tostream" => [Value::array([Value::array([]), input])]
    "recurse" => {
      let out = []
      append_recurse_values(input, out)
      out
    }
    _ => return None
  }
  Some(out)
}
