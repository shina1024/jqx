///|
fn dispatch_nullary_numeric_builtin(
  runtime : RuntimeContext,
  name : String,
  input : Value,
) -> Array[Value]? raise EvalError {
  let out = match name {
    "now" => [json_number_value(runtime.host.now_seconds())]
    "gmtime" => [gmtime_json(input)]
    "localtime" => [local_datetime_json(runtime, input)]
    "mktime" => [mktime_json(input)]
    "todate" | "todateiso8601" => [todate_iso8601_json(input)]
    "nan" => [Value::number(@double.infinity - @double.infinity)]
    "infinite" => [Value::number(@double.infinity)]
    "isnan" =>
      match input {
        Number(n, _) => [Value::boolean(n != n)]
        _ => [Value::boolean(false)]
      }
    "isfinite" =>
      match input {
        Number(n, _) => [Value::boolean(n.is_finite())]
        _ => [Value::boolean(false)]
      }
    "finites" =>
      match input {
        Number(n, _) if n.is_finite() => [input]
        _ => []
      }
    "isinfinite" =>
      match input {
        Number(n, _) =>
          [Value::boolean(n == @double.infinity || n == @double.neg_infinity)]
        _ => [Value::boolean(false)]
      }
    "floor" =>
      match input {
        Number(n, _) => [json_number_value(n.floor())]
        _ =>
          raise TypeError(
            json_type_with_value(input) + " only numbers have floor",
          )
      }
    "sqrt" =>
      match input {
        Number(n, _) => [json_number_value(n.sqrt())]
        _ =>
          raise TypeError(
            json_type_with_value(input) + " only numbers have sqrt",
          )
      }
    "log2" =>
      match input {
        Number(n, _) => [json_number_value(@math.log2(n))]
        _ =>
          raise TypeError(
            json_type_with_value(input) + " only numbers have log2",
          )
      }
    "round" =>
      match input {
        Number(n, _) => [json_number_value(@math.round(n))]
        _ =>
          raise TypeError(
            json_type_with_value(input) + " only numbers have round",
          )
      }
    "sin" =>
      match input {
        Number(n, _) => [json_number_value(@math.sin(n))]
        _ =>
          raise TypeError(
            json_type_with_value(input) + " only numbers have sin",
          )
      }
    "cos" =>
      match input {
        Number(n, _) => [json_number_value(@math.cos(n))]
        _ =>
          raise TypeError(
            json_type_with_value(input) + " only numbers have cos",
          )
      }
    "atan" =>
      match input {
        Number(n, _) => [json_number_value(@math.atan(n))]
        _ =>
          raise TypeError(
            json_type_with_value(input) + " only numbers have atan",
          )
      }
    "abs" =>
      match input {
        Number(n, repr) => [json_number_abs_value(n, repr)]
        JNull | JTrue | JFalse =>
          raise TypeError(json_type_with_value(input) + " cannot be negated")
        _ => [input]
      }
    "fabs" =>
      match input {
        Number(n, _) => [json_number_value(builtin_fabs_number(n))]
        _ => raise TypeError(json_type_with_value(input) + " cannot be negated")
      }
    "tonumber" =>
      match input {
        Number(_, _) => [input]
        String(s) => {
          let parse_input = s
          if builtin_has_outer_trim_ws(parse_input) {
            raise TypeError(
              json_type_with_value(input) + " cannot be parsed as a number",
            )
          }
          try @string.parse_double(parse_input) catch {
            _ =>
              try parse(parse_input) catch {
                _ =>
                  raise TypeError(
                    json_type_with_value(input) +
                    " cannot be parsed as a number",
                  )
              } noraise {
                j =>
                  match j {
                    Number(_, _) => [j]
                    _ =>
                      raise TypeError(
                        json_type_with_value(input) +
                        " cannot be parsed as a number",
                      )
                  }
              }
          } noraise {
            n => [json_number_value(n)]
          }
        }
        _ =>
          raise TypeError(
            json_type_with_value(input) + " cannot be parsed as a number",
          )
      }
    "fromdate" | "fromdateiso8601" => [fromdate_iso8601_json(input)]
    _ => return None
  }
  Some(out)
}
