///|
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
  valid : Bool
}

///|
fn path_eval_state(
  value : Value,
  path : Array[PathStep],
  valid : Bool,
) -> PathEvalState {
  { value, path, valid, }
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
fn path_fallback_states(
  runtime : RuntimeContext,
  filter : Filter,
  state : PathEvalState,
  env : Map[String, Value],
) -> Array[PathEvalState] raise EvalError {
  let values = execute_with_runtime(runtime, filter, state.value, env)
  let out = []
  for value in values {
    out.push(path_eval_state(value, state.path.copy(), false))
  }
  out
}

///|
fn path_field_state(
  state : PathEvalState,
  name : String,
  optional : Bool,
) -> Array[PathEvalState] raise EvalError {
  if !state.valid {
    raise TypeError(
      path_invalid_access_message(
        Value::string(name).to_json_string(),
        state.value,
      ),
    )
  }
  let next_path = path_with_segment(state.path, Key(name))
  match state.value {
    Object(o) =>
      match o.get(name) {
        Some(v) => [path_eval_state(v, next_path, true)]
        None => [path_eval_state(Value::null(), next_path, true)]
      }
    JNull => [path_eval_state(Value::null(), next_path, true)]
    _ =>
      if optional {
        []
      } else {
        index_type_error(state.value, Value::string(name))
      }
  }
}

///|
fn path_index_state(
  state : PathEvalState,
  index : Int32,
  optional : Bool,
) -> Array[PathEvalState] raise EvalError {
  if !state.valid {
    raise TypeError(path_invalid_access_message(index.to_string(), state.value))
  }
  let next_path = path_with_segment(state.path, Index(index))
  match state.value {
    Array(a) => {
      let resolved = if index < 0 { a.length() + index } else { index }
      if resolved >= 0 && resolved < a.length() {
        [path_eval_state(a[resolved], next_path, true)]
      } else {
        [path_eval_state(Value::null(), next_path, true)]
      }
    }
    JNull => [path_eval_state(Value::null(), next_path, true)]
    _ =>
      if optional {
        []
      } else {
        index_type_error(state.value, Value::number(index.to_double()))
      }
  }
}

///|
fn path_slice_state(
  state : PathEvalState,
  start : Int32?,
  end : Int32?,
  optional : Bool,
) -> Array[PathEvalState] raise EvalError {
  if !state.valid {
    raise TypeError(
      "Invalid path expression with result " + state.value.to_json_string(),
    )
  }
  let path = path_with_segment(state.path, Slice(start, end))
  execute_slice(start, end, state.value, optional~).map(value => {
    path_eval_state(value, path, true)
  })
}

///|
fn path_iter_state(
  state : PathEvalState,
  optional : Bool,
) -> Array[PathEvalState] raise EvalError {
  if !state.valid {
    raise TypeError(path_invalid_iter_message(state.value))
  }
  match state.value {
    Array(a) => {
      let out = []
      for i in 0..<a.length() {
        let next_path = path_with_segment(state.path, Index(i))
        out.push(path_eval_state(a[i], next_path, true))
      }
      out
    }
    Object(o) => {
      let out = []
      for kv in object_entries_in_order(o) {
        let next_path = path_with_segment(state.path, Key(kv.0))
        out.push(path_eval_state(kv.1, next_path, true))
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
fn append_recurse_path_states(
  value : Value,
  path : Array[PathStep],
  out : Array[PathEvalState],
) -> Unit {
  let stack : Array[(Value, Array[PathStep])] = [(value, path)]
  while stack.length() > 0 {
    match stack.pop() {
      Some((v, p)) => {
        out.push(path_eval_state(v, p, true))
        match v {
          Object(o) => {
            let entries = object_entries_in_order(o)
            for i = entries.length() - 1; i >= 0; i = i - 1 {
              let kv = entries[i]
              stack.push((kv.1, path_with_segment(p, Key(kv.0))))
            }
          }
          Array(a) =>
            for i = a.length() - 1; i >= 0; i = i - 1 {
              stack.push((a[i], path_with_segment(p, Index(i))))
            }
          _ => ()
        }
      }
      None => ()
    }
  }
}

///|
fn path_raw_step_state(
  state : PathEvalState,
  value : Value,
) -> Array[PathEvalState] raise EvalError {
  if !state.valid {
    raise TypeError(
      path_invalid_access_message(value.to_json_string(), state.value),
    )
  }
  let next_value = jv_get_value(state.value, value)
  [path_eval_state(next_value, path_with_segment(state.path, Raw(value)), true)]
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
fn path_as_value_states(
  runtime : RuntimeContext,
  value : Filter,
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
) -> Array[PathEvalState] raise EvalError {
  try
    path_filter_state_with_bindings(runtime, value, state, env, bindings)
  catch {
    _ => {
      let out = []
      let values = execute_with_runtime(runtime, value, state.value, env)
      for v in values {
        out.push(path_eval_state(v, state.path.copy(), false))
      }
      out
    }
  } noraise {
    states => states
  }
}

///|
fn path_binding_bind_temp(
  bindings : Map[String, PathEvalState],
  name : String,
  value : PathEvalState,
) -> PathEvalState? {
  let previous = bindings.get(name)
  bindings[name] = value
  previous
}

///|
fn path_binding_restore_temp(
  bindings : Map[String, PathEvalState],
  name : String,
  previous : PathEvalState?,
) -> Unit {
  match previous {
    Some(value) => bindings[name] = value
    None => bindings.remove(name)
  }
}

///|
priv struct PathDefEnvBinding {
  name : String
  previous : Value?
}

///|
fn path_bind_runtime_def_env(
  env : Map[String, Value],
  def_env : Map[String, Value],
) -> Array[PathDefEnvBinding] {
  let saved = []
  for binding in def_env {
    if !binding.0.has_prefix("__jqx_as_") {
      let previous = env_bind_temp(env, binding.0, binding.1)
      saved.push({ name: binding.0, previous, })
    }
  }
  saved
}

///|
fn path_restore_runtime_def_env(
  env : Map[String, Value],
  saved : Array[PathDefEnvBinding],
) -> Unit {
  for i in 0..<saved.length() {
    let idx = saved.length() - 1 - i
    let binding = saved[idx]
    env_restore_temp(env, binding.name, binding.previous)
  }
}

///|
fn path_eval_runtime_def_no_args(
  runtime : RuntimeContext,
  def_ : RuntimeDefinition,
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
) -> Array[PathEvalState] raise EvalError {
  let previous_definitions = runtime.current_definitions
  runtime.current_definitions = Some(def_)
  let saved_env = path_bind_runtime_def_env(env, def_.env)
  defer {
    path_restore_runtime_def_env(env, saved_env)
    runtime.current_definitions = previous_definitions
  }
  path_filter_state_with_bindings(runtime, def_.body, state, env, bindings)
}

///|
fn path_filter_state_with_bindings(
  runtime : RuntimeContext,
  filter : Filter,
  state : PathEvalState,
  env : Map[String, Value],
  bindings : Map[String, PathEvalState],
) -> Array[PathEvalState] raise EvalError {
  match filter {
    Identity => [state]
    Pipe(left, right) => {
      let out = []
      for
        left_state in path_filter_state_with_bindings(
          runtime, left, state, env, bindings,
        ) {
        for
          right_state in path_filter_state_with_bindings(
            runtime, right, left_state, env, bindings,
          ) {
          out.push(right_state)
        }
      }
      out
    }
    Comma(left, right) => {
      let out = path_filter_state_with_bindings(
        runtime, left, state, env, bindings,
      )
      for
        right_state in path_filter_state_with_bindings(
          runtime, right, state, env, bindings,
        ) {
        out.push(right_state)
      }
      out
    }
    Builtin(name) =>
      match find_runtime_definition(runtime.current_definitions, name, 0) {
        Some(def_) =>
          path_eval_runtime_def_no_args(runtime, def_, state, env, bindings)
        None => path_fallback_states(runtime, filter, state, env)
      }
    Var(name) =>
      match bindings.get(name) {
        Some(bound_state) => [bound_state]
        None => path_fallback_states(runtime, filter, state, env)
      }
    As(value, name, body) => {
      let out = []
      let values = path_as_value_states(runtime, value, state, env, bindings)
      for v in values {
        let previous_env = env_bind_temp(env, name, v.value)
        let previous_binding = path_binding_bind_temp(bindings, name, v)
        let body_states = {
          defer {
            env_restore_temp(env, name, previous_env)
            path_binding_restore_temp(bindings, name, previous_binding)
          }
          path_filter_state_with_bindings(runtime, body, state, env, bindings)
        }
        for body_state in body_states {
          out.push(body_state)
        }
      }
      out
    }
    TryCatch(left, right) =>
      try
        path_filter_state_with_bindings(runtime, left, state, env, bindings)
      catch {
        _ =>
          path_filter_state_with_bindings(runtime, right, state, env, bindings)
      } noraise {
        states => states
      }
    Try(inner) =>
      try
        path_filter_state_with_bindings(runtime, inner, state, env, bindings)
      catch {
        _ => []
      } noraise {
        states => states
      }
    Field(name) => path_field_state(state, name, false)
    FieldOpt(name) => path_field_state(state, name, true)
    Index(index) => path_index_state(state, index, false)
    IndexOpt(index) => path_index_state(state, index, true)
    Slice(start, end) => path_slice_state(state, start, end, false)
    SliceOpt(start, end) => path_slice_state(state, start, end, true)
    Iter => path_iter_state(state, false)
    IterOpt => path_iter_state(state, true)
    Recurse => {
      if !state.valid {
        raise TypeError(path_invalid_iter_message(state.value))
      }
      let out = []
      append_recurse_path_states(state.value, state.path, out)
      out
    }
    Call("getpath", args) =>
      if args.length() != 1 {
        raise UnknownFunction("getpath")
      } else {
        let out = []
        let path_values = execute_with_runtime(
          runtime,
          args[0],
          state.value,
          env,
        )
        for path in path_values {
          for next_state in path_getpath_states(state, path) {
            out.push(next_state)
          }
        }
        out
      }
    Call("select", args) =>
      if args.length() != 1 {
        raise UnknownFunction("select")
      } else if execute_to_bool(runtime, args[0], state.value, env) {
        [state]
      } else {
        []
      }
    Call("_slice", args) =>
      if args.length() != 2 {
        raise UnknownFunction("_slice")
      } else {
        let starts = execute_with_runtime(runtime, args[0], state.value, env)
        let ends = execute_with_runtime(runtime, args[1], state.value, env)
        let out = []
        for start_value in starts {
          for end_value in ends {
            let bounds = slice_bounds_value(start_value, end_value)
            for next_state in path_raw_step_state(state, bounds) {
              out.push(next_state)
            }
          }
        }
        out
      }
    Call(name, args) =>
      if args.length() == 0 {
        match find_runtime_definition(runtime.current_definitions, name, 0) {
          Some(def_) =>
            path_eval_runtime_def_no_args(runtime, def_, state, env, bindings)
          None => path_fallback_states(runtime, filter, state, env)
        }
      } else {
        path_fallback_states(runtime, filter, state, env)
      }
    Empty => []
    _ => path_fallback_states(runtime, filter, state, env)
  }
}

///|
fn path_filter_state(
  runtime : RuntimeContext,
  filter : Filter,
  state : PathEvalState,
  env : Map[String, Value],
) -> Array[PathEvalState] raise EvalError {
  path_filter_state_with_bindings(runtime, filter, state, env, Map([]))
}

///|
fn path_expression(
  runtime : RuntimeContext,
  filter : Filter,
  input : Value,
  env : Map[String, Value],
) -> Array[Value] raise EvalError {
  let states = path_filter_state(
    runtime,
    filter,
    path_eval_state(input, [], true),
    env,
  )
  let out = []
  for state in states {
    if !state.valid {
      raise TypeError(
        "Invalid path expression with result " + state.value.to_json_string(),
      )
    }
    out.push(Value::array(path_steps_to_value(state.path)))
  }
  out
}
