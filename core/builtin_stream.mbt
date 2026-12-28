///|
fn call_parse_limit_count(
  value : Value,
  negative_msg : String,
) -> Int32? raise EvalError {
  match value {
    Number(n, _) =>
      if n != n || n < 0.0 {
        raise TypeError(negative_msg)
      } else if n == 0.0 {
        Some(0)
      } else if n == @double.infinity || n > int32_max_double {
        None
      } else {
        Some(n.ceil().to_int())
      }
    _ => raise TypeError("count must be a number")
  }
}

///|
fn call_parse_skip_count(
  value : Value,
  negative_msg : String,
) -> Int32? raise EvalError {
  match value {
    Number(n, _) =>
      if n != n || n < 0.0 {
        raise TypeError(negative_msg)
      } else if n == @double.infinity || n > int32_max_double {
        None
      } else {
        Some(n.floor().to_int())
      }
    _ => raise TypeError("count must be a number")
  }
}

///|
fn call_parse_nth_index(value : Value) -> Int32? raise EvalError {
  match value {
    Number(n, _) =>
      if n != n || n == @double.neg_infinity || n < 0.0 {
        raise TypeError("nth doesn't support negative indices")
      } else if n == @double.infinity || n > int32_max_double {
        None
      } else {
        Some(n.floor().to_int())
      }
    _ => raise TypeError("nth index must be a number")
  }
}

///|
fn combinations_collect(
  input : Value,
  out : Array[Value],
) -> Unit raise EvalError {
  let len = jq_length_number(input)
  if len == 0.0 {
    out.push(Value::array([]))
    return
  }
  let first0 = jv_get_value(input, Value::number(0.0))
  let root_items = match input {
    Array(items) => items
    _ => abort("unreachable: non-empty combinations input must be an array")
  }
  let level_count = root_items.length()
  let first_choices = collection_values(first0)
  if first_choices.length() == 0 {
    return
  }
  let choice_sets : Array[Array[Value]] = [first_choices]
  let choice_indexes = [0]
  let prefix = [first_choices[0]]
  let mut level = 0
  let mut descending = true
  while level >= 0 {
    if descending {
      if level == level_count - 1 {
        out.push(Value::array(prefix.copy()))
        descending = false
      } else {
        let next_choices = collection_values(root_items[level + 1])
        if next_choices.length() == 0 {
          descending = false
        } else {
          level += 1
          choice_sets.push(next_choices)
          choice_indexes.push(0)
          prefix.push(next_choices[0])
        }
      }
    } else {
      let next_index = choice_indexes[level] + 1
      if next_index < choice_sets[level].length() {
        choice_indexes[level] = next_index
        prefix[level] = choice_sets[level][next_index]
        descending = true
      } else {
        choice_sets.pop() |> ignore
        choice_indexes.pop() |> ignore
        prefix.pop() |> ignore
        level -= 1
      }
    }
  }
}

///|
fn combinations_nullary(input : Value) -> Array[Value] raise EvalError {
  let out = []
  combinations_collect(input, out)
  out
}

///|
fn combinations_with_count(
  runtime : RuntimeContext,
  input : Value,
  count_filter : Filter,
  env : Map[String, Value],
) -> Array[Value] raise EvalError {
  let counts = execute_with_runtime(runtime, count_filter, input, env)
  let out = []
  for count_value in counts {
    let n = range_bound_number(count_value)
    let groups = []
    let mut current = 0.0
    while !(current >= n) {
      groups.push(input)
      current += 1.0
    }
    combinations_collect(Value::array(groups), out)
  }
  out
}

///|
fn truncate_stream_token(
  token : Value,
  selector : Value,
  max_depth : Int32,
) -> Value? raise EvalError {
  let first = jv_get_value(token, Value::number(0.0))
  let first_len = jq_length_value(first)
  let keep = json_compare_pair(">", first_len, selector, max_depth)
  match keep {
    JTrue => {
      let sliced = jv_get_value(
        first,
        slice_bounds_value(selector, Value::null()),
      )
      Some(setpath_on_input(token, [Value::number(0.0)], sliced))
    }
    _ => None
  }
}

///|
fn fromstream_tokens(tokens : Array[Value]) -> Array[Value] raise EvalError {
  let out = []
  let mut current = Value::null()
  let mut emit_next = false
  for token in tokens {
    if emit_next {
      current = Value::null()
      emit_next = false
    }
    let token_len = jq_length_value(token)
    if json_equal_checked(token_len, Value::number(2.0)) {
      let first = jv_get_value(token, Value::number(0.0))
      let first_len = jq_length_value(first)
      let next_emit = json_equal_checked(first_len, Value::number(0.0))
      let path_suffix = json_add_pair(Value::array([Value::string("x")]), first)
      let full_path = normalize_setpath_arg(path_suffix)
      let path = []
      for i in 1..<full_path.length() {
        path.push(full_path[i])
      }
      let value = jv_get_value(token, Value::number(1.0))
      current = setpath_on_input(current, path, value)
      emit_next = next_emit
    } else {
      let first = jv_get_value(token, Value::number(0.0))
      let first_len = jq_length_value(first)
      emit_next = json_equal_checked(first_len, Value::number(1.0))
    }
    if emit_next {
      out.push(current)
    }
  }
  out
}

///|
priv enum ToStreamWork {
  Visit(Value, Array[Value])
  Close(Array[Value])
}

///|
pub fn tostream(input : Value) -> Array[Value] {
  let out = []
  let stack : Array[ToStreamWork] = [ToStreamWork::Visit(input, [])]
  while stack.length() > 0 {
    match stack.pop().unwrap() {
      ToStreamWork::Close(path) => out.push(Value::array([Value::array(path)]))
      ToStreamWork::Visit(value, path) =>
        match value {
          Array(items) =>
            if items.length() == 0 {
              out.push(Value::array([Value::array(path), Value::array([])]))
            } else {
              let close_path = path.copy()
              close_path.push(Value::number((items.length() - 1).to_double()))
              stack.push(ToStreamWork::Close(close_path))
              for i = items.length() - 1; i >= 0; i = i - 1 {
                let child_path = path.copy()
                child_path.push(Value::number(i.to_double()))
                stack.push(ToStreamWork::Visit(items[i], child_path))
              }
            }
          Object(obj) => {
            let keys = obj.keys()
            if keys.length() == 0 {
              out.push(
                Value::array([Value::array(path), Value::object(Map([]))]),
              )
            } else {
              let close_path = path.copy()
              close_path.push(Value::string(keys[keys.length() - 1]))
              stack.push(ToStreamWork::Close(close_path))
              for i = keys.length() - 1; i >= 0; i = i - 1 {
                let child_path = path.copy()
                child_path.push(Value::string(keys[i]))
                match obj.get(keys[i]) {
                  Some(child) =>
                    stack.push(ToStreamWork::Visit(child, child_path))
                  None => ()
                }
              }
            }
          }
          _ => out.push(Value::array([Value::array(path), value]))
        }
    }
  }
  out
}

///|
fn[T] raise_error_value(value : Value) -> T raise EvalError {
  raise Thrown(value)
}

///|
fn any_with_short_circuit(
  runtime : RuntimeContext,
  source : Filter,
  cond : Filter,
  input : Value,
  env : Map[String, Value],
) -> Bool raise EvalError {
  any_stream_bool(runtime, source, cond, input, env)
}

///|
fn all_with_short_circuit(
  runtime : RuntimeContext,
  source : Filter,
  cond : Filter,
  input : Value,
  env : Map[String, Value],
) -> Bool raise EvalError {
  !all_stream_bool(runtime, source, cond, input, env)
}

///|
fn filter_has_truthy_output(
  runtime : RuntimeContext,
  filter : Filter,
  input : Value,
  env : Map[String, Value],
) -> Bool raise EvalError {
  let found = [false]
  ignore(
    eval_filter(runtime, filter, input, env, fn(value) {
      if is_truthy(value) {
        found[0] = true
        true
      } else {
        false
      }
    }),
  )
  found[0]
}

///|
priv enum LoopWork {
  WhileEvaluate(Value)
  WhileEmit(Value)
  UntilEvaluate(Value)
  UntilOutcome(Value, Bool)
}

///|
priv enum WalkWork {
  Visit(Value)
  ApplyArray(Int32)
  ApplyObject(Array[String])
}

///|
fn append_while_outputs(
  runtime : RuntimeContext,
  value : Value,
  cond : Filter,
  update : Filter,
  env : Map[String, Value],
  out : Array[Value],
) -> Unit raise EvalError {
  let emit : (Value) -> Bool raise EvalError = fn(value) {
    out.push(value)
    false
  }
  try ignore(eval_while(runtime, cond, update, value, env, emit)) catch {
    err => raise_with_prefix(out, err)
  } noraise {
    _ => ()
  }
}

///|
fn append_until_outputs(
  runtime : RuntimeContext,
  value : Value,
  cond : Filter,
  update : Filter,
  env : Map[String, Value],
  out : Array[Value],
) -> Unit raise EvalError {
  let emit : (Value) -> Bool raise EvalError = fn(value) {
    out.push(value)
    false
  }
  try ignore(eval_until(runtime, cond, update, value, env, emit)) catch {
    err => raise_with_prefix(out, err)
  } noraise {
    _ => ()
  }
}

///|
fn append_recurse_outputs(
  runtime : RuntimeContext,
  value : Value,
  next_filter : Filter,
  cond_filter : Filter?,
  env : Map[String, Value],
  out : Array[Value],
) -> Unit raise EvalError {
  let emit : (Value) -> Bool raise EvalError = fn(value) {
    out.push(value)
    false
  }
  try
    ignore(eval_recurse(runtime, next_filter, cond_filter, value, env, emit))
  catch {
    err => raise_with_prefix(out, err)
  } noraise {
    _ => ()
  }
}

///|
fn walk_transform(
  runtime : RuntimeContext,
  value : Value,
  transform : Filter,
  env : Map[String, Value],
) -> Array[Value] raise EvalError {
  let work : Array[WalkWork] = [Visit(value)]
  let results : Array[Array[Value]] = []
  while work.length() > 0 {
    match work.pop() {
      None => ()
      Some(Visit(current)) =>
        match current {
          Array(items) => {
            work.push(ApplyArray(items.length()))
            for i = items.length() - 1; i >= 0; i = i - 1 {
              work.push(Visit(items[i]))
            }
          }
          Object(obj) => {
            let entries = object_entries_in_order(obj)
            let keys = []
            let values = []
            for entry in entries {
              keys.push(entry.0)
              values.push(entry.1)
            }
            work.push(ApplyObject(keys))
            for i = values.length() - 1; i >= 0; i = i - 1 {
              work.push(Visit(values[i]))
            }
          }
          _ =>
            results.push(execute_with_runtime(runtime, transform, current, env))
        }
      Some(ApplyArray(length)) => {
        let child_results = []
        for _ in 0..<length {
          match results.pop() {
            Some(mapped) => child_results.push(mapped)
            None => ()
          }
        }
        let descended = []
        for i = length - 1; i >= 0; i = i - 1 {
          let mapped = child_results[i]
          for value in mapped {
            descended.push(value)
          }
        }
        results.push(
          execute_with_runtime(runtime, transform, Value::array(descended), env),
        )
      }
      Some(ApplyObject(keys)) => {
        let child_results = []
        for _ in 0..<keys.length() {
          match results.pop() {
            Some(mapped) => child_results.push(mapped)
            None => ()
          }
        }
        let builder = JsonObjectBuilder::new()
        for i in 0..<keys.length() {
          let mapped = child_results[keys.length() - i - 1]
          if mapped.length() > 0 {
            builder.set(keys[i], mapped[0])
          }
        }
        results.push(
          execute_with_runtime(runtime, transform, builder.build_value(), env),
        )
      }
    }
  }
  results[0]
}

///|
fn format_debug_line(runtime : RuntimeContext, value : Value) -> String {
  Value::array([Value::string("DEBUG:"), value]).to_json_string_with_options(
    runtime.host.debug_format,
  )
}

///|
fn jq_halt_exit_code(n : Double) -> Int32 {
  if !n.is_finite() || n <= 0.0 || n >= 2147483648.0 {
    0
  } else {
    n.to_int()
  }
}

///|
fn dispatch_stream_builtin(
  runtime : RuntimeContext,
  name : String,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
) -> Array[Value]? raise EvalError {
  match name {
    "debug" => {
      guard args.length() == 1 else { raise UnknownFunction(name) }
      let values = execute_with_runtime(runtime, args[0], input, env)
      for value in values {
        let line = format_debug_line(runtime, value)
        runtime.host.write_stderr(line + "\n")
      }
      Some([input])
    }
    "halt_error" => {
      guard args.length() == 1 else { raise UnknownFunction(name) }
      let codes = execute_with_runtime(runtime, args[0], input, env)
      match codes {
        [] => Some([])
        [Number(n, _), ..] => raise HaltSignal(jq_halt_exit_code(n), input, [])
        _ =>
          raise TypeError(
            json_type_with_value_preview(input) +
            " halt_error/1: number required",
          )
      }
    }
    "error" =>
      if args.length() == 0 {
        Some([raise_error_value(input)])
      } else if args.length() == 1 {
        let values = execute_with_runtime(runtime, args[0], input, env)
        if values.length() == 0 {
          Some([raise_error_value(input)])
        } else {
          Some([raise_error_value(values[0])])
        }
      } else {
        raise UnknownFunction("error")
      }
    "select" =>
      if args.length() != 1 {
        raise UnknownFunction("select")
      } else {
        let cond = args[0]
        let results = execute_with_runtime(runtime, cond, input, env)
        let out = []
        for v in results {
          if is_truthy(v) {
            out.push(input)
          }
        }
        Some(out)
      }
    "map" =>
      if args.length() != 1 {
        raise UnknownFunction("map")
      } else {
        match input {
          Array(a) => {
            let out = []
            let f = args[0]
            for v in a {
              for v2 in execute_with_runtime(runtime, f, v, env) {
                out.push(v2)
              }
            }
            Some([Value::array(out)])
          }
          Object(o) => {
            let out = []
            let f = args[0]
            for kv in object_entries_in_order(o) {
              for v2 in execute_with_runtime(runtime, f, kv.1, env) {
                out.push(v2)
              }
            }
            Some([Value::array(out)])
          }
          _ =>
            raise TypeError(
              "Cannot iterate over " + json_type_with_value(input),
            )
        }
      }
    "map_values" =>
      if args.length() != 1 {
        raise UnknownFunction("map_values")
      } else {
        match input {
          Object(o) => {
            let builder = JsonObjectBuilder::new()
            let f = args[0]
            for kv in object_entries_in_order(o) {
              let vals = execute_with_runtime(runtime, f, kv.1, env)
              if vals.length() > 0 {
                builder.set(kv.0, vals[0])
              }
            }
            Some([builder.build_value()])
          }
          Array(a) => {
            let out = []
            let f = args[0]
            for v in a {
              let vals = execute_with_runtime(runtime, f, v, env)
              if vals.length() > 0 {
                out.push(vals[0])
              }
            }
            Some([Value::array(out)])
          }
          _ =>
            raise TypeError(
              "Cannot iterate over " + json_type_with_value(input),
            )
        }
      }
    "first" =>
      if args.length() != 1 {
        raise UnknownFunction("first")
      } else {
        let values = execute_with_limit(runtime, args[0], input, env, 1)
        if values.length() == 0 {
          Some([])
        } else {
          Some([values[0]])
        }
      }
    "last" =>
      if args.length() != 1 {
        raise UnknownFunction("last")
      } else {
        let values = execute_with_runtime(runtime, args[0], input, env)
        if values.length() == 0 {
          Some([])
        } else {
          Some([values[values.length() - 1]])
        }
      }
    "nth" =>
      if args.length() == 1 {
        let keys = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for key in keys {
          out.push(nth_on_input(input, key))
        }
        Some(out)
      } else if args.length() == 2 {
        let out = []
        ignore(
          eval_nth(runtime, args, input, env, fn(value) {
            out.push(value)
            false
          }),
        )
        Some(out)
      } else {
        raise UnknownFunction("nth")
      }
    "limit" =>
      if args.length() != 2 {
        raise UnknownFunction("limit")
      } else {
        let counts = execute_with_runtime(runtime, args[0], input, env)
        let stream = args[1]
        let out = []
        for count_value in counts {
          match
            call_parse_limit_count(
              count_value, "limit doesn't support negative count",
            ) {
            Some(0) => ()
            Some(count) =>
              for v in execute_with_limit(runtime, stream, input, env, count) {
                out.push(v)
              }
            None =>
              for v in execute_with_runtime(runtime, stream, input, env) {
                out.push(v)
              }
          }
        }
        Some(out)
      }
    "skip" =>
      if args.length() != 2 {
        raise UnknownFunction("skip")
      } else {
        let counts = execute_with_runtime(runtime, args[0], input, env)
        let stream = args[1]
        let out = []
        for count_value in counts {
          match
            call_parse_skip_count(
              count_value, "skip doesn't support negative count",
            ) {
            Some(skip_count) => {
              let values = execute_with_runtime(runtime, stream, input, env)
              let start = if skip_count < values.length() {
                skip_count
              } else {
                values.length()
              }
              for i in start..<values.length() {
                out.push(values[i])
              }
            }
            None => ignore(execute_with_runtime(runtime, stream, input, env))
          }
        }
        Some(out)
      }
    "repeat" =>
      if args.length() != 1 {
        raise UnknownFunction("repeat")
      } else {
        let out = []
        let mut keep_going = true
        while keep_going {
          let produced = try
            execute_with_runtime(runtime, args[0], input, env)
          catch {
            err => raise_with_prefix(out, err)
          } noraise {
            values => values
          }
          if produced.length() == 0 {
            // jq's repeat(empty) never terminates; stop instead of hanging.
            keep_going = false
          } else {
            for v in produced {
              out.push(v)
            }
          }
        }
        Some(out)
      }
    "while" =>
      if args.length() != 2 {
        raise UnknownFunction("while")
      } else {
        let out = []
        append_while_outputs(runtime, input, args[0], args[1], env, out)
        Some(out)
      }
    "until" =>
      if args.length() != 2 {
        raise UnknownFunction("until")
      } else {
        let out = []
        append_until_outputs(runtime, input, args[0], args[1], env, out)
        Some(out)
      }
    "recurse" =>
      if args.length() > 2 {
        raise UnknownFunction("recurse")
      } else {
        let next_filter = if args.length() >= 1 {
          args[0]
        } else {
          Filter::iter_opt()
        }
        let cond_filter = if args.length() == 2 { Some(args[1]) } else { None }
        let out = []
        append_recurse_outputs(
          runtime, input, next_filter, cond_filter, env, out,
        )
        Some(out)
      }
    "walk" =>
      if args.length() != 1 {
        raise UnknownFunction("walk")
      } else {
        Some(walk_transform(runtime, input, args[0], env))
      }
    "any" =>
      if args.length() == 1 {
        let values = collection_values(input)
        let cond = args[0]
        let mut ok = false
        for v in values {
          for cond_out in execute_with_runtime(runtime, cond, v, env) {
            if is_truthy(cond_out) {
              ok = true
              break
            }
          }
          if ok {
            break
          }
        }
        Some([Value::boolean(ok)])
      } else if args.length() == 2 {
        Some([
          Value::boolean(
            any_with_short_circuit(runtime, args[0], args[1], input, env),
          ),
        ])
      } else {
        raise UnknownFunction("any")
      }
    "all" =>
      if args.length() == 1 {
        let values = collection_values(input)
        let cond = args[0]
        let mut ok = true
        for v in values {
          for cond_out in execute_with_runtime(runtime, cond, v, env) {
            if !is_truthy(cond_out) {
              ok = false
              break
            }
          }
          if !ok {
            break
          }
        }
        Some([Value::boolean(ok)])
      } else if args.length() == 2 {
        Some([
          Value::boolean(
            all_with_short_circuit(runtime, args[0], args[1], input, env),
          ),
        ])
      } else {
        raise UnknownFunction("all")
      }
    "add" =>
      if args.length() == 0 {
        raise UnknownFunction("add")
      } else {
        let mut acc = Value::null()
        let mut seen = false
        for arg in args {
          for value in execute_with_runtime(runtime, arg, input, env) {
            if !seen {
              acc = value
              seen = true
            } else {
              acc = json_add_pair(acc, value)
            }
          }
        }
        Some([acc])
      }
    "isempty" =>
      if args.length() != 1 {
        raise UnknownFunction("isempty")
      } else {
        let values = execute_with_limit(runtime, args[0], input, env, 1)
        Some([Value::boolean(values.length() == 0)])
      }
    "flatten" =>
      if args.length() != 1 {
        raise UnknownFunction("flatten")
      } else {
        let depths = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for depth in depths {
          out.push(flatten_with_depth(input, depth))
        }
        Some(out)
      }
    "with_entries" =>
      if args.length() != 1 {
        raise UnknownFunction("with_entries")
      } else {
        match to_entries_json(input) {
          Array(entries) => {
            let mapped = []
            for entry in entries {
              for
                mapped_entry in execute_with_runtime(
                  runtime,
                  args[0],
                  entry,
                  env,
                ) {
                mapped.push(mapped_entry)
              }
            }
            Some([from_entries_json(Value::array(mapped))])
          }
          _ => abort("unreachable")
        }
      }
    "combinations" =>
      if args.length() == 0 {
        Some(combinations_nullary(input))
      } else if args.length() == 1 {
        Some(combinations_with_count(runtime, input, args[0], env))
      } else {
        raise UnknownFunction("combinations")
      }
    "truncate_stream" =>
      if args.length() != 1 {
        raise UnknownFunction("truncate_stream")
      } else {
        let tokens = execute_with_runtime(runtime, args[0], Value::null(), env)
        let out = []
        for token in tokens {
          match
            truncate_stream_token(token, input, runtime.host.max_value_depth) {
            Some(next) => out.push(next)
            None => ()
          }
        }
        Some(out)
      }
    "fromstream" =>
      if args.length() != 1 {
        raise UnknownFunction("fromstream")
      } else {
        let tokens = execute_with_runtime(runtime, args[0], input, env)
        Some(fromstream_tokens(tokens))
      }
    _ => None
  }
}
