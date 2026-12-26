///|
fn call_regex_flag_supported(flag : Char) -> Bool {
  flag == 'g' ||
  flag == 'i' ||
  flag == 'l' ||
  flag == 'm' ||
  flag == 'n' ||
  flag == 'p' ||
  flag == 's' ||
  flag == 'x'
}

///|
fn call_parse_regex_flags(
  name : String,
  value : Value,
) -> String raise EvalError {
  call_parse_regex_flags_with_options(name, value)
}

///|
fn call_parse_regex_flags_with_options(
  name : String,
  value : Value,
  append_global~ : Bool = false,
) -> String raise EvalError {
  let base = match value {
    JNull => ""
    String(flags) => flags
    _ => raise TypeError(name + " flags must be a string or null")
  }
  let flags = if append_global && !split_regex_flag_enabled(base, 'g') {
    base + "g"
  } else {
    base
  }
  for flag in flags {
    if !call_regex_flag_supported(flag) {
      raise TypeError(flags + " is not a valid modifier string")
    }
  }
  flags
}

///|
priv struct RegexPatternInput {
  pattern : String
  inline_flags : String
}

///|
fn parse_regex_pattern_input(
  value : Value,
  allow_array : Bool,
) -> RegexPatternInput raise EvalError {
  match value {
    String(pattern) => { pattern, inline_flags: "", }
    Array(values) =>
      if !allow_array {
        raise TypeError(json_type_with_value(value) + " is not a string")
      } else if values.length() == 0 {
        raise TypeError(json_type_name(value) + " not a string or array")
      } else {
        let pattern = match values[0] {
          String(pattern) => pattern
          _ =>
            raise TypeError(
              json_type_with_value(values[0]) + " is not a string",
            )
        }
        let inline_flags = if values.length() >= 2 {
          match values[1] {
            String(flags) => flags
            _ =>
              raise TypeError(
                json_type_with_value(values[1]) + " is not a string",
              )
          }
        } else {
          ""
        }
        { pattern, inline_flags, }
      }
    _ => raise TypeError(json_type_name(value) + " not a string or array")
  }
}

///|
fn dispatch_string_builtin(
  runtime : RuntimeContext,
  name : String,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
) -> Array[Value]? raise EvalError {
  match name {
    "format" =>
      if args.length() != 1 {
        raise UnknownFunction("format")
      } else {
        let formats = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for format_value in formats {
          match format_value {
            String(format_name) =>
              out.push(apply_builtin_format_name(format_name, input))
            _ =>
              raise TypeError(
                json_type_with_value(format_value) + " is not a valid format",
              )
          }
        }
        Some(out)
      }
    "startswith" =>
      if args.length() != 1 {
        raise UnknownFunction("startswith")
      } else {
        let target = args[0]
        let needles = execute_with_runtime(runtime, target, input, env)
        let out = []
        for needle in needles {
          match (input, needle) {
            (String(h), String(n)) => out.push(Value::boolean(h.has_prefix(n)))
            _ => raise TypeError("startswith() requires string inputs")
          }
        }
        Some(out)
      }
    "endswith" =>
      if args.length() != 1 {
        raise UnknownFunction("endswith")
      } else {
        let target = args[0]
        let needles = execute_with_runtime(runtime, target, input, env)
        let out = []
        for needle in needles {
          match (input, needle) {
            (String(h), String(n)) => out.push(Value::boolean(h.has_suffix(n)))
            _ => raise TypeError("endswith() requires string inputs")
          }
        }
        Some(out)
      }
    "ltrimstr" =>
      if args.length() != 1 {
        raise UnknownFunction("ltrimstr")
      } else {
        let needles = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for needle in needles {
          match (input, needle) {
            (String(h), String(n)) =>
              if h.has_prefix(n) {
                out.push(
                  Value::string(h.exact_view(start=n.length()).to_owned()),
                )
              } else {
                out.push(Value::string(h))
              }
            _ => raise TypeError("startswith() requires string inputs")
          }
        }
        Some(out)
      }
    "trimstr" =>
      if args.length() != 1 {
        raise UnknownFunction("trimstr")
      } else {
        let needles = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for needle in needles {
          match (input, needle) {
            (String(h), String(n)) =>
              if n.length() == 0 {
                out.push(Value::string(h))
              } else {
                let mut trimmed = h
                if trimmed.has_prefix(n) {
                  trimmed = trimmed.exact_view(start=n.length()).to_owned()
                }
                if trimmed.has_suffix(n) {
                  trimmed = trimmed
                    .exact_view(start=0, end=trimmed.length() - n.length())
                    .to_owned()
                }
                out.push(Value::string(trimmed))
              }
            _ => raise TypeError("startswith() requires string inputs")
          }
        }
        Some(out)
      }
    "rtrimstr" =>
      if args.length() != 1 {
        raise UnknownFunction("rtrimstr")
      } else {
        let needles = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for needle in needles {
          match (input, needle) {
            (String(h), String(n)) =>
              if n.length() == 0 {
                out.push(Value::string(h))
              } else if h.has_suffix(n) {
                out.push(
                  Value::string(
                    h
                    .exact_view(start=0, end=h.length() - n.length())
                    .to_owned(),
                  ),
                )
              } else {
                out.push(Value::string(h))
              }
            _ => raise TypeError("endswith() requires string inputs")
          }
        }
        Some(out)
      }
    "join" =>
      if args.length() != 1 {
        raise UnknownFunction("join")
      } else {
        let values = collection_values(input)
        let seps = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for sep in seps {
          out.push(join_values(values, sep))
        }
        Some(out)
      }
    "split" =>
      if args.length() == 1 {
        let seps = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for sep in seps {
          match (input, sep) {
            (String(s), String(d)) => out.push(Value::array(split_string(s, d)))
            _ => raise TypeError("split input and separator must be strings")
          }
        }
        Some(out)
      } else if args.length() == 2 {
        let patterns = execute_with_runtime(runtime, args[0], input, env)
        let flag_values = execute_with_runtime(runtime, args[1], input, env)
        let out = []
        for pattern_value in patterns {
          match pattern_value {
            String(pattern) =>
              for flag_value in flag_values {
                let flags = call_parse_regex_flags_with_options(
                  "split",
                  flag_value,
                  append_global=true,
                )
                match input {
                  String(s) =>
                    out.push(
                      Value::array(
                        regex_split_tokens(runtime, s, pattern, flags),
                      ),
                    )
                  _ =>
                    raise TypeError("split input and separator must be strings")
                }
              }
            _ => raise TypeError("split input and separator must be strings")
          }
        }
        Some(out)
      } else {
        raise UnknownFunction("split")
      }
    "splits" =>
      if args.length() == 1 || args.length() == 2 {
        let patterns = execute_with_runtime(runtime, args[0], input, env)
        let flag_values = if args.length() == 2 {
          execute_with_runtime(runtime, args[1], input, env)
        } else {
          [Value::null()]
        }
        let out = []
        for pattern_value in patterns {
          match pattern_value {
            String(pattern) =>
              for flag_value in flag_values {
                let flags = call_parse_regex_flags_with_options(
                  "splits",
                  flag_value,
                  append_global=true,
                )
                match input {
                  String(s) =>
                    for part in regex_split_tokens(runtime, s, pattern, flags) {
                      out.push(part)
                    }
                  _ =>
                    raise TypeError(
                      "splits input and separator must be strings",
                    )
                }
              }
            _ => raise TypeError("splits input and separator must be strings")
          }
        }
        Some(out)
      } else {
        raise UnknownFunction("splits")
      }
    "test" =>
      if args.length() == 1 || args.length() == 2 {
        let patterns = execute_with_runtime(runtime, args[0], input, env)
        let explicit_flag_values = if args.length() == 2 {
          execute_with_runtime(runtime, args[1], input, env)
        } else {
          []
        }
        let out = []
        let allow_pattern_array = args.length() == 1
        for pattern_value in patterns {
          let pattern_input = parse_regex_pattern_input(
            pattern_value, allow_pattern_array,
          )
          let flag_values = if args.length() == 2 {
            explicit_flag_values
          } else {
            [Value::string(pattern_input.inline_flags)]
          }
          for flag_value in flag_values {
            let flags = call_parse_regex_flags("test", flag_value)
            match input {
              String(s) =>
                out.push(
                  Value::boolean(
                    regex_has_match(runtime, s, pattern_input.pattern, flags),
                  ),
                )
              _ =>
                raise TypeError(
                  json_type_with_value(input) +
                  " cannot be matched, as it is not a string",
                )
            }
          }
        }
        Some(out)
      } else {
        raise UnknownFunction("test")
      }
    "scan" =>
      if args.length() == 1 || args.length() == 2 {
        let patterns = execute_with_runtime(runtime, args[0], input, env)
        let explicit_flag_values = if args.length() == 2 {
          execute_with_runtime(runtime, args[1], input, env)
        } else {
          []
        }
        let out = []
        let allow_pattern_array = args.length() == 1
        for pattern_value in patterns {
          let pattern_input = parse_regex_pattern_input(
            pattern_value, allow_pattern_array,
          )
          let flag_values = if args.length() == 2 {
            explicit_flag_values
          } else {
            [Value::string(pattern_input.inline_flags)]
          }
          for flag_value in flag_values {
            let flags = call_parse_regex_flags("scan", flag_value)
            match input {
              String(s) =>
                for
                  matched in regex_scan_values(
                    runtime,
                    s,
                    pattern_input.pattern,
                    flags,
                  ) {
                  out.push(matched)
                }
              _ =>
                raise TypeError(
                  json_type_with_value(input) +
                  " cannot be matched, as it is not a string",
                )
            }
          }
        }
        Some(out)
      } else {
        raise UnknownFunction("scan")
      }
    "match" =>
      if args.length() == 1 || args.length() == 2 {
        let patterns = execute_with_runtime(runtime, args[0], input, env)
        let explicit_flag_values = if args.length() == 2 {
          execute_with_runtime(runtime, args[1], input, env)
        } else {
          []
        }
        let out = []
        let allow_pattern_array = args.length() == 1
        for pattern_value in patterns {
          let pattern_input = parse_regex_pattern_input(
            pattern_value, allow_pattern_array,
          )
          let flag_values = if args.length() == 2 {
            explicit_flag_values
          } else {
            [Value::string(pattern_input.inline_flags)]
          }
          for flag_value in flag_values {
            let flags = call_parse_regex_flags("match", flag_value)
            match input {
              String(s) =>
                for
                  matched in regex_match_objects(
                    runtime,
                    s,
                    pattern_input.pattern,
                    flags,
                  ) {
                  out.push(matched)
                }
              _ =>
                raise TypeError(
                  json_type_with_value(input) +
                  " cannot be matched, as it is not a string",
                )
            }
          }
        }
        Some(out)
      } else {
        raise UnknownFunction("match")
      }
    "capture" =>
      if args.length() == 1 || args.length() == 2 {
        let patterns = execute_with_runtime(runtime, args[0], input, env)
        let explicit_flag_values = if args.length() == 2 {
          execute_with_runtime(runtime, args[1], input, env)
        } else {
          []
        }
        let out = []
        let allow_pattern_array = args.length() == 1
        for pattern_value in patterns {
          let pattern_input = parse_regex_pattern_input(
            pattern_value, allow_pattern_array,
          )
          let flag_values = if args.length() == 2 {
            explicit_flag_values
          } else {
            [Value::string(pattern_input.inline_flags)]
          }
          for flag_value in flag_values {
            let flags = call_parse_regex_flags("capture", flag_value)
            match input {
              String(s) =>
                for
                  matched in regex_capture_objects(
                    runtime,
                    s,
                    pattern_input.pattern,
                    flags,
                  ) {
                  out.push(matched)
                }
              _ =>
                raise TypeError(
                  json_type_with_value(input) +
                  " cannot be matched, as it is not a string",
                )
            }
          }
        }
        Some(out)
      } else {
        raise UnknownFunction("capture")
      }
    "sub" =>
      if args.length() == 2 || args.length() == 3 {
        let patterns = execute_with_runtime(runtime, args[0], input, env)
        let flag_values = if args.length() == 3 {
          execute_with_runtime(runtime, args[2], input, env)
        } else {
          [Value::null()]
        }
        let out = []
        for pattern_value in patterns {
          let pattern_input = parse_regex_pattern_input(pattern_value, false)
          for flag_value in flag_values {
            let flags = call_parse_regex_flags("sub", flag_value)
            let global = split_regex_flag_enabled(flags, 'g')
            match input {
              String(s) =>
                for
                  replaced in regex_substitute_values(
                    runtime,
                    s,
                    pattern_input.pattern,
                    args[1],
                    flags,
                    env,
                    global~,
                    "sub replacement must be a string",
                  ) {
                  out.push(Value::string(replaced))
                }
              _ =>
                raise TypeError(
                  json_type_with_value(input) +
                  " cannot be matched, as it is not a string",
                )
            }
          }
        }
        Some(out)
      } else {
        raise UnknownFunction("sub")
      }
    "gsub" =>
      if args.length() == 2 || args.length() == 3 {
        let patterns = execute_with_runtime(runtime, args[0], input, env)
        let flag_values = if args.length() == 3 {
          execute_with_runtime(runtime, args[2], input, env)
        } else {
          [Value::null()]
        }
        let out = []
        for pattern_value in patterns {
          let pattern_input = parse_regex_pattern_input(pattern_value, false)
          for flag_value in flag_values {
            let flags = call_parse_regex_flags_with_options(
              "gsub",
              flag_value,
              append_global=true,
            )
            let global = split_regex_flag_enabled(flags, 'g')
            match input {
              String(s) =>
                for
                  replaced in regex_substitute_values(
                    runtime,
                    s,
                    pattern_input.pattern,
                    args[1],
                    flags,
                    env,
                    global~,
                    "gsub replacement must be a string",
                  ) {
                  out.push(Value::string(replaced))
                }
              _ =>
                raise TypeError(
                  json_type_with_value(input) +
                  " cannot be matched, as it is not a string",
                )
            }
          }
        }
        Some(out)
      } else {
        raise UnknownFunction("gsub")
      }
    "index" =>
      if args.length() != 1 {
        raise UnknownFunction("index")
      } else {
        let needles = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for needle in needles {
          let indices = match input {
            String(haystack) =>
              match needle {
                String(pattern) => find_string_indices(haystack, pattern)
                _ => index_type_error(input, needle)
              }
            Array(haystack) => find_array_indices(haystack, needle)
            _ => index_type_error(input, needle)
          }
          if indices.length() == 0 {
            out.push(Value::null())
          } else {
            out.push(Value::number(indices[0].to_double()))
          }
        }
        Some(out)
      }
    "rindex" =>
      if args.length() != 1 {
        raise UnknownFunction("rindex")
      } else {
        let needles = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for needle in needles {
          let indices = match input {
            String(haystack) =>
              match needle {
                String(pattern) => find_string_indices(haystack, pattern)
                _ => index_type_error(input, needle)
              }
            Array(haystack) => find_array_indices(haystack, needle)
            _ => index_type_error(input, needle)
          }
          if indices.length() == 0 {
            out.push(Value::null())
          } else {
            out.push(Value::number(indices[indices.length() - 1].to_double()))
          }
        }
        Some(out)
      }
    "indices" =>
      if args.length() != 1 {
        raise UnknownFunction("indices")
      } else {
        let needles = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for needle in needles {
          let indices = match input {
            String(haystack) =>
              match needle {
                String(pattern) => find_string_indices(haystack, pattern)
                _ => index_type_error(input, needle)
              }
            Array(haystack) => find_array_indices(haystack, needle)
            _ => index_type_error(input, needle)
          }
          let arr = []
          for i in indices {
            arr.push(Value::number(i.to_double()))
          }
          out.push(Value::array(arr))
        }
        Some(out)
      }
    "_strindices" =>
      if args.length() != 1 {
        raise UnknownFunction("_strindices")
      } else {
        let needles = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for needle in needles {
          let haystack = match input {
            String(haystack) => haystack
            _ =>
              raise TypeError(
                json_type_with_value(input) +
                " cannot be searched, as it is not a string",
              )
          }
          let pattern = match needle {
            String(pattern) => pattern
            _ =>
              raise TypeError(json_type_with_value(needle) + " is not a string")
          }
          let arr = []
          for i in find_string_indices(haystack, pattern) {
            arr.push(Value::number(i.to_double()))
          }
          out.push(Value::array(arr))
        }
        Some(out)
      }
    _ => None
  }
}
