///|
/// Streaming, budget-bounded evaluation for prefix consumers (`limit`, `first`,
/// `nth`, `isempty`, `any`, `all`, `recurse`).
///
/// `execute_with_runtime` materializes every generator into an `Array[Value]`.
/// The helpers here instead push values into an `emit` callback and stop as
/// soon as it returns `true`, so an unbounded generator can feed a bounded
/// consumer without allocating the whole stream.

///|
fn flatten_prefix_pipe(filter : Filter) -> Array[Filter] {
  let out = []
  let stack = [filter]
  while stack.length() > 0 {
    match stack.pop() {
      Some(Pipe(left, right)) => {
        stack.push(right)
        stack.push(left)
      }
      Some(Identity) => ()
      Some(other) => out.push(other)
      None => ()
    }
  }
  out
}

///|
fn execute_prefix_with_runtime(
  runtime : RuntimeContext,
  filter : Filter,
  input : Value,
  env : Map[String, Value],
  max_count : Int32,
) -> Array[Value] raise EvalError {
  if max_count <= 0 {
    return []
  }
  let out = []
  let emit : (Value) -> Bool raise EvalError = fn(value) {
    if out.length() >= max_count {
      return true
    }
    out.push(value)
    out.length() >= max_count
  }
  try ignore(eval_prefix_filter(runtime, filter, input, env, emit)) catch {
    err => raise_with_prefix(out, err)
  } noraise {
    _ => ()
  }
  out
}

///|
fn execute_forward(
  runtime : RuntimeContext,
  filter : Filter,
  input : Value,
  env : Map[String, Value],
  on_value : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let outcome : Result[Array[Value], EvalError] = try
    Ok(execute_with_runtime_full(runtime, filter, input, env))
  catch {
    err => Err(err)
  } noraise {
    ok => ok
  }
  match outcome {
    Ok(values) => {
      for value in values {
        if on_value(value) {
          return true
        }
      }
      false
    }
    Err(err) => {
      for value in eval_error_prefix(err) {
        if on_value(value) {
          return true
        }
      }
      raise eval_error_without_prefix(err)
    }
  }
}

///|
fn emit_downstream_guarded(
  next : (Value) -> Bool raise EvalError,
  downstream_error : Array[EvalError?],
  value : Value,
) -> Bool {
  let outcome : Result[Bool, EvalError] = try Ok(next(value)) catch {
    err => Err(err)
  } noraise {
    result => result
  }
  match outcome {
    Ok(stopped) => stopped
    Err(err) => {
      downstream_error[0] = Some(err)
      true
    }
  }
}

///|
fn eval_prefix_filter(
  runtime : RuntimeContext,
  filter : Filter,
  input : Value,
  env : Map[String, Value],
  emit : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  match filter {
    Pipe(_, _) => {
      let stages = flatten_prefix_pipe(filter)
      if stages.length() == 0 {
        return emit(input)
      }
      eval_prefix_stages(runtime, stages, 0, input, env, emit)
    }
    _ => eval_prefix_stages(runtime, [filter], 0, input, env, emit)
  }
}

///|
fn prefix_builtin_is_overridden(
  runtime : RuntimeContext,
  name : String,
) -> Bool {
  find_runtime_filter_closure(runtime.current_filter_closures, name) is Some(_) ||
  find_runtime_definition(runtime.current_definitions, name, 0) is Some(_)
}

///|
fn prefix_call_is_overridden(
  runtime : RuntimeContext,
  name : String,
  arity : Int32,
) -> Bool {
  (
    arity == 0 &&
    find_runtime_filter_closure(runtime.current_filter_closures, name)
    is Some(_)
  ) ||
  find_runtime_definition(runtime.current_definitions, name, arity) is Some(_)
}

///|
fn eval_prefix_stages(
  runtime : RuntimeContext,
  stages : Array[Filter],
  at : Int32,
  input : Value,
  env : Map[String, Value],
  emit : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  if at >= stages.length() {
    return emit(input)
  }
  let stage = stages[at]
  fn next(value : Value) -> Bool raise EvalError {
    eval_prefix_stages(runtime, stages, at + 1, value, env, emit)
  }
  match stage {
    Identity => next(input)
    Empty => false
    Literal(value) => next(value)
    Pipe(_, _) => {
      let combined = flatten_prefix_pipe(stage)
      for i in (at + 1)..<stages.length() {
        combined.push(stages[i])
      }
      eval_prefix_stages(runtime, combined, 0, input, env, emit)
    }
    Comma(left, right) => {
      if eval_prefix_filter(runtime, left, input, env, next) {
        return true
      }
      eval_prefix_filter(runtime, right, input, env, next)
    }
    Iter =>
      match input {
        Array(items) => {
          for item in items {
            if next(item) {
              return true
            }
          }
          false
        }
        Object(obj) => {
          for key in obj.key_order {
            match obj.get(key) {
              Some(value) => if next(value) { return true }
              None => ()
            }
          }
          false
        }
        _ =>
          prefix_continue_executed(runtime, stage, input, env, stages, at, emit)
      }
    IterOpt =>
      match input {
        Array(items) => {
          for item in items {
            if next(item) {
              return true
            }
          }
          false
        }
        Object(obj) => {
          for key in obj.key_order {
            match obj.get(key) {
              Some(value) => if next(value) { return true }
              None => ()
            }
          }
          false
        }
        _ => false
      }
    Recurse => {
      let stack = [input]
      while stack.length() > 0 {
        let value = stack.pop().unwrap()
        if next(value) {
          return true
        }
        match value {
          Array(items) =>
            for i = items.length() - 1; i >= 0; i = i - 1 {
              stack.push(items[i])
            }
          Object(obj) =>
            for i = obj.key_order.length() - 1; i >= 0; i = i - 1 {
              match obj.get(obj.key_order[i]) {
                Some(child) => stack.push(child)
                None => ()
              }
            }
          _ => ()
        }
      }
      false
    }
    As(value, name, body) =>
      eval_prefix_filter(runtime, value, input, env, fn(bound) raise EvalError {
        let previous = env_bind_temp(env, name, bound)
        defer env_restore_temp(env, name, previous)
        eval_prefix_filter(runtime, body, input, env, next)
      })
    Label(name, body) => {
      let downstream_error : Array[EvalError?] = [None]
      let emit_guarded : (Value) -> Bool raise EvalError = fn(value) {
        emit_downstream_guarded(next, downstream_error, value)
      }
      let stopped = try
        eval_prefix_filter(runtime, body, input, env, emit_guarded)
      catch {
        err =>
          match err {
            BreakSignal(target, values) =>
              if target == name {
                let mut stop = false
                for value in values {
                  if emit_guarded(value) {
                    stop = true
                    break
                  }
                }
                stop
              } else {
                raise BreakSignal(target, values)
              }
            _ => raise err
          }
      } noraise {
        stopped => stopped
      }
      match downstream_error[0] {
        Some(err) => raise err
        None => stopped
      }
    }
    Try(inner) => {
      let downstream_error : Array[EvalError?] = [None]
      let emit_guarded : (Value) -> Bool raise EvalError = fn(value) {
        emit_downstream_guarded(next, downstream_error, value)
      }
      let stopped = try
        eval_prefix_filter(runtime, inner, input, env, emit_guarded)
      catch {
        err =>
          match err {
            BreakSignal(name, values) => raise BreakSignal(name, values)
            HaltSignal(code, message, values) =>
              raise HaltSignal(code, message, values)
            Partial(values, _, _) => {
              let mut stop = false
              for value in values {
                if emit_guarded(value) {
                  stop = true
                  break
                }
              }
              stop
            }
            _ => false
          }
      } noraise {
        stopped => stopped
      }
      match downstream_error[0] {
        Some(err) => raise err
        None => stopped
      }
    }
    TryCatch(inner, handler) => {
      let downstream_error : Array[EvalError?] = [None]
      let emit_guarded : (Value) -> Bool raise EvalError = fn(value) {
        emit_downstream_guarded(next, downstream_error, value)
      }
      let stopped = try
        eval_prefix_filter(runtime, inner, input, env, emit_guarded)
      catch {
        err =>
          match err {
            BreakSignal(name, values) => raise BreakSignal(name, values)
            HaltSignal(code, message, values) =>
              raise HaltSignal(code, message, values)
            _ => {
              let mut stop = false
              for value in eval_error_prefix(err) {
                if emit_guarded(value) {
                  stop = true
                  break
                }
              }
              if stop {
                true
              } else {
                eval_prefix_filter(
                  runtime,
                  handler,
                  eval_error_to_catch_input(err),
                  env,
                  emit_guarded,
                )
              }
            }
          }
      } noraise {
        stopped => stopped
      }
      match downstream_error[0] {
        Some(err) => raise err
        None => stopped
      }
    }
    Reduce(source, name, init, update) => {
      let accs = [execute_with_runtime(runtime, init, input, env)]
      ignore(
        eval_prefix_filter(runtime, source, input, env, fn(
          item,
        ) raise EvalError {
          accs[0] = eval_reduce_step(runtime, update, accs[0], env, name, item)
          false
        }),
      )
      for acc in accs[0] {
        if next(acc) {
          return true
        }
      }
      false
    }
    Foreach(source, name, init, update, extract) => {
      let seeds = execute_with_runtime(runtime, init, input, env)
      for seed in seeds {
        let states = [[seed]]
        let stopped = eval_prefix_filter(runtime, source, input, env, fn(
          item,
        ) raise EvalError {
          let next_states = eval_foreach_step(
            runtime,
            update,
            states[0],
            env,
            name,
            item,
          )
          states[0] = next_states
          for state in next_states {
            if execute_forward(runtime, extract, state, env, next) {
              return true
            }
          }
          false
        })
        if stopped {
          return true
        }
      }
      false
    }
    IfElse(cond, then_branch, else_branch) =>
      eval_prefix_filter(runtime, cond, input, env, fn(
        cond_value,
      ) raise EvalError {
        if is_truthy(cond_value) {
          eval_prefix_filter(runtime, then_branch, input, env, next)
        } else {
          eval_prefix_filter(runtime, else_branch, input, env, next)
        }
      })
    Fallback(left, right) => {
      let seen_truthy = [false]
      let stopped = eval_prefix_filter(runtime, left, input, env, fn(
        value,
      ) raise EvalError {
        if is_truthy(value) {
          seen_truthy[0] = true
          next(value)
        } else {
          false
        }
      })
      if stopped {
        return true
      }
      if seen_truthy[0] {
        return false
      }
      eval_prefix_filter(runtime, right, input, env, next)
    }
    Not(inner) =>
      eval_prefix_filter(runtime, inner, input, env, fn(value) raise EvalError {
        next(Value::boolean(!is_truthy(value)))
      })
    And(left, right) =>
      eval_prefix_filter(runtime, left, input, env, fn(
        left_value,
      ) raise EvalError {
        if is_truthy(left_value) {
          eval_prefix_filter(runtime, right, input, env, fn(
            right_value,
          ) raise EvalError {
            next(Value::boolean(is_truthy(right_value)))
          })
        } else {
          next(Value::boolean(false))
        }
      })
    Or(left, right) =>
      eval_prefix_filter(runtime, left, input, env, fn(
        left_value,
      ) raise EvalError {
        if is_truthy(left_value) {
          next(Value::boolean(true))
        } else {
          eval_prefix_filter(runtime, right, input, env, fn(
            right_value,
          ) raise EvalError {
            next(Value::boolean(is_truthy(right_value)))
          })
        }
      })
    Eq(left, right) =>
      eval_prefix_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        Value::boolean(
          json_equal_checked(a, b, max_depth=runtime.host.max_value_depth),
        )
      })
    Neq(left, right) =>
      eval_prefix_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        Value::boolean(
          !json_equal_checked(a, b, max_depth=runtime.host.max_value_depth),
        )
      })
    Lt(left, right) =>
      eval_prefix_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_compare_pair("<", a, b, runtime.host.max_value_depth)
      })
    Lte(left, right) =>
      eval_prefix_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_compare_pair("<=", a, b, runtime.host.max_value_depth)
      })
    Gt(left, right) =>
      eval_prefix_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_compare_pair(">", a, b, runtime.host.max_value_depth)
      })
    Gte(left, right) =>
      eval_prefix_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_compare_pair(">=", a, b, runtime.host.max_value_depth)
      })
    Add(left, right) =>
      eval_prefix_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_add_pair(a, b)
      })
    Sub(left, right) =>
      eval_prefix_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_arith_pair(runtime, "-", a, b)
      })
    Mul(left, right) =>
      eval_prefix_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_arith_pair(runtime, "*", a, b)
      })
    Div(left, right) =>
      eval_prefix_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_arith_pair(runtime, "/", a, b)
      })
    Mod(left, right) =>
      eval_prefix_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_arith_pair(runtime, "%", a, b)
      })
    Scope(defs, body) => {
      let previous_definitions = runtime.current_definitions
      let lowered_definitions = lower_scope_definitions_with_runtime(
        runtime, defs,
      )
      runtime.current_definitions = append_runtime_definitions(
        runtime.current_definitions,
        lowered_definitions,
        env,
      )
      defer {
        runtime.current_definitions = previous_definitions
      }
      eval_prefix_filter(runtime, body, input, env, next)
    }
    Builtin(name) =>
      if prefix_builtin_is_overridden(runtime, name) {
        prefix_continue_executed(runtime, stage, input, env, stages, at, emit)
      } else if name == "recurse" {
        eval_prefix_recurse(runtime, Filter::iter_opt(), None, input, env, next)
      } else if name == "input" {
        eval_prefix_input(runtime, next)
      } else if name == "inputs" {
        eval_prefix_inputs(runtime, next)
      } else {
        prefix_continue_executed(runtime, stage, input, env, stages, at, emit)
      }
    Call(name, args) =>
      if prefix_call_is_overridden(runtime, name, args.length()) {
        prefix_continue_executed(runtime, stage, input, env, stages, at, emit)
      } else {
        match name {
          "input" if args.length() == 0 => eval_prefix_input(runtime, next)
          "inputs" if args.length() == 0 => eval_prefix_inputs(runtime, next)
          "range" if args.length() >= 1 && args.length() <= 3 =>
            eval_prefix_range(runtime, args, input, env, next)
          "repeat" if args.length() == 1 =>
            eval_prefix_repeat(runtime, args[0], input, env, next)
          "while" if args.length() == 2 =>
            eval_prefix_while(runtime, args[0], args[1], input, env, next)
          "until" if args.length() == 2 =>
            eval_prefix_until(runtime, args[0], args[1], input, env, next)
          "recurse" if args.length() <= 2 => {
            let next_filter = if args.length() >= 1 {
              args[0]
            } else {
              Filter::iter_opt()
            }
            let cond_filter = if args.length() == 2 {
              Some(args[1])
            } else {
              None
            }
            eval_prefix_recurse(
              runtime, next_filter, cond_filter, input, env, next,
            )
          }
          "first" if args.length() == 1 =>
            eval_prefix_bounded_stream(
              runtime,
              args[0],
              input,
              env,
              Some(1),
              next,
            )
          "limit" if args.length() == 2 =>
            eval_prefix_limit(runtime, args, input, env, next)
          "nth" if args.length() == 2 =>
            eval_prefix_nth(runtime, args, input, env, next)
          "isempty" if args.length() == 1 => {
            let seen = [false]
            ignore(
              eval_prefix_filter(runtime, args[0], input, env, fn(_) {
                seen[0] = true
                true
              }),
            )
            next(Value::boolean(!seen[0]))
          }
          "any" if args.length() == 2 => {
            let found = any_stream_bool(runtime, args[0], args[1], input, env)
            next(Value::boolean(found))
          }
          "all" if args.length() == 2 => {
            let failed = all_stream_bool(runtime, args[0], args[1], input, env)
            next(Value::boolean(!failed))
          }
          _ =>
            prefix_continue_executed(
              runtime, stage, input, env, stages, at, emit,
            )
        }
      }
    _ => prefix_continue_executed(runtime, stage, input, env, stages, at, emit)
  }
}

///|
/// Evaluates binary operators in jq's order: the right operand is the outer
/// generator and the left operand is re-evaluated for each right output.
/// Evaluating both operands lazily keeps pulled `input`/`inputs` values from
/// being materialized before the combination runs.
fn eval_prefix_binary_op(
  runtime : RuntimeContext,
  left : Filter,
  right : Filter,
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
  combine : (Value, Value) -> Value raise EvalError,
) -> Bool raise EvalError {
  eval_prefix_filter(runtime, right, input, env, fn(
    right_value,
  ) raise EvalError {
    eval_prefix_filter(runtime, left, input, env, fn(
      left_value,
    ) raise EvalError {
      next(combine(left_value, right_value))
    })
  })
}

///|
fn eval_prefix_input(
  runtime : RuntimeContext,
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  match runtime.input_next {
    Some(read) =>
      match read() {
        Some(value) => next(value)
        None => raise TypeError("break")
      }
    None => raise TypeError("break")
  }
}

///|
fn eval_prefix_inputs(
  runtime : RuntimeContext,
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  match runtime.input_next {
    Some(read) => {
      while true {
        match read() {
          Some(value) => if next(value) { return true }
          None => return false
        }
      }
      false
    }
    None => false
  }
}

///|
fn prefix_continue_executed(
  runtime : RuntimeContext,
  filter : Filter,
  input : Value,
  env : Map[String, Value],
  stages : Array[Filter],
  at : Int32,
  emit : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  execute_forward(runtime, filter, input, env, fn(value) raise EvalError {
    eval_prefix_stages(runtime, stages, at + 1, value, env, emit)
  })
}

///|
fn eval_prefix_bounded_stream(
  runtime : RuntimeContext,
  stream : Filter,
  input : Value,
  env : Map[String, Value],
  max_count : Int32?,
  on_emit : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let count = [0]
  let outer_stopped = [false]
  ignore(
    eval_prefix_filter(runtime, stream, input, env, fn(value) raise EvalError {
      match max_count {
        Some(limit) => if count[0] >= limit { return true }
        None => ()
      }
      count[0] += 1
      if on_emit(value) {
        outer_stopped[0] = true
        return true
      }
      match max_count {
        Some(limit) => count[0] >= limit
        None => false
      }
    }),
  )
  outer_stopped[0]
}

///|
fn eval_prefix_limit(
  runtime : RuntimeContext,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let counts = execute_with_runtime(runtime, args[0], input, env)
  for count_value in counts {
    match
      call_parse_non_negative_count(
        count_value, "limit doesn't support negative count",
      ) {
      Some(0) => ()
      Some(count) =>
        if eval_prefix_bounded_stream(
            runtime,
            args[1],
            input,
            env,
            Some(count),
            next,
          ) {
          return true
        }
      None =>
        if eval_prefix_filter(runtime, args[1], input, env, next) {
          return true
        }
    }
  }
  false
}

///|
fn eval_prefix_nth(
  runtime : RuntimeContext,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let indexes = execute_with_runtime(runtime, args[0], input, env)
  for index_value in indexes {
    match call_parse_nth_index(index_value) {
      Some(index) => {
        let count = [0]
        let outer_stopped = [false]
        ignore(
          eval_prefix_filter(runtime, args[1], input, env, fn(
            value,
          ) raise EvalError {
            let at = count[0]
            count[0] += 1
            if at == index {
              if next(value) {
                outer_stopped[0] = true
              }
              return true
            }
            at > index
          }),
        )
        if outer_stopped[0] {
          return true
        }
      }
      None => ()
    }
  }
  false
}

///|
fn eval_prefix_repeat(
  runtime : RuntimeContext,
  exp : Filter,
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let stopped = [false]
  let mut keep_going = true
  while keep_going && !stopped[0] {
    let produced_any = [false]
    let inner_stopped = eval_prefix_filter(runtime, exp, input, env, fn(
      value,
    ) raise EvalError {
      produced_any[0] = true
      if next(value) {
        stopped[0] = true
        true
      } else {
        false
      }
    })
    if inner_stopped {
      stopped[0] = true
    }
    if !produced_any[0] {
      // jq's repeat(empty) never terminates; stop instead of hanging.
      keep_going = false
    }
  }
  stopped[0]
}

///|
fn eval_prefix_range(
  runtime : RuntimeContext,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let starts = if args.length() == 1 {
    [Value::number(0.0)]
  } else {
    execute_with_runtime(runtime, args[0], input, env)
  }
  let ends = if args.length() == 1 {
    execute_with_runtime(runtime, args[0], input, env)
  } else {
    execute_with_runtime(runtime, args[1], input, env)
  }
  let steps = if args.length() >= 3 {
    execute_with_runtime(runtime, args[2], input, env)
  } else {
    [Value::number(1.0)]
  }
  for start_value in starts {
    for end_value in ends {
      for step_value in steps {
        if args.length() == 3 {
          let zero = Value::number(0.0)
          let ascending = range_less_than(zero, step_value)
          let descending = range_less_than(step_value, zero)
          if !ascending && !descending {
            continue
          }
          let mut current = start_value
          while (if ascending {
                  range_less_than(current, end_value)
                } else {
                  range_less_than(end_value, current)
                }) {
            if next(current) {
              return true
            }
            current = json_add_pair(current, step_value)
          }
        } else {
          let start = range_bound_number(start_value)
          let end = range_bound_number(end_value)
          let mut current = start
          while current < end {
            if next(json_number_value(current)) {
              return true
            }
            current += 1.0
          }
        }
      }
    }
  }
  false
}

///|
fn eval_prefix_while(
  runtime : RuntimeContext,
  cond : Filter,
  update : Filter,
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let stack = [WhileEvaluate(input)]
  while stack.length() > 0 {
    match stack.pop().unwrap() {
      WhileEvaluate(current) => {
        let cond_outputs = execute_with_runtime(runtime, cond, current, env)
        for i = cond_outputs.length() - 1; i >= 0; i = i - 1 {
          if is_truthy(cond_outputs[i]) {
            stack.push(WhileEmit(current))
          }
        }
      }
      WhileEmit(current) => {
        if next(current) {
          return true
        }
        let next_values = execute_with_runtime(runtime, update, current, env)
        for i = next_values.length() - 1; i >= 0; i = i - 1 {
          stack.push(WhileEvaluate(next_values[i]))
        }
      }
      _ => ()
    }
  }
  false
}

///|
fn eval_prefix_until(
  runtime : RuntimeContext,
  cond : Filter,
  update : Filter,
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let stack = [UntilEvaluate(input)]
  while stack.length() > 0 {
    match stack.pop().unwrap() {
      UntilEvaluate(current) => {
        let cond_outputs = execute_with_runtime(runtime, cond, current, env)
        for i = cond_outputs.length() - 1; i >= 0; i = i - 1 {
          stack.push(UntilOutcome(current, is_truthy(cond_outputs[i])))
        }
      }
      UntilOutcome(current, true) => if next(current) { return true }
      UntilOutcome(current, false) => {
        let next_values = execute_with_runtime(runtime, update, current, env)
        for i = next_values.length() - 1; i >= 0; i = i - 1 {
          stack.push(UntilEvaluate(next_values[i]))
        }
      }
      _ => ()
    }
  }
  false
}

///|
fn eval_prefix_recurse(
  runtime : RuntimeContext,
  next_filter : Filter,
  cond_filter : Filter?,
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  eval_prefix_recurse_visit(runtime, next_filter, cond_filter, env, next, input)
}

///|
fn eval_prefix_recurse_visit(
  runtime : RuntimeContext,
  next_filter : Filter,
  cond_filter : Filter?,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
  value : Value,
) -> Bool raise EvalError {
  if next(value) {
    return true
  }
  eval_prefix_filter(runtime, next_filter, value, env, fn(
    candidate,
  ) raise EvalError {
    let should_descend = match cond_filter {
      None => true
      Some(cond) => filter_has_truthy_output(runtime, cond, candidate, env)
    }
    if should_descend {
      eval_prefix_recurse_visit(
        runtime, next_filter, cond_filter, env, next, candidate,
      )
    } else {
      false
    }
  })
}

///|
fn eval_reduce_step(
  runtime : RuntimeContext,
  update : Filter,
  accs : Array[Value],
  env : Map[String, Value],
  name : String,
  item : Value,
) -> Array[Value] raise EvalError {
  let previous = env_bind_temp(env, name, item)
  defer env_restore_temp(env, name, previous)
  let next_accs = []
  for acc in accs {
    ignore(
      execute_forward(runtime, update, acc, env, fn(value) {
        next_accs.push(value)
        false
      }),
    )
  }
  next_accs
}

///|
fn eval_foreach_step(
  runtime : RuntimeContext,
  update : Filter,
  states : Array[Value],
  env : Map[String, Value],
  name : String,
  item : Value,
) -> Array[Value] raise EvalError {
  let previous = env_bind_temp(env, name, item)
  defer env_restore_temp(env, name, previous)
  let next_states = []
  for state in states {
    ignore(
      execute_forward(runtime, update, state, env, fn(value) {
        next_states.push(value)
        false
      }),
    )
  }
  next_states
}

///|
fn any_stream_bool(
  runtime : RuntimeContext,
  source : Filter,
  cond : Filter,
  input : Value,
  env : Map[String, Value],
) -> Bool raise EvalError {
  let found = [false]
  ignore(
    eval_prefix_filter(runtime, source, input, env, fn(value) raise EvalError {
      ignore(
        eval_prefix_filter(runtime, cond, value, env, fn(cond_value) {
          if is_truthy(cond_value) {
            found[0] = true
            true
          } else {
            false
          }
        }),
      )
      found[0]
    }),
  )
  found[0]
}

///|
fn all_stream_bool(
  runtime : RuntimeContext,
  source : Filter,
  cond : Filter,
  input : Value,
  env : Map[String, Value],
) -> Bool raise EvalError {
  let failed = [false]
  ignore(
    eval_prefix_filter(runtime, source, input, env, fn(value) raise EvalError {
      ignore(
        eval_prefix_filter(runtime, cond, value, env, fn(cond_value) {
          if !is_truthy(cond_value) {
            failed[0] = true
            true
          } else {
            false
          }
        }),
      )
      failed[0]
    }),
  )
  failed[0]
}
