///|
fn builtin_number_is_normal(n : Double) -> Bool {
  n.is_finite() && n != 0.0 && builtin_fabs_number(n) >= 2.2250738585072014e-308
}

///|
fn jq_round_double(x : Double) -> Double {
  if !x.is_finite() {
    return x
  }
  let f = x.floor()
  let diff = x - f
  let rounded = if diff < 0.5 {
    f
  } else if diff > 0.5 {
    f + 1.0
  } else if x >= 0.0 {
    f + 1.0
  } else {
    f
  }
  if rounded == 0.0 && x < 0.0 {
    -0.0
  } else {
    rounded
  }
}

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
        Number(n, _) => [Value::boolean(n.is_nan())]
        _ => [Value::boolean(false)]
      }
    "isfinite" =>
      match input {
        Number(n, _) => [Value::boolean(n.is_finite())]
        _ => [Value::boolean(false)]
      }
    "isnormal" =>
      match input {
        Number(n, _) => [Value::boolean(builtin_number_is_normal(n))]
        _ => [Value::boolean(false)]
      }
    "finites" =>
      match input {
        Number(n, _) if n.is_finite() => [input]
        _ => []
      }
    "normals" =>
      match input {
        Number(n, _) if builtin_number_is_normal(n) => [input]
        _ => []
      }
    "isinfinite" =>
      match input {
        Number(n, _) => [Value::boolean(n.is_inf())]
        _ => [Value::boolean(false)]
      }
    "floor" => [json_number_value(call_require_number(name, input).floor())]
    "ceil" => [json_number_value(call_require_number(name, input).ceil())]
    "trunc" => [json_number_value(call_require_number(name, input).trunc())]
    "round" =>
      [json_number_value(jq_round_double(call_require_number(name, input)))]
    "rint" =>
      [json_number_value(math_extra_rint(call_require_number(name, input)))]
    "nearbyint" =>
      [
        json_number_value(
          math_extra_nearbyint(call_require_number(name, input)),
        ),
      ]
    "sqrt" => [json_number_value(call_require_number(name, input).sqrt())]
    "cbrt" => [json_number_value(@math.cbrt(call_require_number(name, input)))]
    "acos" => [json_number_value(@math.acos(call_require_number(name, input)))]
    "acosh" =>
      [json_number_value(@math.acosh(call_require_number(name, input)))]
    "asin" => [json_number_value(@math.asin(call_require_number(name, input)))]
    "asinh" =>
      [json_number_value(@math.asinh(call_require_number(name, input)))]
    "atan" => [json_number_value(@math.atan(call_require_number(name, input)))]
    "atanh" =>
      [json_number_value(@math.atanh(call_require_number(name, input)))]
    "cos" => [json_number_value(@math.cos(call_require_number(name, input)))]
    "cosh" => [json_number_value(@math.cosh(call_require_number(name, input)))]
    "sin" => [json_number_value(@math.sin(call_require_number(name, input)))]
    "sinh" => [json_number_value(@math.sinh(call_require_number(name, input)))]
    "tan" => [json_number_value(@math.tan(call_require_number(name, input)))]
    "tanh" => [json_number_value(@math.tanh(call_require_number(name, input)))]
    "exp" => [json_number_value(@math.exp(call_require_number(name, input)))]
    "exp2" =>
      [json_number_value(math_extra_exp2(call_require_number(name, input)))]
    "exp10" =>
      [json_number_value(math_extra_exp10(call_require_number(name, input)))]
    "expm1" =>
      [json_number_value(@math.expm1(call_require_number(name, input)))]
    "log" => [json_number_value(@math.ln(call_require_number(name, input)))]
    "log2" => [json_number_value(@math.log2(call_require_number(name, input)))]
    "log10" =>
      [json_number_value(@math.log10(call_require_number(name, input)))]
    "log1p" =>
      [json_number_value(math_extra_log1p(call_require_number(name, input)))]
    "logb" =>
      [json_number_value(math_extra_logb(call_require_number(name, input)))]
    "tgamma" =>
      [json_number_value(math_extra_tgamma(call_require_number(name, input)))]
    "gamma" =>
      [json_number_value(math_extra_gamma(call_require_number(name, input)))]
    "lgamma" =>
      [json_number_value(math_extra_lgamma(call_require_number(name, input)))]
    "erf" =>
      [json_number_value(math_extra_erf(call_require_number(name, input)))]
    "erfc" =>
      [json_number_value(math_extra_erfc(call_require_number(name, input)))]
    "j0" => [json_number_value(math_extra_j0(call_require_number(name, input)))]
    "j1" => [json_number_value(math_extra_j1(call_require_number(name, input)))]
    "y0" => [json_number_value(math_extra_y0(call_require_number(name, input)))]
    "y1" => [json_number_value(math_extra_y1(call_require_number(name, input)))]
    "significand" =>
      [
        json_number_value(
          math_extra_significand(call_require_number(name, input)),
        ),
      ]
    "frexp" => {
      let (fraction, exponent) = math_extra_frexp(
        call_require_number(name, input),
      )
      [Value::array([Value::number(fraction), Value::number(exponent)])]
    }
    "modf" => {
      let (fraction, integral) = math_extra_modf(
        call_require_number(name, input),
      )
      [Value::array([Value::number(fraction), Value::number(integral)])]
    }
    "lgamma_r" => {
      let (value, sign) = math_extra_lgamma_r(call_require_number(name, input))
      [Value::array([Value::number(value), Value::number(sign)])]
    }
    "abs" =>
      match input {
        Number(n, repr) => [json_number_abs_value(n, repr)]
        JNull | JTrue | JFalse =>
          raise TypeError(json_type_with_value(input) + " cannot be negated")
        _ => [input]
      }
    "fabs" =>
      [json_number_value(builtin_fabs_number(call_require_number(name, input)))]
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
