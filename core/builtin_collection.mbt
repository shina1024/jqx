///|
fn index_object_key(value : Value) -> String {
  match value {
    String(s) => s
    _ => value.to_json_string()
  }
}

///|
fn collection_iter_values(input : Value) -> Array[Value] raise EvalError {
  match input {
    Array(items) => items
    Object(obj) => {
      let out = []
      for kv in object_entries_in_order(obj) {
        out.push(kv.1)
      }
      out
    }
    _ => raise TypeError("Cannot iterate over " + json_type_with_value(input))
  }
}

///|
fn keyed_collection_values(
  runtime : RuntimeContext,
  input : Value,
  key_filter : Filter,
  env : Map[String, Value],
  type_error_message : String,
) -> Array[(Value, Value)] raise EvalError {
  match input {
    Array(a) => {
      let keyed = []
      for v in a {
        let key_values = execute_with_runtime(runtime, key_filter, v, env)
        keyed.push((Value::array(key_values), v))
      }
      keyed
    }
    Object(o) => {
      let mapped = []
      for kv in object_entries_in_order(o) {
        mapped.push(
          Value::array(execute_with_runtime(runtime, key_filter, kv.1, env)),
        )
      }
      raise TypeError(
        json_type_with_value_dump_trunc(input) +
        " and " +
        json_type_with_value_dump_trunc(Value::array(mapped)) +
        " " +
        type_error_message,
      )
    }
    _ =>
      raise TypeError(
        "Cannot iterate over " + json_type_with_value_dump_trunc(input),
      )
  }
}

///|
fn index_rows_by_filter(
  runtime : RuntimeContext,
  rows : Array[Value],
  key_filter : Filter,
  env : Map[String, Value],
) -> Value raise EvalError {
  let builder = JsonObjectBuilder::new()
  for row in rows {
    let keys = execute_with_runtime(runtime, key_filter, row, env)
    for key in keys {
      let object_key = index_object_key(key)
      builder.set(object_key, row)
    }
  }
  builder.build_value()
}

///|
fn join_index_lookup(index_value : Value, key : Value) -> Value raise EvalError {
  match index_value {
    Object(obj) =>
      match key {
        String(name) =>
          match obj.get(name) {
            Some(value) => value
            None => Value::null()
          }
        _ => index_type_error(index_value, key)
      }
    _ => index_type_error(index_value, key)
  }
}

///|
fn dispatch_collection_builtin(
  runtime : RuntimeContext,
  name : String,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
) -> Array[Value]? raise EvalError {
  match name {
    "__jqx_object_entry" =>
      if args.length() != 2 {
        raise UnknownFunction("__jqx_object_entry")
      } else {
        let out = []
        let key_filter = args[0]
        let value_filter = args[1]
        let entry_input = Value::object(Map([]))
        let emit_key : (Value) -> Bool raise EvalError = fn(
          key,
        ) raise EvalError {
          let emit_value : (Value) -> Bool raise EvalError = fn(
            value,
          ) raise EvalError {
            match key {
              String(name) =>
                out.push(Value::object_from_entries([(name, value)]))
              _ =>
                raise TypeError(
                  "Cannot use " +
                  json_type_with_value_dump_trunc(key) +
                  " as object key",
                )
            }
            false
          }
          ignore(
            eval_filter(runtime, value_filter, entry_input, env, emit_value),
          )
          false
        }
        try
          ignore(eval_filter(runtime, key_filter, entry_input, env, emit_key))
        catch {
          err => raise_with_prefix(out, err)
        } noraise {
          _ => ()
        }
        Some(out)
      }
    "contains" =>
      if args.length() != 1 {
        raise UnknownFunction("contains")
      } else {
        let target = args[0]
        let needles = execute_with_runtime(runtime, target, input, env)
        let out = []
        for needle in needles {
          out.push(
            Value::boolean(
              contains_checked(
                input,
                needle,
                max_depth=runtime.host.max_value_depth,
              ),
            ),
          )
        }
        Some(out)
      }
    "inside" =>
      if args.length() != 1 {
        raise UnknownFunction("inside")
      } else {
        let target = args[0]
        let haystacks = execute_with_runtime(runtime, target, input, env)
        let out = []
        for haystack in haystacks {
          out.push(
            Value::boolean(
              contains_checked(
                haystack,
                input,
                max_depth=runtime.host.max_value_depth,
              ),
            ),
          )
        }
        Some(out)
      }
    "has" =>
      if args.length() != 1 {
        raise UnknownFunction("has")
      } else {
        let key_filter = args[0]
        let keys = execute_with_runtime(runtime, key_filter, input, env)
        let out = []
        for key in keys {
          out.push(Value::boolean(has_key(input, key)))
        }
        Some(out)
      }
    "in" =>
      if args.length() != 1 {
        raise UnknownFunction("in")
      } else {
        let collection_filter = args[0]
        let collections = execute_with_runtime(
          runtime, collection_filter, input, env,
        )
        let out = []
        for collection in collections {
          out.push(Value::boolean(has_key(collection, input)))
        }
        Some(out)
      }
    "IN" =>
      if args.length() == 1 {
        let candidates = execute_with_runtime(runtime, args[0], input, env)
        let mut found = false
        for candidate in candidates {
          if json_equal_checked(
              candidate,
              input,
              max_depth=runtime.host.max_value_depth,
            ) {
            found = true
            break
          }
        }
        Some([Value::boolean(found)])
      } else if args.length() == 2 {
        let haystack = execute_with_runtime(runtime, args[0], input, env)
        let needles = execute_with_runtime(runtime, args[1], input, env)
        let mut found = false
        for needle in needles {
          for candidate in haystack {
            if json_equal_checked(
                candidate,
                needle,
                max_depth=runtime.host.max_value_depth,
              ) {
              found = true
              break
            }
          }
          if found {
            break
          }
        }
        Some([Value::boolean(found)])
      } else {
        raise UnknownFunction("IN")
      }
    "INDEX" =>
      if args.length() == 1 {
        let rows = collection_iter_values(input)
        Some([index_rows_by_filter(runtime, rows, args[0], env)])
      } else if args.length() != 2 {
        raise UnknownFunction("INDEX")
      } else {
        let values = execute_with_runtime(runtime, args[0], input, env)
        Some([index_rows_by_filter(runtime, values, args[1], env)])
      }
    "JOIN" =>
      if args.length() == 2 {
        let indices = execute_with_runtime(runtime, args[0], input, env)
        let rows = collection_iter_values(input)
        let key_filter = args[1]
        let out = []
        for index_value in indices {
          let joined = []
          for row in rows {
            let keys = execute_with_runtime(runtime, key_filter, row, env)
            for key in keys {
              let value = join_index_lookup(index_value, key)
              joined.push(Value::array([row, value]))
            }
          }
          out.push(Value::array(joined))
        }
        Some(out)
      } else if args.length() == 3 || args.length() == 4 {
        let indices = execute_with_runtime(runtime, args[0], input, env)
        let rows = execute_with_runtime(runtime, args[1], input, env)
        let key_filter = args[2]
        let join_filter = if args.length() == 4 { Some(args[3]) } else { None }
        let out = []
        for index_value in indices {
          for row in rows {
            let keys = execute_with_runtime(runtime, key_filter, row, env)
            for key in keys {
              let pair = Value::array([row, join_index_lookup(index_value, key)])
              match join_filter {
                Some(filter) =>
                  for value in execute_with_runtime(runtime, filter, pair, env) {
                    out.push(value)
                  }
                None => out.push(pair)
              }
            }
          }
        }
        Some(out)
      } else {
        raise UnknownFunction("JOIN")
      }
    "sort_by" =>
      if args.length() != 1 {
        raise UnknownFunction("sort_by")
      } else {
        let keyed = keyed_collection_values(
          runtime,
          input,
          args[0],
          env,
          "cannot be sorted, as they are not both arrays",
        )
        let sorted = sort_keyed_pairs(keyed)
        let out = []
        for kv in sorted {
          out.push(kv.1)
        }
        Some([Value::array(out)])
      }
    "group_by" =>
      if args.length() != 1 {
        raise UnknownFunction("group_by")
      } else {
        let keyed = keyed_collection_values(
          runtime,
          input,
          args[0],
          env,
          "cannot be sorted, as they are not both arrays",
        )
        let sorted = sort_keyed_pairs(keyed)
        let groups = []
        let mut current : Array[Value] = []
        let mut current_key = Value::null()
        let mut has_current = false
        for kv in sorted {
          if !has_current ||
            compare_json(
              current_key,
              kv.0,
              max_depth=runtime.host.max_value_depth,
            ) !=
            0 {
            if has_current {
              groups.push(Value::array(current))
            }
            current = []
            current_key = kv.0
            has_current = true
          }
          current.push(kv.1)
        }
        if has_current {
          groups.push(Value::array(current))
        }
        Some([Value::array(groups)])
      }
    "min_by" =>
      if args.length() != 1 {
        raise UnknownFunction("min_by")
      } else {
        let keyed = keyed_collection_values(
          runtime,
          input,
          args[0],
          env,
          "cannot be iterated over",
        )
        Some([minmax_by_keyed(keyed, choose_max=false)])
      }
    "max_by" =>
      if args.length() != 1 {
        raise UnknownFunction("max_by")
      } else {
        let keyed = keyed_collection_values(
          runtime,
          input,
          args[0],
          env,
          "cannot be iterated over",
        )
        Some([minmax_by_keyed(keyed, choose_max=true)])
      }
    "unique_by" =>
      if args.length() != 1 {
        raise UnknownFunction("unique_by")
      } else {
        let keyed = keyed_collection_values(
          runtime,
          input,
          args[0],
          env,
          "cannot be sorted, as they are not both arrays",
        )
        let sorted = sort_keyed_pairs(keyed)
        let out = []
        let mut prev_key = Value::null()
        let mut has_prev = false
        for kv in sorted {
          if !has_prev ||
            compare_json(prev_key, kv.0, max_depth=runtime.host.max_value_depth) !=
            0 {
            out.push(kv.1)
            prev_key = kv.0
            has_prev = true
          }
        }
        Some([Value::array(out)])
      }
    "bsearch" =>
      if args.length() != 1 {
        raise UnknownFunction("bsearch")
      } else {
        let needles = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for needle in needles {
          match input {
            Array(a) =>
              out.push(Value::number(bsearch_json_array(a, needle).to_double()))
            _ =>
              raise TypeError(
                json_type_with_value(input) + " cannot be searched from",
              )
          }
        }
        Some(out)
      }
    _ => None
  }
}
