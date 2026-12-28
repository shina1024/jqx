///|
/// Path segments stay value-shaped: dynamic indices, NaN, and unusual slice
/// bounds are carried by `Raw(Value)` instead of a parallel index spelling.
/// This keeps `path(.[nan])` and `getpath` fidelity in one representation.
priv enum PathStep {
  Key(String)
  Index(Int32)
  Slice(Int32?, Int32?)
  Raw(Value)
}

///|
fn path_slice_bound_value(index : Int32?) -> Value {
  match index {
    Some(i) => Value::number(i.to_double())
    None => Value::null()
  }
}

///|
fn path_step_to_value(step : PathStep) -> Value {
  match step {
    Key(name) => Value::string(name)
    Index(index) => Value::number(index.to_double())
    Slice(start, end) =>
      Value::object_from_entries([
        ("start", path_slice_bound_value(start)),
        ("end", path_slice_bound_value(end)),
      ])
    Raw(value) => value
  }
}

///|
fn path_step_from_value(segment : Value) -> PathStep {
  match segment {
    String(name) => Key(name)
    _ => Raw(segment)
  }
}

///|
fn path_steps_to_value(steps : Array[PathStep]) -> Array[Value] {
  let out = []
  for step in steps {
    out.push(path_step_to_value(step))
  }
  out
}

///|
fn getpath_on_input(input : Value, path : Value) -> Value raise EvalError {
  match path {
    Array(parts) => {
      validate_path_depth(parts)
      let mut current = input
      for key in parts {
        current = jv_get_value(current, key)
      }
      current
    }
    _ => raise TypeError("Path must be specified as an array")
  }
}

///|
fn normalize_setpath_arg(path : Value) -> Array[Value] raise EvalError {
  match path {
    Array(parts) => {
      validate_path_depth(parts)
      parts
    }
    _ => raise TypeError("Path must be specified as an array")
  }
}

///|
fn jq_path_max_depth() -> Int32 {
  MAX_PATH_DEPTH
}

///|
fn validate_path_depth(path : Array[Value]) -> Unit raise EvalError {
  if path.length() > jq_path_max_depth() {
    raise TypeError("Path too deep")
  }
}

///|
fn parse_setpath_array_index(n : Double) -> Int32 raise EvalError {
  if n != n {
    raise TypeError("Cannot set array element at NaN index")
  } else if n == @double.infinity {
    raise TypeError("Array index too large")
  } else if n == @double.neg_infinity {
    raise TypeError("Out of bounds negative array index")
  } else {
    let max_index = MAX_ARRAY_EXPAND_INDEX.to_double()
    let min_index = (-1 - MAX_ARRAY_EXPAND_INDEX).to_double()
    if n > max_index {
      raise TypeError("Array index too large")
    } else if n < min_index {
      raise TypeError("Out of bounds negative array index")
    } else {
      n.to_int()
    }
  }
}

///|
fn setpath_on_input(
  input : Value,
  path : Array[Value],
  value : Value,
) -> Value raise EvalError {
  setpath_on_input_at(input, path, 0, value)
}

///|
fn setpath_on_input_at(
  input : Value,
  path : Array[Value],
  offset : Int32,
  value : Value,
) -> Value raise EvalError {
  if offset >= path.length() {
    return value
  }
  let key = path[offset]
  let next_offset = offset + 1
  match key {
    Object(bounds) => {
      let sub = jv_get_value(input, key)
      let updated = setpath_on_input_at(sub, path, next_offset, value)
      let start_value = match bounds.get("start") {
        Some(v) => v
        None => raise TypeError("Array/string slice indices must be integers")
      }
      let end_value = match bounds.get("end") {
        Some(v) => v
        None => raise TypeError("Array/string slice indices must be integers")
      }
      set_slice_with_bounds(input, start_value, end_value, updated)
    }
    _ =>
      match input {
        Object(o) =>
          match key {
            String(name) => {
              let child = match o.get(name) {
                Some(v) => v
                None => Value::null()
              }
              let updated = setpath_on_input_at(child, path, next_offset, value)
              Object(o.set(name, updated))
            }
            _ => index_type_error(input, key)
          }
        Array(a) =>
          match key {
            Number(n, _) => {
              let i = parse_setpath_array_index(n)
              if i < 0 {
                let idx = a.length() + i
                if idx < 0 {
                  raise TypeError("Out of bounds negative array index")
                } else {
                  let out = a.copy()
                  out[idx] = setpath_on_input_at(
                    out[idx],
                    path,
                    next_offset,
                    value,
                  )
                  Value::array(out)
                }
              } else {
                let out = a.copy()
                while out.length() <= i {
                  out.push(Value::null())
                }
                out[i] = setpath_on_input_at(out[i], path, next_offset, value)
                Value::array(out)
              }
            }
            Array(_) =>
              raise TypeError("Cannot update field at array index of array")
            _ => index_type_error(input, key)
          }
        JNull =>
          match key {
            String(name) => {
              let updated = setpath_on_input_at(
                Value::null(),
                path,
                next_offset,
                value,
              )
              Value::object_from_entries([(name, updated)])
            }
            Number(n, _) => {
              let i = parse_setpath_array_index(n)
              if i < 0 {
                raise TypeError("Out of bounds negative array index")
              } else {
                let out = []
                while out.length() <= i {
                  out.push(Value::null())
                }
                out[i] = setpath_on_input_at(out[i], path, next_offset, value)
                Value::array(out)
              }
            }
            _ => index_type_error(input, key)
          }
        _ => index_type_error(input, key)
      }
  }
}

///|
fn add_object_path_group(
  groups : Map[String, Array[(Array[Value], Int32)]],
  key : String,
  path : Array[Value],
  offset : Int32,
) -> Unit {
  match groups.get(key) {
    Some(paths) => {
      let next = paths.copy()
      next.push((path, offset))
      groups[key] = next
    }
    None => groups[key] = [(path, offset)]
  }
}

///|
fn add_array_path_group(
  groups : Map[Int32, Array[(Array[Value], Int32)]],
  key : Int32,
  path : Array[Value],
  offset : Int32,
) -> Unit {
  match groups.get(key) {
    Some(paths) => {
      let next = paths.copy()
      next.push((path, offset))
      groups[key] = next
    }
    None => groups[key] = [(path, offset)]
  }
}

///|
fn has_empty_path_at(paths : Array[(Array[Value], Int32)]) -> Bool {
  for p in paths {
    if p.1 >= p.0.length() {
      return true
    }
  }
  false
}

///|
fn normalize_delpaths_arg(paths : Value) -> Array[Array[Value]] raise EvalError {
  match paths {
    Array(path_list) => {
      let out = []
      // jq sorts paths before walking the input, even when it is null.
      for p in sort_json_array(path_list) {
        match p {
          Array(parts) => {
            validate_path_depth(parts)
            out.push(parts)
          }
          _ =>
            raise TypeError(
              "Path must be specified as array, not " + json_type_name(p),
            )
        }
      }
      out
    }
    _ => raise TypeError("Paths must be specified as an array")
  }
}

///|
fn delpaths_on_input(
  input : Value,
  paths : Array[Array[Value]],
) -> Value raise EvalError {
  let offset_paths : Array[(Array[Value], Int32)] = paths.map(p => (p, 0))
  delpaths_on_input_at(input, offset_paths)
}

///|
fn delpaths_on_input_at(
  input : Value,
  paths : Array[(Array[Value], Int32)],
) -> Value raise EvalError {
  if has_empty_path_at(paths) {
    return Value::null()
  }
  match input {
    JNull => Value::null()
    Object(o) => {
      let groups : Map[String, Array[(Array[Value], Int32)]] = Map([])
      for entry in paths {
        let path = entry.0
        let offset = entry.1
        if offset >= path.length() {
          continue
        }
        let key = path[offset]
        match key {
          String(name) => add_object_path_group(groups, name, path, offset + 1)
          _ =>
            raise TypeError(
              "Cannot delete " + json_type_name(key) + " field of object",
            )
        }
      }
      let builder = JsonObjectBuilder::new()
      for kv in object_entries_in_order(o) {
        let name = kv.0
        let value = kv.1
        match groups.get(name) {
          Some(subpaths) =>
            if has_empty_path_at(subpaths) {
              ()
            } else {
              builder.set(name, delpaths_on_input_at(value, subpaths))
            }
          None => builder.set(name, value)
        }
      }
      builder.build_value()
    }
    Array(a) => {
      let groups : Map[Int32, Array[(Array[Value], Int32)]] = Map([])
      for entry in paths {
        let path = entry.0
        let mut offset = entry.1
        let mut base = 0
        let mut len = a.length()
        // A slice is a view. Resolve every subsequent index against that
        // view before grouping deletions by index in the original array.
        while offset < path.length() && path[offset] is Object(bounds) {
          let (lo, hi) = parse_slice_bounds(len, bounds)
          base += lo
          len = if hi > lo { hi - lo } else { 0 }
          offset += 1
        }
        if offset == path.length() {
          for i in base..<(base + len) {
            add_array_path_group(groups, i, path, offset)
          }
          continue
        }
        let key = path[offset]
        match key {
          Number(n, _) => {
            if n != n || n == @double.infinity || n == @double.neg_infinity {
              continue
            }
            let i = n.to_int()
            let idx = if i < 0 { len + i } else { i }
            if idx >= 0 && idx < len {
              add_array_path_group(groups, base + idx, path, offset + 1)
            }
          }
          Array(_) if offset + 1 < path.length() =>
            raise TypeError("Cannot update field at array index of array")
          _ =>
            raise TypeError(
              "Cannot delete " + json_type_name(key) + " element of array",
            )
        }
      }
      let out = []
      for i in 0..<a.length() {
        match groups.get(i) {
          Some(subpaths) =>
            if has_empty_path_at(subpaths) {
              ()
            } else {
              out.push(delpaths_on_input_at(a[i], subpaths))
            }
          None => out.push(a[i])
        }
      }
      Value::array(out)
    }
    _ => raise TypeError("Cannot delete fields from " + json_type_name(input))
  }
}

///|
fn collect_paths(
  runtime : RuntimeContext,
  input : Value,
  prefix : Array[PathStep],
  predicate : Filter?,
  env : Map[String, Value],
) -> Array[Value] raise EvalError {
  let out = []
  fn include_node(v : Value) -> Bool raise EvalError {
    match predicate {
      Some(pred) => execute_to_bool(runtime, pred, v, env)
      None => true
    }
  }

  let stack : Array[(Value, Array[PathStep])] = []
  match input {
    Object(o) => {
      let entries = object_entries_in_order(o)
      for i = entries.length() - 1; i >= 0; i = i - 1 {
        let kv = entries[i]
        let p = prefix.copy()
        p.push(Key(kv.0))
        stack.push((kv.1, p))
      }
    }
    Array(a) =>
      for i = a.length() - 1; i >= 0; i = i - 1 {
        let p = prefix.copy()
        p.push(Index(i))
        stack.push((a[i], p))
      }
    _ => ()
  }
  while stack.length() > 0 {
    match stack.pop() {
      Some((value, path)) => {
        if include_node(value) {
          out.push(Value::array(path_steps_to_value(path)))
        }
        match value {
          Object(o) => {
            let entries = object_entries_in_order(o)
            for i = entries.length() - 1; i >= 0; i = i - 1 {
              let kv = entries[i]
              let p = path.copy()
              p.push(Key(kv.0))
              stack.push((kv.1, p))
            }
          }
          Array(a) =>
            for i = a.length() - 1; i >= 0; i = i - 1 {
              let p = path.copy()
              p.push(Index(i))
              stack.push((a[i], p))
            }
          _ => ()
        }
      }
      None => ()
    }
  }
  out
}

///|
priv struct PathEvalState {
  value : Value
  path : Array[PathStep]
  value_at_path : Value
}

///|
fn path_eval_state(
  value : Value,
  path : Array[PathStep],
  value_at_path : Value,
) -> PathEvalState {
  { value, path, value_at_path, }
}

///|
fn path_value_identical(a : Value, b : Value) -> Bool {
  if physical_equal(a, b) {
    return true
  }
  match (a, b) {
    (JNull, JNull) | (JTrue, JTrue) | (JFalse, JFalse) => true
    (Number(x, rx), Number(y, ry)) => x == y && rx == ry
    (String(x), String(y)) => physical_equal(x, y)
    (Array(x), Array(y)) => physical_equal(x, y)
    (Object(x), Object(y)) =>
      physical_equal(x.map, y.map) && physical_equal(x.key_order, y.key_order)
    _ => false
  }
}

///|
fn path_intact(state : PathEvalState) -> Bool {
  path_value_identical(state.value, state.value_at_path)
}

///|
fn path_with_segment(
  path : Array[PathStep],
  segment : PathStep,
) -> Array[PathStep] {
  let out = path.copy()
  out.push(segment)
  out
}

///|
fn path_invalid_access_message(segment : String, value : Value) -> String {
  "Invalid path expression near attempt to access element " +
  segment +
  " of " +
  value.to_json_string()
}

///|
fn path_invalid_iter_message(value : Value) -> String {
  "Invalid path expression near attempt to iterate through " +
  value.to_json_string()
}

///|
fn path_emit_states(
  states : Array[PathEvalState],
  emit : (PathEvalState) -> Bool raise EvalError,
) -> Bool raise EvalError {
  for state in states {
    if emit(state) {
      return true
    }
  }
  false
}

///|
fn path_emit_downstream_guarded(
  emit : (PathEvalState) -> Bool raise EvalError,
  downstream_error : Array[EvalError?],
  state : PathEvalState,
) -> Bool {
  let outcome : Result[Bool, EvalError] = try Ok(emit(state)) catch {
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
fn path_eval_try_catch_fallback(
  runtime : RuntimeContext,
  handler : Filter,
  err : EvalError,
  catch_input : Value,
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
  emit_guarded : (PathEvalState) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let mut stop = false
  for value in eval_error_prefix(err) {
    if emit_guarded(
        path_eval_state(value, state.path.copy(), state.value_at_path),
      ) {
      stop = true
      break
    }
  }
  if stop {
    true
  } else {
    let catch_state = path_eval_state(
      catch_input,
      state.path.copy(),
      state.value_at_path,
    )
    path_eval_states(runtime, handler, catch_state, env, bindings, emit_guarded)
  }
}

///|
fn path_eval_try_catch_stage(
  runtime : RuntimeContext,
  inner : Filter,
  handler : Filter,
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
  emit : (PathEvalState) -> Bool raise EvalError,
  propagate_break : Bool,
) -> Bool raise EvalError {
  let downstream_error : Array[EvalError?] = [None]
  let emit_guarded : (PathEvalState) -> Bool raise EvalError = fn(value) {
    path_emit_downstream_guarded(emit, downstream_error, value)
  }
  let stopped = try
    path_eval_states(runtime, inner, state, env, bindings, emit_guarded)
  catch {
    err =>
      match err {
        HaltSignal(code, message, values) =>
          raise HaltSignal(code, message, values)
        BreakSignal(name, values) =>
          if propagate_break {
            raise BreakSignal(name, values)
          } else {
            path_eval_try_catch_fallback(
              runtime,
              handler,
              err,
              runtime_break_catch_input(runtime, name),
              state,
              env,
              bindings,
              emit_guarded,
            )
          }
        _ =>
          path_eval_try_catch_fallback(
            runtime,
            handler,
            err,
            eval_error_to_catch_input(err),
            state,
            env,
            bindings,
            emit_guarded,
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
fn path_field_state(
  state : PathEvalState,
  name : String,
  optional : Bool,
) -> Array[PathEvalState] raise EvalError {
  if !path_intact(state) {
    raise TypeError(
      path_invalid_access_message(
        Value::string(name).to_json_string(),
        state.value,
      ),
    )
  }
  match jv_field_access(state.value, name, optional~) {
    Some(value) =>
      [path_eval_state(value, path_with_segment(state.path, Key(name)), value)]
    None => []
  }
}

///|
fn path_index_state(
  state : PathEvalState,
  index : Int32,
  optional : Bool,
) -> Array[PathEvalState] raise EvalError {
  if !path_intact(state) {
    raise TypeError(path_invalid_access_message(index.to_string(), state.value))
  }
  match jv_index_access(state.value, index, optional~) {
    Some(value) =>
      [
        path_eval_state(
          value,
          path_with_segment(state.path, Index(index)),
          value,
        ),
      ]
    None => []
  }
}

///|
fn path_dynamic_index_state(
  state : PathEvalState,
  key : Value,
) -> Array[PathEvalState] raise EvalError {
  if !path_intact(state) {
    raise TypeError(
      path_invalid_access_message(key.to_json_string(), state.value),
    )
  }
  let value = jv_get_value(state.value, key)
  [
    path_eval_state(
      value,
      path_with_segment(state.path, path_step_from_value(key)),
      value,
    ),
  ]
}

///|
fn path_slice_state(
  state : PathEvalState,
  start : Int32?,
  end : Int32?,
  optional : Bool,
) -> Array[PathEvalState] raise EvalError {
  if !path_intact(state) {
    raise TypeError(
      "Invalid path expression with result " + state.value.to_json_string(),
    )
  }
  let path = path_with_segment(state.path, Slice(start, end))
  execute_slice(start, end, state.value, optional~).map(value => {
    path_eval_state(value, path.copy(), value)
  })
}

///|
fn path_iter_state(
  state : PathEvalState,
  optional : Bool,
) -> Array[PathEvalState] raise EvalError {
  if !path_intact(state) {
    raise TypeError(path_invalid_iter_message(state.value))
  }
  match state.value {
    Array(a) => {
      let out = []
      for i in 0..<a.length() {
        let value = a[i]
        out.push(
          path_eval_state(value, path_with_segment(state.path, Index(i)), value),
        )
      }
      out
    }
    Object(o) => {
      let out = []
      for kv in object_entries_in_order(o) {
        out.push(
          path_eval_state(kv.1, path_with_segment(state.path, Key(kv.0)), kv.1),
        )
      }
      out
    }
    _ =>
      if optional {
        []
      } else {
        raise TypeError(
          "Cannot iterate over " + json_type_with_value(state.value),
        )
      }
  }
}

///|
fn path_raw_step_state(
  state : PathEvalState,
  value : Value,
) -> Array[PathEvalState] raise EvalError {
  if !path_intact(state) {
    raise TypeError(
      path_invalid_access_message(value.to_json_string(), state.value),
    )
  }
  let next_value = jv_get_value(state.value, value)
  [
    path_eval_state(
      next_value,
      path_with_segment(state.path, Raw(value)),
      next_value,
    ),
  ]
}

///|
fn path_getpath_step(
  state : PathEvalState,
  step : PathStep,
) -> Array[PathEvalState] raise EvalError {
  match step {
    Key(name) => path_field_state(state, name, false)
    Index(index) => path_index_state(state, index, false)
    Slice(start, end) => path_slice_state(state, start, end, false)
    Raw(value) => path_raw_step_state(state, value)
  }
}

///|
fn path_getpath_states(
  state : PathEvalState,
  path : Value,
) -> Array[PathEvalState] raise EvalError {
  match path {
    Array(parts) => {
      let mut states = [state]
      for segment in parts {
        let step = path_step_from_value(segment)
        let next = []
        for current in states {
          for stepped in path_getpath_step(current, step) {
            next.push(stepped)
          }
        }
        states = next
      }
      states
    }
    _ => raise TypeError("Path must be specified as an array")
  }
}

///|
fn path_fallback_eval(
  runtime : RuntimeContext,
  filter : Filter,
  state : PathEvalState,
  env : Map[String, Value],
  emit : (PathEvalState) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let outcome : Result[Array[Value], EvalError] = try
    Ok(execute_with_runtime(runtime, filter, state.value, env))
  catch {
    err => Err(err)
  } noraise {
    result => result
  }
  match outcome {
    Ok(values) =>
      for value in values {
        if emit(path_eval_state(value, state.path.copy(), state.value_at_path)) {
          return true
        }
      }
    Err(err) => {
      for value in eval_error_prefix(err) {
        if emit(path_eval_state(value, state.path.copy(), state.value_at_path)) {
          return true
        }
      }
      raise eval_error_without_prefix(err)
    }
  }
  false
}

///|
fn path_eval_runtime_def(
  runtime : RuntimeContext,
  def_ : RuntimeDefinition,
  args : Array[Filter],
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
  emit : (PathEvalState) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let previous_definitions = runtime.current_definitions
  let expanded = lower_filter_def_call(def_.body, def_.params, args, def_.env)
  runtime.current_definitions = Some(def_)
  defer {
    runtime.current_definitions = previous_definitions
  }
  let next_outer : (PathEvalState) -> Bool raise EvalError = fn(
    value,
  ) raise EvalError {
    runtime.current_definitions = previous_definitions
    let stopped = emit(value)
    runtime.current_definitions = Some(def_)
    stopped
  }
  path_eval_states(runtime, expanded, state, env, bindings, next_outer)
}

///|
fn path_eval_recurse(
  runtime : RuntimeContext,
  next_filter : Filter,
  cond_filter : Filter?,
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
  emit : (PathEvalState) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let stack = [state]
  while stack.length() > 0 {
    let current = stack.pop().unwrap()
    if emit(current) {
      return true
    }
    let children = []
    ignore(
      path_eval_states(runtime, next_filter, current, env, bindings, fn(
        child,
      ) raise EvalError {
        match cond_filter {
          Some(cond) => {
            let conds = execute_with_runtime(runtime, cond, child.value, env)
            for cond_value in conds {
              if is_truthy(cond_value) {
                children.push(child)
              }
            }
          }
          None => children.push(child)
        }
        false
      }),
    )
    for i = children.length() - 1; i >= 0; i = i - 1 {
      stack.push(children[i])
    }
  }
  false
}

///|
fn path_eval_limit(
  runtime : RuntimeContext,
  args : Array[Filter],
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
  emit : (PathEvalState) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let counts = execute_with_runtime(runtime, args[0], state.value, env)
  let mut stopped = false
  for count_value in counts {
    match count_value {
      Number(n, _) =>
        if n != n || n < 0.0 {
          raise TypeError("limit doesn't support negative count")
        } else if n == 0.0 {
          ()
        } else if n == @double.infinity || n > int32_max_double {
          if path_eval_states(runtime, args[1], state, env, bindings, emit) {
            stopped = true
            break
          }
        } else {
          let max_count = n.ceil().to_int()
          let count = [0]
          let downstream_stopped = [false]
          ignore(
            path_eval_states(runtime, args[1], state, env, bindings, fn(
              value,
            ) raise EvalError {
              if count[0] >= max_count {
                return true
              }
              count[0] += 1
              if emit(value) {
                downstream_stopped[0] = true
                return true
              }
              count[0] >= max_count
            }),
          )
          if downstream_stopped[0] {
            stopped = true
            break
          }
        }
      _ => raise TypeError("count must be a number")
    }
  }
  stopped
}

///|
fn path_eval_skip(
  runtime : RuntimeContext,
  args : Array[Filter],
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
  emit : (PathEvalState) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let counts = execute_with_runtime(runtime, args[0], state.value, env)
  let mut stopped = false
  for count_value in counts {
    match count_value {
      Number(n, _) =>
        if n != n || n < 0.0 {
          raise TypeError("skip doesn't support negative count")
        } else if n == 0.0 {
          if path_eval_states(runtime, args[1], state, env, bindings, emit) {
            stopped = true
            break
          }
        } else if n == @double.infinity || n > int32_max_double {
          ignore(
            path_eval_states(runtime, args[1], state, env, bindings, fn(_) {
              false
            }),
          )
        } else {
          let skip_count = n.floor().to_int()
          let seen = [0]
          let downstream_stopped = [false]
          ignore(
            path_eval_states(runtime, args[1], state, env, bindings, fn(
              value,
            ) raise EvalError {
              let at = seen[0]
              seen[0] += 1
              if at < skip_count {
                false
              } else {
                if emit(value) {
                  downstream_stopped[0] = true
                  return true
                }
                false
              }
            }),
          )
          if downstream_stopped[0] {
            stopped = true
            break
          }
        }
      _ => raise TypeError("count must be a number")
    }
  }
  stopped
}

///|
fn path_eval_nth_stream(
  runtime : RuntimeContext,
  args : Array[Filter],
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
  emit : (PathEvalState) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let indexes = execute_with_runtime(runtime, args[0], state.value, env)
  let mut stopped = false
  for index_value in indexes {
    match index_value {
      Number(n, _) =>
        if n != n || n < 0.0 {
          raise TypeError("nth doesn't support negative indices")
        } else if n == @double.infinity || n > int32_max_double {
          ignore(
            path_eval_states(runtime, args[1], state, env, bindings, fn(_) {
              false
            }),
          )
        } else {
          let target = n.floor().to_int()
          let seen = [0]
          let downstream_stopped = [false]
          ignore(
            path_eval_states(runtime, args[1], state, env, bindings, fn(
              value,
            ) raise EvalError {
              let at = seen[0]
              seen[0] += 1
              if at == target {
                if emit(value) {
                  downstream_stopped[0] = true
                }
                return true
              }
              at > target
            }),
          )
          if downstream_stopped[0] {
            stopped = true
            break
          }
        }
      _ => raise TypeError("nth index must be a number")
    }
  }
  stopped
}

///|
fn path_eval_first(
  runtime : RuntimeContext,
  stream : Filter,
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
  emit : (PathEvalState) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let downstream_stopped = [false]
  ignore(
    path_eval_states(runtime, stream, state, env, bindings, fn(
      value,
    ) raise EvalError {
      downstream_stopped[0] = emit(value)
      true
    }),
  )
  downstream_stopped[0]
}

///|
fn path_eval_last(
  runtime : RuntimeContext,
  stream : Filter,
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
  emit : (PathEvalState) -> Bool raise EvalError,
) -> Bool raise EvalError {
  let last = [Value::null()]
  let seen = [false]
  ignore(
    path_eval_states(runtime, stream, state, env, bindings, fn(value) {
      seen[0] = true
      last[0] = value.value
      false
    }),
  )
  if seen[0] {
    emit(path_eval_state(last[0], state.path.copy(), state.value_at_path))
  } else {
    false
  }
}

///|
fn path_eval_as_bound(
  runtime : RuntimeContext,
  body : Filter,
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
  emit : (PathEvalState) -> Bool raise EvalError,
  name : String,
  bound : Value,
  bound_state : PathEvalState?,
) -> Bool raise EvalError {
  let previous = env_bind_temp(env, name, bound)
  let previous_binding = match bound_state {
    Some(value) => {
      let old = bindings.get(name)
      bindings[name] = value
      old
    }
    None => {
      let old = bindings.get(name)
      bindings.remove(name)
      old
    }
  }
  defer {
    env_restore_temp(env, name, previous)
    match previous_binding {
      Some(value) => bindings[name] = value
      None => bindings.remove(name)
    }
  }
  path_eval_states(runtime, body, state, env, bindings, emit)
}

///|
fn path_eval_states(
  runtime : RuntimeContext,
  filter : Filter,
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
  emit : (PathEvalState) -> Bool raise EvalError,
) -> Bool raise EvalError {
  match filter {
    Identity => emit(state)
    Empty => false
    Pipe(left, right) =>
      path_eval_states(runtime, left, state, env, bindings, fn(
        left_state,
      ) raise EvalError {
        path_eval_states(runtime, right, left_state, env, bindings, emit)
      })
    Comma(left, right) =>
      if path_eval_states(runtime, left, state, env, bindings, emit) {
        true
      } else {
        path_eval_states(runtime, right, state, env, bindings, emit)
      }
    Scope(defs, body) => {
      let previous_definitions = runtime.current_definitions
      let scoped = append_runtime_definitions(previous_definitions, defs, env)
      runtime.current_definitions = scoped
      defer {
        runtime.current_definitions = previous_definitions
      }
      let next_outer : (PathEvalState) -> Bool raise EvalError = fn(
        value,
      ) raise EvalError {
        runtime.current_definitions = previous_definitions
        let stopped = emit(value)
        runtime.current_definitions = scoped
        stopped
      }
      path_eval_states(runtime, body, state, env, bindings, next_outer)
    }
    Field(name) => path_emit_states(path_field_state(state, name, false), emit)
    FieldOpt(name) =>
      path_emit_states(path_field_state(state, name, true), emit)
    Index(index) =>
      path_emit_states(path_index_state(state, index, false), emit)
    IndexOpt(index) =>
      path_emit_states(path_index_state(state, index, true), emit)
    Slice(start, end) =>
      path_emit_states(path_slice_state(state, start, end, false), emit)
    SliceOpt(start, end) =>
      path_emit_states(path_slice_state(state, start, end, true), emit)
    Iter => path_emit_states(path_iter_state(state, false), emit)
    IterOpt => path_emit_states(path_iter_state(state, true), emit)
    Recurse =>
      path_eval_recurse(
        runtime,
        Filter::iter_opt(),
        None,
        state,
        env,
        bindings,
        emit,
      )
    Builtin(name) =>
      match find_runtime_definition(runtime.current_definitions, name, 0) {
        Some(def_) =>
          path_eval_runtime_def(runtime, def_, [], state, env, bindings, emit)
        None =>
          match name {
            "first" => path_emit_states(path_index_state(state, 0, false), emit)
            "last" => path_emit_states(path_index_state(state, -1, false), emit)
            "recurse" =>
              path_eval_recurse(
                runtime,
                Filter::iter_opt(),
                None,
                state,
                env,
                bindings,
                emit,
              )
            "empty" => false
            _ => path_fallback_eval(runtime, filter, state, env, emit)
          }
      }
    Call(name, args) =>
      match
        find_runtime_definition(
          runtime.current_definitions,
          name,
          args.length(),
        ) {
        Some(def_) =>
          path_eval_runtime_def(runtime, def_, args, state, env, bindings, emit)
        None =>
          match name {
            "getpath" if args.length() == 1 => {
              let out = []
              let paths = execute_with_runtime(
                runtime,
                args[0],
                state.value,
                env,
              )
              for path in paths {
                for next_state in path_getpath_states(state, path) {
                  out.push(next_state)
                }
              }
              path_emit_states(out, emit)
            }
            "select" if args.length() == 1 => {
              let conds = execute_with_runtime(
                runtime,
                args[0],
                state.value,
                env,
              )
              let mut stopped = false
              for cond_value in conds {
                if is_truthy(cond_value) {
                  if emit(state) {
                    stopped = true
                    break
                  }
                }
              }
              stopped
            }
            "_slice" if args.length() == 2 => {
              let starts = execute_with_runtime(
                runtime,
                args[0],
                state.value,
                env,
              )
              let ends = execute_with_runtime(
                runtime,
                args[1],
                state.value,
                env,
              )
              let out = []
              for start_value in starts {
                for end_value in ends {
                  let bounds = slice_bounds_value(start_value, end_value)
                  for next_state in path_raw_step_state(state, bounds) {
                    out.push(next_state)
                  }
                }
              }
              path_emit_states(out, emit)
            }
            "recurse" if args.length() == 0 =>
              path_eval_recurse(
                runtime,
                Filter::iter_opt(),
                None,
                state,
                env,
                bindings,
                emit,
              )
            "recurse" if args.length() >= 1 && args.length() <= 2 => {
              let cond_filter = if args.length() == 2 {
                Some(args[1])
              } else {
                None
              }
              path_eval_recurse(
                runtime,
                args[0],
                cond_filter,
                state,
                env,
                bindings,
                emit,
              )
            }
            "first" if args.length() == 1 =>
              path_eval_first(runtime, args[0], state, env, bindings, emit)
            "last" if args.length() == 1 =>
              path_eval_last(runtime, args[0], state, env, bindings, emit)
            "limit" if args.length() == 2 =>
              path_eval_limit(runtime, args, state, env, bindings, emit)
            "skip" if args.length() == 2 =>
              path_eval_skip(runtime, args, state, env, bindings, emit)
            "nth" if args.length() == 1 => {
              let keys = execute_with_runtime(
                runtime,
                args[0],
                state.value,
                env,
              )
              let out = []
              for key in keys {
                for next_state in path_dynamic_index_state(state, key) {
                  out.push(next_state)
                }
              }
              path_emit_states(out, emit)
            }
            "nth" if args.length() == 2 =>
              path_eval_nth_stream(runtime, args, state, env, bindings, emit)
            _ => path_fallback_eval(runtime, filter, state, env, emit)
          }
      }
    Var(name) =>
      match bindings.get(name) {
        Some(bound_state) => emit(bound_state)
        None =>
          match env.get(name) {
            Some(value) => {
              let next = path_eval_state(
                value,
                state.path.copy(),
                state.value_at_path,
              )
              emit(next)
            }
            None => path_fallback_eval(runtime, filter, state, env, emit)
          }
      }
    As(value, name, body) =>
      if name.has_prefix("__jqx_as_") {
        let bound_states = []
        let path_eval_result : Result[Array[PathEvalState], EvalError] = try
          Ok(
            {
              let out = []
              ignore(
                path_eval_states(runtime, value, state, env, bindings, fn(
                  bound_state,
                ) {
                  out.push(bound_state)
                  false
                }),
              )
              out
            },
          )
        catch {
          err => Err(err)
        } noraise {
          result => result
        }
        match path_eval_result {
          Ok(states) =>
            for bound_state in states {
              bound_states.push(bound_state)
            }
          Err(_) => {
            let values = execute_with_runtime(runtime, value, state.value, env)
            for value in values {
              bound_states.push(
                path_eval_state(value, state.path.copy(), state.value_at_path),
              )
            }
          }
        }
        let mut stopped = false
        for bound_state in bound_states {
          if path_eval_as_bound(
              runtime,
              body,
              state,
              env,
              bindings,
              emit,
              name,
              bound_state.value,
              Some(bound_state),
            ) {
            stopped = true
            break
          }
        }
        stopped
      } else {
        let values = execute_with_runtime(runtime, value, state.value, env)
        let mut stopped = false
        for bound in values {
          if path_eval_as_bound(
              runtime,
              body,
              state,
              env,
              bindings,
              emit,
              name,
              bound,
              None,
            ) {
            stopped = true
            break
          }
        }
        stopped
      }
    Label(name, body) => {
      let label_id = runtime_alloc_label_id(runtime)
      runtime.label_stack.push((name, label_id))
      defer {
        let _ = runtime.label_stack.pop()
      }
      let downstream_error : Array[EvalError?] = [None]
      let emit_guarded : (PathEvalState) -> Bool raise EvalError = fn(value) {
        path_emit_downstream_guarded(emit, downstream_error, value)
      }
      let stopped = try
        path_eval_states(runtime, body, state, env, bindings, emit_guarded)
      catch {
        err =>
          match err {
            BreakSignal(target, values) =>
              if target == name {
                let mut stop = false
                for value in values {
                  if emit_guarded(
                      path_eval_state(
                        value,
                        state.path.copy(),
                        state.value_at_path,
                      ),
                    ) {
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
    Break(name) => raise BreakSignal(name, [])
    Try(inner) => {
      let downstream_error : Array[EvalError?] = [None]
      let emit_guarded : (PathEvalState) -> Bool raise EvalError = fn(value) {
        path_emit_downstream_guarded(emit, downstream_error, value)
      }
      let stopped = try
        path_eval_states(runtime, inner, state, env, bindings, emit_guarded)
      catch {
        err =>
          match err {
            BreakSignal(name, values) => raise BreakSignal(name, values)
            HaltSignal(code, message, values) =>
              raise HaltSignal(code, message, values)
            _ => {
              let mut stop = false
              for value in eval_error_prefix(err) {
                if emit_guarded(
                    path_eval_state(
                      value,
                      state.path.copy(),
                      state.value_at_path,
                    ),
                  ) {
                  stop = true
                  break
                }
              }
              stop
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
    TryCatch(inner, handler) =>
      path_eval_try_catch_stage(
        runtime, inner, handler, state, env, bindings, emit, false,
      )
    TryCatchNoBreak(inner, handler) =>
      path_eval_try_catch_stage(
        runtime, inner, handler, state, env, bindings, emit, true,
      )
    Reduce(source, name, init, update) => {
      let init_states = []
      ignore(
        path_eval_states(runtime, init, state, env, bindings, fn(init_state) {
          init_states.push(init_state)
          false
        }),
      )
      for init_state in init_states {
        let acc = [init_state.value]
        let source_state = path_eval_state(
          state.value,
          init_state.path.copy(),
          init_state.value_at_path,
        )
        ignore(
          path_eval_states(runtime, source, source_state, env, bindings, fn(
            item_state,
          ) raise EvalError {
            let previous = env_bind_temp(env, name, item_state.value)
            defer env_restore_temp(env, name, previous)
            let update_state = path_eval_state(
              acc[0],
              item_state.path.copy(),
              item_state.value_at_path,
            )
            let seen = [false]
            let last = [Value::null()]
            ignore(
              path_eval_states(runtime, update, update_state, env, bindings, fn(
                updated_state,
              ) {
                seen[0] = true
                last[0] = updated_state.value
                false
              }),
            )
            if seen[0] {
              acc[0] = last[0]
            } else {
              acc[0] = Value::null()
            }
            false
          }),
        )
        let final_state = path_eval_state(
          acc[0],
          init_state.path.copy(),
          init_state.value_at_path,
        )
        if emit(final_state) {
          return true
        }
      }
      false
    }
    Foreach(source, name, init, update, extract) => {
      let init_states = []
      ignore(
        path_eval_states(runtime, init, state, env, bindings, fn(init_state) {
          init_states.push(init_state)
          false
        }),
      )
      for init_state in init_states {
        let current = [init_state]
        let source_state = path_eval_state(
          state.value,
          init_state.path.copy(),
          init_state.value_at_path,
        )
        let stopped_flag = [false]
        let stopped_outer = path_eval_states(
          runtime,
          source,
          source_state,
          env,
          bindings,
          fn(item_state) raise EvalError {
            let previous = env_bind_temp(env, name, item_state.value)
            defer env_restore_temp(env, name, previous)
            let update_state = path_eval_state(
              current[0].value,
              item_state.path.copy(),
              item_state.value_at_path,
            )
            let updated_states = []
            ignore(
              path_eval_states(runtime, update, update_state, env, bindings, fn(
                state,
              ) {
                updated_states.push(state)
                false
              }),
            )
            if updated_states.length() > 0 {
              current[0] = updated_states[updated_states.length() - 1]
            } else {
              current[0] = path_eval_state(
                Value::null(),
                init_state.path.copy(),
                init_state.value_at_path,
              )
            }
            for updated_state in updated_states {
              if path_eval_states(
                  runtime, extract, updated_state, env, bindings, emit,
                ) {
                stopped_flag[0] = true
                return true
              }
            }
            false
          },
        )
        if stopped_flag[0] || stopped_outer {
          return true
        }
      }
      false
    }
    IfElse(cond, then_branch, else_branch) => {
      let conds = execute_with_runtime(runtime, cond, state.value, env)
      let mut stopped = false
      for cond_value in conds {
        let branch = if is_truthy(cond_value) {
          then_branch
        } else {
          else_branch
        }
        if path_eval_states(runtime, branch, state, env, bindings, emit) {
          stopped = true
          break
        }
      }
      stopped
    }
    Fallback(left, right) => {
      let seen_truthy = [false]
      let stopped = path_eval_states(runtime, left, state, env, bindings, fn(
        value,
      ) raise EvalError {
        if is_truthy(value.value) {
          seen_truthy[0] = true
          emit(value)
        } else {
          false
        }
      })
      if stopped {
        true
      } else if seen_truthy[0] {
        false
      } else {
        path_eval_states(runtime, right, state, env, bindings, emit)
      }
    }
    _ => path_fallback_eval(runtime, filter, state, env, emit)
  }
}

///|
fn path_expression(
  runtime : RuntimeContext,
  filter : Filter,
  input : Value,
  env : Map[String, Value],
) -> Array[Value] raise EvalError {
  let out = []
  let emit : (PathEvalState) -> Bool raise EvalError = fn(
    state,
  ) raise EvalError {
    if !path_intact(state) {
      raise TypeError(
        "Invalid path expression with result " + state.value.to_json_string(),
      )
    }
    out.push(Value::array(path_steps_to_value(state.path)))
    false
  }
  ignore(
    path_eval_states(
      runtime,
      filter,
      path_eval_state(input, [], input),
      env,
      Map([]),
      emit,
    ),
  )
  out
}
