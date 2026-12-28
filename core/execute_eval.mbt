///|
/// The single push-sink filter evaluator.
///
/// Every filter pushes values into an `emit` callback and stops as soon as it
/// returns `true`. Materializing entry points such as `execute_with_runtime`
/// only collect that stream, while consumers like `limit`, `first`, `nth`,
/// `isempty`, `any`, `all`, and `recurse` can stop an unbounded generator
/// without allocating the whole stream.

///|
fn flatten_pipe(filter : Filter) -> Array[Filter] {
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
/// Whether `filter` produces at most one output for each input. Tail calls are
/// only trampolined when the call site itself is reached at most once, so an
/// enclosing generator can never be abandoned by the loop.
fn filter_is_single(filter : Filter) -> Bool {
  match filter {
    Identity
    | Field(_)
    | FieldOpt(_)
    | Index(_)
    | IndexOpt(_)
    | Slice(_, _)
    | SliceOpt(_, _)
    | Literal(_)
    | Var(_)
    | Array(_)
    | Empty => true
    Object(items) => {
      for kv in items {
        if !filter_is_single(kv.1) {
          return false
        }
      }
      true
    }
    Recurse | Iter | IterOpt | Break(_) | Comma(_, _) | Reduce(_, _, _, _) =>
      false
    Foreach(_, _, _, _, _) | TryCatch(_, _) | TryCatchNoBreak(_, _) => false
    Pipe(left, right) => filter_is_single(left) && filter_is_single(right)
    Scope(_, body) => filter_is_single(body)
    As(value, _, body) => filter_is_single(value) && filter_is_single(body)
    IfElse(cond, then_branch, else_branch) =>
      filter_is_single(cond) &&
      filter_is_single(then_branch) &&
      filter_is_single(else_branch)
    Fallback(left, right) => filter_is_single(left) && filter_is_single(right)
    Not(inner) | Try(inner) | Label(_, inner) => filter_is_single(inner)
    And(left, right)
    | Or(left, right)
    | Eq(left, right)
    | Neq(left, right)
    | Lt(left, right)
    | Lte(left, right)
    | Gt(left, right)
    | Gte(left, right)
    | Add(left, right)
    | Sub(left, right)
    | Mul(left, right)
    | Div(left, right)
    | Mod(left, right) => filter_is_single(left) && filter_is_single(right)
    Builtin(_) | Call(_, _) => false
  }
}

///|
fn eval_emit_all(
  values : Array[Value],
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  for value in values {
    if next(value) {
      return true
    }
  }
  false
}

///|
fn execute_with_limit(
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
  try ignore(eval_filter(runtime, filter, input, env, emit)) catch {
    err => raise_with_prefix(out, err)
  } noraise {
    _ => ()
  }
  out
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
fn eval_try_catch_fallback(
  runtime : RuntimeContext,
  handler : Filter,
  err : EvalError,
  catch_input : Value,
  env : Map[String, Value],
  emit_guarded : (Value) -> Bool raise EvalError,
  tail : Bool,
  once : Bool,
) -> Bool raise EvalError {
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
    eval_filter(runtime, handler, catch_input, env, emit_guarded, tail~, once~)
  }
}

///|
fn eval_try_catch_stage(
  runtime : RuntimeContext,
  inner : Filter,
  handler : Filter,
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
  tail : Bool,
  once : Bool,
  propagate_break : Bool,
) -> Bool raise EvalError {
  let downstream_error : Array[EvalError?] = [None]
  let emit_guarded : (Value) -> Bool raise EvalError = fn(value) {
    emit_downstream_guarded(next, downstream_error, value)
  }
  let stopped = try
    eval_filter(runtime, inner, input, env, emit_guarded, tail~, once~)
  catch {
    err =>
      match err {
        HaltSignal(code, message, values) =>
          raise HaltSignal(code, message, values)
        BreakSignal(name, values) =>
          if propagate_break {
            raise BreakSignal(name, values)
          } else {
            eval_try_catch_fallback(
              runtime,
              handler,
              err,
              runtime_break_catch_input(runtime, name),
              env,
              emit_guarded,
              tail,
              once,
            )
          }
        _ =>
          eval_try_catch_fallback(
            runtime,
            handler,
            err,
            eval_error_to_catch_input(err),
            env,
            emit_guarded,
            tail,
            once,
          )
      }
  } noraise {
    stopped => stopped
  }
  match downstream_error[0] {
    Some(err) => raise err
    None => stopped
  }
}

///|
fn eval_filter(
  runtime : RuntimeContext,
  filter : Filter,
  input : Value,
  env : Map[String, Value],
  emit : (Value) -> Bool raise EvalError,
  tail~ : Bool = false,
  once~ : Bool = true,
) -> Bool raise EvalError {
  match filter {
    Pipe(_, _) => {
      let stages = flatten_pipe(filter)
      if stages.length() == 0 {
        return emit(input)
      }
      eval_stages(runtime, stages, 0, input, env, emit, tail~, once~)
    }
    _ => eval_stages(runtime, [filter], 0, input, env, emit, tail~, once~)
  }
}

///|
fn runtime_call_is_single(
  definitions : RuntimeDefinition?,
  closures : RuntimeFilterClosure?,
  name : String,
  args : Array[Filter],
  depth : Int32,
  budget : Array[Int32],
  active_calls : Array[String],
) -> Bool {
  if depth >= 32 {
    return false
  }
  if args.length() > 0 {
    if budget[0] <= 0 {
      return false
    }
    let key = name + "/" + args.length().to_string()
    if active_calls.contains(key) {
      return false
    }
    match find_runtime_definition(definitions, name, args.length()) {
      None => false
      Some(def_) => {
        budget[0] -= 1
        for arg in args {
          if !runtime_filter_is_single_in_scope(
              definitions,
              closures,
              arg,
              depth + 1,
              budget,
              active_calls,
            ) {
            return false
          }
        }
        let placeholder_args = []
        for _ in def_.params {
          placeholder_args.push(Filter::identity())
        }
        let body = lower_filter_param_refs(
          def_.body,
          def_.params,
          placeholder_args,
        )
        let next_active = active_calls.copy()
        next_active.push(key)
        runtime_filter_is_single_in_scope(
          Some(def_),
          closures,
          body,
          depth + 1,
          budget,
          next_active,
        )
      }
    }
  } else {
    let mut scope = definitions
    let mut current_name = name
    let seen : Array[String] = []
    while true {
      if seen.contains(current_name) {
        return false
      }
      seen.push(current_name)
      match find_runtime_filter_closure(closures, current_name) {
        Some(closure) =>
          return runtime_filter_is_single_in_scope(
            closure.definitions,
            closure.closures,
            closure.arg,
            depth + 1,
            budget,
            active_calls,
          )
        None => ()
      }
      match find_runtime_definition(scope, current_name, 0) {
        None => return false
        Some(def_) =>
          match def_.body {
            Builtin(next_name) => {
              scope = Some(def_)
              current_name = next_name
            }
            Call(next_name, next_args) if next_args.length() == 0 => {
              scope = Some(def_)
              current_name = next_name
            }
            body => return filter_is_single(body)
          }
      }
    }
    false
  }
}

///|
/// Runtime-aware counterpart to `filter_is_single`. Definitions stay as calls
/// so lexical scoping is preserved, but tail calls still need to know whether
/// a definition call produces at most one value.
fn runtime_filter_is_single_in_scope(
  definitions : RuntimeDefinition?,
  closures : RuntimeFilterClosure?,
  filter : Filter,
  depth : Int32,
  budget : Array[Int32],
  active_calls : Array[String],
) -> Bool {
  if depth >= 32 {
    return false
  }
  match filter {
    Identity
    | Field(_)
    | FieldOpt(_)
    | Index(_)
    | IndexOpt(_)
    | Slice(_, _)
    | SliceOpt(_, _)
    | Literal(_)
    | Var(_)
    | Array(_)
    | Empty => true
    Object(items) => {
      for kv in items {
        if !runtime_filter_is_single_in_scope(
            definitions,
            closures,
            kv.1,
            depth + 1,
            budget,
            active_calls,
          ) {
          return false
        }
      }
      true
    }
    Recurse | Iter | IterOpt | Break(_) | Comma(_, _) | Reduce(_, _, _, _) =>
      false
    Foreach(_, _, _, _, _) | TryCatch(_, _) | TryCatchNoBreak(_, _) => false
    Pipe(left, right) =>
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        left,
        depth + 1,
        budget,
        active_calls,
      ) &&
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        right,
        depth + 1,
        budget,
        active_calls,
      )
    As(value, _, body) =>
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        value,
        depth + 1,
        budget,
        active_calls,
      ) &&
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        body,
        depth + 1,
        budget,
        active_calls,
      )
    IfElse(cond, then_branch, else_branch) =>
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        cond,
        depth + 1,
        budget,
        active_calls,
      ) &&
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        then_branch,
        depth + 1,
        budget,
        active_calls,
      ) &&
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        else_branch,
        depth + 1,
        budget,
        active_calls,
      )
    Fallback(left, right) =>
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        left,
        depth + 1,
        budget,
        active_calls,
      ) &&
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        right,
        depth + 1,
        budget,
        active_calls,
      )
    Not(inner) | Try(inner) | Label(_, inner) =>
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        inner,
        depth + 1,
        budget,
        active_calls,
      )
    And(left, right)
    | Or(left, right)
    | Eq(left, right)
    | Neq(left, right)
    | Lt(left, right)
    | Lte(left, right)
    | Gt(left, right)
    | Gte(left, right)
    | Add(left, right)
    | Sub(left, right)
    | Mul(left, right)
    | Div(left, right)
    | Mod(left, right) =>
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        left,
        depth + 1,
        budget,
        active_calls,
      ) &&
      runtime_filter_is_single_in_scope(
        definitions,
        closures,
        right,
        depth + 1,
        budget,
        active_calls,
      )
    Scope(local_defs, body) => {
      let mut scope = definitions
      for def_ in local_defs {
        scope = Some({
          name: def_.0,
          params: def_.1,
          body: def_.2,
          env: Map([]),
          parent: scope,
        })
      }
      runtime_filter_is_single_in_scope(
        scope,
        closures,
        body,
        depth + 1,
        budget,
        active_calls,
      )
    }
    Builtin(name) =>
      runtime_call_is_single(
        definitions,
        closures,
        name,
        [],
        depth + 1,
        budget,
        active_calls,
      )
    Call(name, args) =>
      runtime_call_is_single(
        definitions,
        closures,
        name,
        args,
        depth + 1,
        budget,
        active_calls,
      )
  }
}

///|
fn runtime_filter_is_single(runtime : RuntimeContext, filter : Filter) -> Bool {
  let budget : Array[Int32] = [64]
  let active_calls : Array[String] = []
  runtime_filter_is_single_in_scope(
    runtime.current_definitions,
    runtime.current_filter_closures,
    filter,
    0,
    budget,
    active_calls,
  )
}

///|
fn eval_stages(
  runtime : RuntimeContext,
  stages : Array[Filter],
  at : Int32,
  input : Value,
  env : Map[String, Value],
  emit : (Value) -> Bool raise EvalError,
  tail~ : Bool = false,
  once~ : Bool = true,
) -> Bool raise EvalError {
  if at >= stages.length() {
    return emit(input)
  }
  let stage = stages[at]
  let stage_tail = tail && at + 1 == stages.length()
  let next_once = if tail {
    once && runtime_filter_is_single(runtime, stage)
  } else {
    false
  }
  fn next(value : Value) -> Bool raise EvalError {
    eval_stages(
      runtime,
      stages,
      at + 1,
      value,
      env,
      emit,
      tail~,
      once=next_once,
    )
  }
  match stage {
    Identity => next(input)
    Empty => false
    Literal(value) => next(value)
    Field(name) => next(jv_get_value(input, Value::string(name)))
    FieldOpt(name) =>
      match jv_field_access(input, name, optional=true) {
        Some(value) => next(value)
        None => false
      }
    Index(i) => next(jv_get_value(input, Value::number(i.to_double())))
    IndexOpt(i) =>
      match jv_index_access(input, i, optional=true) {
        Some(value) => next(value)
        None => false
      }
    Slice(start, end) => {
      for value in execute_slice(start, end, input, optional=false) {
        if next(value) {
          return true
        }
      }
      false
    }
    SliceOpt(start, end) => {
      for value in execute_slice(start, end, input, optional=true) {
        if next(value) {
          return true
        }
      }
      false
    }
    Pipe(_, _) => {
      let combined = flatten_pipe(stage)
      for i in (at + 1)..<stages.length() {
        combined.push(stages[i])
      }
      eval_stages(runtime, combined, 0, input, env, emit, tail~, once~)
    }
    Comma(left, right) => {
      if eval_filter(runtime, left, input, env, next) {
        return true
      }
      eval_filter(runtime, right, input, env, next, tail=stage_tail, once~)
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
          for kv in object_entries_in_order(obj) {
            if next(kv.1) {
              return true
            }
          }
          false
        }
        _ =>
          raise TypeError("Cannot iterate over " + json_type_with_value(input))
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
          for kv in object_entries_in_order(obj) {
            if next(kv.1) {
              return true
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
          Object(obj) => {
            let entries = object_entries_in_order(obj)
            for i = entries.length() - 1; i >= 0; i = i - 1 {
              stack.push(entries[i].1)
            }
          }
          _ => ()
        }
      }
      false
    }
    Var(name) =>
      match env.get(name) {
        Some(value) => next(value)
        None =>
          if name == "ENV" {
            next(runtime.host.env_value())
          } else if name == "__loc__" {
            next(
              Value::object_from_entries([
                ("file", Value::string("<top-level>")),
                ("line", Value::number(1.0)),
              ]),
            )
          } else {
            raise UnknownVariable(name)
          }
      }
    Array(items) => {
      let out = []
      for f in items {
        let values = try execute_with_runtime(runtime, f, input, env) catch {
          err => raise eval_error_without_prefix(err)
        } noraise {
          values => values
        }
        append_json_values(out, values)
      }
      next(Value::array(out))
    }
    Object(items) => {
      let mut partials : Array[JsonObjectBuilder] = [JsonObjectBuilder::new()]
      for kv in items {
        let key = kv.0
        let f = kv.1
        let vals = try execute_with_runtime(runtime, f, input, env) catch {
          err => raise eval_error_without_prefix(err)
        } noraise {
          values => values
        }
        if vals.length() == 0 {
          return false
        }
        let next_partials = []
        for partial in partials {
          for i in 0..<vals.length() {
            let value = vals[i]
            let builder = if i + 1 == vals.length() {
              partial
            } else {
              partial.copy()
            }
            builder.set(key, value)
            next_partials.push(builder)
          }
        }
        partials = next_partials
      }
      for partial in partials {
        if next(partial.build_value()) {
          return true
        }
      }
      false
    }
    Break(name) => raise BreakSignal(name, [])
    As(value, name, body) =>
      eval_filter(runtime, value, input, env, fn(bound) raise EvalError {
        let previous = env_bind_temp(env, name, bound)
        defer env_restore_temp(env, name, previous)
        let next_outer : (Value) -> Bool raise EvalError = fn(
          value,
        ) raise EvalError {
          env_restore_temp(env, name, previous)
          let stopped = next(value)
          env[name] = bound
          stopped
        }
        let body_once = if stage_tail {
          once && runtime_filter_is_single(runtime, value)
        } else {
          false
        }
        eval_filter(
          runtime,
          body,
          input,
          env,
          next_outer,
          tail=stage_tail,
          once=body_once,
        )
      })
    Label(name, body) => {
      let label_id = runtime_alloc_label_id(runtime)
      runtime.label_stack.push((name, label_id))
      defer {
        let _ = runtime.label_stack.pop()
      }
      let downstream_error : Array[EvalError?] = [None]
      let emit_guarded : (Value) -> Bool raise EvalError = fn(value) {
        emit_downstream_guarded(next, downstream_error, value)
      }
      let stopped = try
        eval_filter(
          runtime,
          body,
          input,
          env,
          emit_guarded,
          tail=stage_tail,
          once~,
        )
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
        eval_filter(
          runtime,
          inner,
          input,
          env,
          emit_guarded,
          tail=stage_tail,
          once~,
        )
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
    TryCatch(inner, handler) =>
      eval_try_catch_stage(
        runtime, inner, handler, input, env, next, stage_tail, once, false,
      )
    TryCatchNoBreak(inner, handler) =>
      eval_try_catch_stage(
        runtime, inner, handler, input, env, next, stage_tail, once, true,
      )
    Reduce(source, name, init, update) => {
      let seeds = execute_with_runtime(runtime, init, input, env)
      for seed in seeds {
        let acc = [seed]
        let stopped = eval_filter(runtime, source, input, env, fn(
          item,
        ) raise EvalError {
          acc[0] = eval_reduce_step(runtime, update, acc[0], env, name, item)
          false
        })
        if stopped {
          return true
        }
        if next(acc[0]) {
          return true
        }
      }
      false
    }
    Foreach(source, name, init, update, extract) => {
      let seeds = execute_with_runtime(runtime, init, input, env)
      for seed in seeds {
        let current = [seed]
        let stopped = eval_filter(runtime, source, input, env, fn(
          item,
        ) raise EvalError {
          let previous = env_bind_temp(env, name, item)
          defer env_restore_temp(env, name, previous)
          let next_outer : (Value) -> Bool raise EvalError = fn(
            value,
          ) raise EvalError {
            env_restore_temp(env, name, previous)
            let stopped = next(value)
            env[name] = item
            stopped
          }
          let last = [Value::null()]
          let extract_stopped = [false]
          ignore(
            eval_filter(runtime, update, current[0], env, fn(
              value,
            ) raise EvalError {
              last[0] = value
              if eval_filter(runtime, extract, value, env, next_outer) {
                extract_stopped[0] = true
                true
              } else {
                false
              }
            }),
          )
          current[0] = last[0]
          extract_stopped[0]
        })
        if stopped {
          return true
        }
      }
      false
    }
    IfElse(cond, then_branch, else_branch) => {
      let branch_once = if stage_tail {
        once && runtime_filter_is_single(runtime, cond)
      } else {
        false
      }
      eval_filter(runtime, cond, input, env, fn(cond_value) raise EvalError {
        if is_truthy(cond_value) {
          eval_filter(
            runtime,
            then_branch,
            input,
            env,
            next,
            tail=stage_tail,
            once=branch_once,
          )
        } else {
          eval_filter(
            runtime,
            else_branch,
            input,
            env,
            next,
            tail=stage_tail,
            once=branch_once,
          )
        }
      })
    }
    Fallback(left, right) => {
      let seen_truthy = [false]
      let stopped = eval_filter(runtime, left, input, env, fn(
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
      eval_filter(runtime, right, input, env, next, tail=stage_tail, once~)
    }
    Not(inner) =>
      eval_filter(runtime, inner, input, env, fn(value) raise EvalError {
        next(Value::boolean(!is_truthy(value)))
      })
    And(left, right) =>
      eval_filter(runtime, left, input, env, fn(left_value) raise EvalError {
        if is_truthy(left_value) {
          eval_filter(runtime, right, input, env, fn(
            right_value,
          ) raise EvalError {
            next(Value::boolean(is_truthy(right_value)))
          })
        } else {
          next(Value::boolean(false))
        }
      })
    Or(left, right) =>
      eval_filter(runtime, left, input, env, fn(left_value) raise EvalError {
        if is_truthy(left_value) {
          next(Value::boolean(true))
        } else {
          eval_filter(runtime, right, input, env, fn(
            right_value,
          ) raise EvalError {
            next(Value::boolean(is_truthy(right_value)))
          })
        }
      })
    Eq(left, right) =>
      eval_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        Value::boolean(
          json_equal_checked(a, b, max_depth=runtime.host.max_value_depth),
        )
      })
    Neq(left, right) =>
      eval_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        Value::boolean(
          !json_equal_checked(a, b, max_depth=runtime.host.max_value_depth),
        )
      })
    Lt(left, right) =>
      eval_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_compare_pair("<", a, b, runtime.host.max_value_depth)
      })
    Lte(left, right) =>
      eval_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_compare_pair("<=", a, b, runtime.host.max_value_depth)
      })
    Gt(left, right) =>
      eval_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_compare_pair(">", a, b, runtime.host.max_value_depth)
      })
    Gte(left, right) =>
      eval_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_compare_pair(">=", a, b, runtime.host.max_value_depth)
      })
    Add(left, right) =>
      eval_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_add_pair(a, b)
      })
    Sub(left, right) =>
      eval_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_arith_pair(runtime, "-", a, b)
      })
    Mul(left, right) =>
      eval_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_arith_pair(runtime, "*", a, b)
      })
    Div(left, right) =>
      eval_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_arith_pair(runtime, "/", a, b)
      })
    Mod(left, right) =>
      eval_binary_op(runtime, left, right, input, env, next, fn(
        a,
        b,
      ) raise EvalError {
        json_arith_pair(runtime, "%", a, b)
      })
    Scope(defs, body) => {
      let previous_definitions = runtime.current_definitions
      let scoped_definitions = append_runtime_definitions(
        previous_definitions, defs, env,
      )
      runtime.current_definitions = scoped_definitions
      defer {
        runtime.current_definitions = previous_definitions
      }
      let next_outer : (Value) -> Bool raise EvalError = fn(
        value,
      ) raise EvalError {
        runtime.current_definitions = previous_definitions
        let stopped = next(value)
        runtime.current_definitions = scoped_definitions
        stopped
      }
      eval_filter(runtime, body, input, env, next_outer, tail=stage_tail, once~)
    }
    Builtin(name) =>
      match find_runtime_filter_closure(runtime.current_filter_closures, name) {
        Some(closure) =>
          eval_runtime_filter_closure(
            runtime,
            closure,
            input,
            next,
            tail=stage_tail,
            once~,
          )
        None =>
          match find_runtime_definition(runtime.current_definitions, name, 0) {
            Some(def_) =>
              eval_runtime_definition_tail_or_call(
                runtime,
                def_,
                [],
                input,
                env,
                next,
                stage_tail,
                once,
              )
            None =>
              if name == "recurse" {
                eval_recurse(
                  runtime,
                  Filter::iter_opt(),
                  None,
                  input,
                  env,
                  next,
                )
              } else if name == "input" {
                eval_input(runtime, next)
              } else if name == "inputs" {
                eval_inputs(runtime, next)
              } else {
                eval_emit_all(
                  dispatch_nullary_builtin(runtime, name, input),
                  next,
                )
              }
          }
      }
    Call(name, args) =>
      match find_runtime_filter_closure(runtime.current_filter_closures, name) {
        Some(closure) if args.length() == 0 =>
          eval_runtime_filter_closure(
            runtime,
            closure,
            input,
            next,
            tail=stage_tail,
            once~,
          )
        _ =>
          match
            find_runtime_definition(
              runtime.current_definitions,
              name,
              args.length(),
            ) {
            Some(def_) =>
              eval_runtime_definition_tail_or_call(
                runtime, def_, args, input, env, next, stage_tail, once,
              )
            None =>
              match name {
                "input" if args.length() == 0 => eval_input(runtime, next)
                "inputs" if args.length() == 0 => eval_inputs(runtime, next)
                "range" if args.length() >= 1 && args.length() <= 3 =>
                  eval_range(runtime, args, input, env, next)
                "repeat" if args.length() == 1 =>
                  eval_repeat(runtime, args[0], input, env, next)
                "while" if args.length() == 2 =>
                  eval_while(runtime, args[0], args[1], input, env, next)
                "until" if args.length() == 2 =>
                  eval_until(runtime, args[0], args[1], input, env, next)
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
                  eval_recurse(
                    runtime, next_filter, cond_filter, input, env, next,
                  )
                }
                "first" if args.length() == 1 =>
                  eval_bounded_stream(
                    runtime,
                    args[0],
                    input,
                    env,
                    Some(1),
                    next,
                  )
                "limit" if args.length() == 2 =>
                  eval_limit(runtime, args, input, env, next)
                "nth" if args.length() == 2 =>
                  eval_nth(runtime, args, input, env, next)
                "isempty" if args.length() == 1 => {
                  let seen = [false]
                  ignore(
                    eval_filter(runtime, args[0], input, env, fn(_) {
                      seen[0] = true
                      true
                    }),
                  )
                  next(Value::boolean(!seen[0]))
                }
                "any" if args.length() == 2 => {
                  let found = any_stream_bool(
                    runtime,
                    args[0],
                    args[1],
                    input,
                    env,
                  )
                  next(Value::boolean(found))
                }
                "all" if args.length() == 2 => {
                  let failed = all_stream_bool(
                    runtime,
                    args[0],
                    args[1],
                    input,
                    env,
                  )
                  next(Value::boolean(!failed))
                }
                _ =>
                  eval_emit_all(
                    dispatch_builtin_call(runtime, name, args, input, env),
                    next,
                  )
              }
          }
      }
  }
}

///|
/// Evaluates binary operators in jq's order: the right operand is the outer
/// generator and the left operand is re-evaluated for each right output.
/// Evaluating both operands lazily keeps pulled `input`/`inputs` values from
/// being materialized before the combination runs.
fn eval_binary_op(
  runtime : RuntimeContext,
  left : Filter,
  right : Filter,
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
  combine : (Value, Value) -> Value raise EvalError,
) -> Bool raise EvalError {
  eval_filter(runtime, right, input, env, fn(right_value) raise EvalError {
    eval_filter(runtime, left, input, env, fn(left_value) raise EvalError {
      next(combine(left_value, right_value))
    })
  })
}

///|
fn eval_input(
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
fn eval_inputs(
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
fn eval_bounded_stream(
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
    eval_filter(runtime, stream, input, env, fn(value) raise EvalError {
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
fn eval_limit(
  runtime : RuntimeContext,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let counts = execute_with_runtime(runtime, args[0], input, env)
  for count_value in counts {
    match
      call_parse_limit_count(
        count_value, "limit doesn't support negative count",
      ) {
      Some(0) => ()
      Some(count) =>
        if eval_bounded_stream(runtime, args[1], input, env, Some(count), next) {
          return true
        }
      None => if eval_filter(runtime, args[1], input, env, next) { return true }
    }
  }
  false
}

///|
fn eval_nth(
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
          eval_filter(runtime, args[1], input, env, fn(value) raise EvalError {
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
fn eval_repeat(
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
    let inner_stopped = eval_filter(runtime, exp, input, env, fn(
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
fn eval_range(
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
fn eval_while(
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
fn eval_until(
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
priv enum RecurseWork {
  RecurseVisit(Value, Int32)
  RecurseCheck(Value, Int32)
}

///|
fn recurse_iter_prefix(filter : Filter) -> (Array[Filter], Bool)? {
  let stages = flatten_pipe(filter)
  let stage_count = stages.length()
  if stage_count == 0 {
    return None
  }
  let optional = match stages[stage_count - 1] {
    Iter => false
    IterOpt => true
    _ => return None
  }
  let prefix = []
  let prefix_len = stage_count - 1
  for i in 0..<prefix_len {
    if !filter_is_single(stages[i]) {
      return None
    }
    prefix.push(stages[i])
  }
  Some((prefix, optional))
}

///|
fn eval_recurse_prefix(
  runtime : RuntimeContext,
  prefix : Array[Filter],
  value : Value,
  env : Map[String, Value],
) -> Array[Value] raise EvalError {
  if prefix.length() == 0 {
    return [value]
  }
  let out = []
  ignore(
    eval_stages(runtime, prefix, 0, value, env, fn(container) {
      out.push(container)
      false
    }),
  )
  out
}

///|
fn recurse_iter_children(
  value : Value,
  optional : Bool,
) -> Array[Value] raise EvalError {
  match value {
    Array(items) => items
    Object(obj) => {
      let out = []
      for kv in object_entries_in_order(obj) {
        out.push(kv.1)
      }
      out
    }
    _ =>
      if optional {
        []
      } else {
        raise TypeError("Cannot iterate over " + json_type_with_value(value))
      }
  }
}

///|
fn eval_recurse(
  runtime : RuntimeContext,
  next_filter : Filter,
  cond_filter : Filter?,
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let iter_spec = recurse_iter_prefix(next_filter)
  let single_next = filter_is_single(next_filter)
  let stack : Array[RecurseWork] = [RecurseVisit(input, 0)]
  while stack.length() > 0 {
    match stack.pop().unwrap() {
      RecurseVisit(value, depth) => {
        if depth > runtime.host.max_value_depth {
          raise TypeError("Recursion too deep")
        }
        if next(value) {
          return true
        }
        match iter_spec {
          Some((prefix, optional)) =>
            for container in eval_recurse_prefix(runtime, prefix, value, env) {
              let children = recurse_iter_children(container, optional)
              for i = children.length() - 1; i >= 0; i = i - 1 {
                let child = children[i]
                match cond_filter {
                  Some(_) => stack.push(RecurseCheck(child, depth + 1))
                  None => stack.push(RecurseVisit(child, depth + 1))
                }
              }
            }
          None =>
            if single_next {
              ignore(
                eval_filter(runtime, next_filter, value, env, fn(candidate) {
                  match cond_filter {
                    Some(_) => stack.push(RecurseCheck(candidate, depth + 1))
                    None => stack.push(RecurseVisit(candidate, depth + 1))
                  }
                  false
                }),
              )
            } else if eval_recurse_descend_recursive(
                runtime, next_filter, cond_filter, env, next, value, depth,
              ) {
              return true
            }
        }
      }
      RecurseCheck(candidate, depth) => {
        let should_descend = match cond_filter {
          Some(cond) => filter_has_truthy_output(runtime, cond, candidate, env)
          None => true
        }
        if should_descend {
          stack.push(RecurseVisit(candidate, depth))
        }
      }
    }
  }
  false
}

///|
fn eval_recurse_descend_recursive(
  runtime : RuntimeContext,
  next_filter : Filter,
  cond_filter : Filter?,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
  value : Value,
  depth : Int32,
) -> Bool raise EvalError {
  eval_filter(runtime, next_filter, value, env, fn(candidate) raise EvalError {
    let should_descend = match cond_filter {
      None => true
      Some(cond) => filter_has_truthy_output(runtime, cond, candidate, env)
    }
    if should_descend {
      eval_recurse_visit_recursive(
        runtime,
        next_filter,
        cond_filter,
        env,
        next,
        candidate,
        depth + 1,
      )
    } else {
      false
    }
  })
}

///|
fn eval_recurse_visit_recursive(
  runtime : RuntimeContext,
  next_filter : Filter,
  cond_filter : Filter?,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
  value : Value,
  depth : Int32,
) -> Bool raise EvalError {
  if depth > runtime.host.max_value_depth {
    raise TypeError("Recursion too deep")
  }
  if next(value) {
    return true
  }
  eval_recurse_descend_recursive(
    runtime, next_filter, cond_filter, env, next, value, depth,
  )
}

///|
fn eval_reduce_step(
  runtime : RuntimeContext,
  update : Filter,
  acc : Value,
  env : Map[String, Value],
  name : String,
  item : Value,
) -> Value raise EvalError {
  let previous = env_bind_temp(env, name, item)
  defer env_restore_temp(env, name, previous)
  let last = [Value::null()]
  ignore(
    eval_filter(runtime, update, acc, env, fn(value) {
      last[0] = value
      false
    }),
  )
  last[0]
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
    eval_filter(runtime, source, input, env, fn(value) raise EvalError {
      ignore(
        eval_filter(runtime, cond, value, env, fn(cond_value) {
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
    eval_filter(runtime, source, input, env, fn(value) raise EvalError {
      ignore(
        eval_filter(runtime, cond, value, env, fn(cond_value) {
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
