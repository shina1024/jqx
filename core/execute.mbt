///|
/// Minimal jq evaluator (streaming outputs as Array[Value])
///
/// Supported filters:
/// - Identity: .
/// - Pipe: a | b
/// - Comma: a, b
/// - Field: .foo
/// - Index: .[n]
/// - Iter: .[]
/// - Literal JSON values

///|
#derive(Eq, Debug)
pub suberror EvalError {
  TypeError(String)
  Thrown(Value)
  UnknownFunction(String)
  UnknownVariable(String)
  BreakSignal(String, Array[Value])
  HaltSignal(Int32, Value, Array[Value])
  Partial(Array[Value], Value, String)
}

///|
pub impl Show for EvalError with fn output(self, logger) {
  match self {
    TypeError(msg) => logger.write_string(msg)
    Thrown(value) =>
      match value {
        String(s) => logger.write_string(s)
        _ =>
          logger
          ..write_string("(not a string): ")
          .write_string(value.to_json_string())
      }
    UnknownFunction(name) => logger.write_string("Unknown function: " + name)
    UnknownVariable(name) => logger.write_string("Unknown variable: $" + name)
    BreakSignal(name, _) => logger.write_string("break $" + name)
    HaltSignal(code, _, _) =>
      logger.write_string("halt with status " + code.to_string())
    Partial(_, _, message) => logger.write_string(message)
  }
}

///|
fn eval_error_to_message(err : EvalError) -> String {
  match err {
    BreakSignal(name, _) => "break $" + name
    Partial(_, _, message) => message
    _ => Show::to_string(err)
  }
}

///|
fn eval_error_prefix(err : EvalError) -> Array[Value] {
  match err {
    BreakSignal(_, values) | HaltSignal(_, _, values) => values.copy()
    Partial(values, _, _) => values.copy()
    _ => []
  }
}

///|
fn eval_error_to_catch_input(err : EvalError) -> Value {
  match err {
    BreakSignal(name, _) => Value::string("break $" + name)
    Partial(_, catch_input, _) => catch_input
    Thrown(value) => value
    _ => Value::string(eval_error_to_message(err))
  }
}

///|
pub fn eval_error_outputs(err : EvalError) -> Array[Value] {
  eval_error_prefix(err)
}

///|
pub fn eval_error_message(err : EvalError) -> String {
  eval_error_to_message(err)
}

///|
fn append_json_values(out : Array[Value], values : Array[Value]) -> Unit {
  for v in values {
    out.push(v)
  }
}

///|
fn env_bind_temp(
  env : Map[String, Value],
  name : String,
  value : Value,
) -> Value? {
  let previous = env.get(name)
  env[name] = value
  previous
}

///|
fn env_restore_temp(
  env : Map[String, Value],
  name : String,
  previous : Value?,
) -> Unit {
  match previous {
    Some(value) => env[name] = value
    None => env.remove(name)
  }
}

///|
fn[T] raise_with_prefix(
  prefix : Array[Value],
  err : EvalError,
) -> T raise EvalError {
  match err {
    BreakSignal(name, values) => {
      let merged = prefix.copy()
      append_json_values(merged, values)
      raise BreakSignal(name, merged)
    }
    HaltSignal(code, message, values) => {
      let merged = prefix.copy()
      append_json_values(merged, values)
      raise HaltSignal(code, message, merged)
    }
    _ => ()
  }
  if prefix.length() == 0 {
    raise err
  }
  let merged = prefix.copy()
  append_json_values(merged, eval_error_prefix(err))
  raise Partial(
    merged,
    eval_error_to_catch_input(err),
    eval_error_to_message(err),
  )
}

///|
fn eval_error_without_prefix(err : EvalError) -> EvalError {
  match err {
    BreakSignal(name, _) => BreakSignal(name, [])
    HaltSignal(code, message, _) => HaltSignal(code, message, [])
    Partial(_, catch_input, message) => Partial([], catch_input, message)
    _ => err
  }
}

///|
fn append_recurse_values(input : Value, out : Array[Value]) -> Unit {
  let stack = [input]
  while stack.length() > 0 {
    let value = stack.pop().unwrap()
    out.push(value)
    match value {
      Object(o) => {
        let entries = object_entries_in_order(o)
        for i = entries.length() - 1; i >= 0; i = i - 1 {
          stack.push(entries[i].1)
        }
      }
      Array(a) =>
        for i = a.length() - 1; i >= 0; i = i - 1 {
          stack.push(a[i])
        }
      _ => ()
    }
  }
}

///|
fn is_ascii_ws(ch : Char) -> Bool {
  ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

///|
fn trim_ascii_ws(s : String) -> String {
  let mut start = 0
  let mut end = s.length()
  while start < end &&
        is_ascii_ws(s.unsafe_get(start).to_int().unsafe_to_char()) {
    start += 1
  }
  while end > start &&
        is_ascii_ws(s.unsafe_get(end - 1).to_int().unsafe_to_char()) {
    end -= 1
  }
  s.exact_view(start~, end~).to_owned()
}

///|
fn fromjson_fallback_token(s : String) -> Value? {
  let t = ascii_downcase_string(trim_ascii_ws(s))
  match t {
    "nan" | "+nan" | "-nan" =>
      Some(Value::number(@double.infinity - @double.infinity))
    "inf" | "+inf" | "infinity" | "+infinity" =>
      Some(Value::number(@double.infinity))
    "-inf" | "-infinity" => Some(Value::number(@double.neg_infinity))
    _ => None
  }
}

///|
fn parse_fromjson_string(s : String) -> Value raise EvalError {
  let cleaned = strip_leading_bom(s).to_owned()
  try parse(cleaned) catch {
    err =>
      match fromjson_fallback_token(cleaned) {
        Some(v) => v
        None =>
          raise TypeError(Show::to_string(err) + " (while parsing '" + s + "')")
      }
  } noraise {
    j => j
  }
}

///|
priv struct RuntimeDefinition {
  name : String
  params : Array[String]
  body : Filter
  env : Map[String, Value]
  parent : RuntimeDefinition?
}

///|
priv struct RuntimeFilterClosure {
  name : String
  arg : Filter
  env : Map[String, Value]
  definitions : RuntimeDefinition?
  closures : RuntimeFilterClosure?
  parent : RuntimeFilterClosure?
}

///|
priv struct PendingTailCall {
  def_ : RuntimeDefinition
  args : Array[Filter]
  input : Value
  env : Map[String, Value]
  definitions : RuntimeDefinition?
  closures : RuntimeFilterClosure?
  owner_depth : Int32
}

///|
priv struct RuntimeContext {
  mut current_definitions : RuntimeDefinition?
  mut current_filter_closures : RuntimeFilterClosure?
  mut next_filter_closure_id : Int32
  mut next_label : Int32
  label_stack : Array[(String, Int32)]
  mut call_depth : Int32
  mut filter_closure_depth : Int32
  mut pending_tail_call : PendingTailCall?
  host : RuntimeHost
  mut input_next : (() -> Value? raise EvalError)?
  mut input_origin : (() -> (Value, Int32))?
}

///|
fn RuntimeContext::with_host(host : RuntimeHost) -> RuntimeContext {
  {
    current_definitions: None,
    current_filter_closures: None,
    next_filter_closure_id: 0,
    next_label: 0,
    label_stack: [],
    call_depth: 0,
    filter_closure_depth: 0,
    pending_tail_call: None,
    host,
    input_next: None,
    input_origin: None,
  }
}

///|
fn runtime_alloc_label_id(runtime : RuntimeContext) -> Int32 {
  let id = runtime.next_label
  runtime.next_label += 1
  id
}

///|
fn runtime_label_id(runtime : RuntimeContext, name : String) -> Int32? {
  for i = runtime.label_stack.length() - 1; i >= 0; i = i - 1 {
    let entry = runtime.label_stack[i]
    if entry.0 == name {
      return Some(entry.1)
    }
  }
  None
}

///|
fn runtime_break_catch_input(runtime : RuntimeContext, name : String) -> Value {
  match runtime_label_id(runtime, name) {
    Some(id) =>
      Value::object_from_entries([("__jq", Value::number(id.to_double()))])
    None => Value::string("break $" + name)
  }
}

///|
fn RuntimeContext::with_input_next_host(
  host : RuntimeHost,
  next_input : () -> Value? raise EvalError,
  input_origin : (() -> (Value, Int32))?,
) -> RuntimeContext {
  let runtime = RuntimeContext::with_host(host)
  runtime.input_next = Some(next_input)
  runtime.input_origin = input_origin
  runtime
}

///|
fn append_runtime_definitions(
  parent : RuntimeDefinition?,
  defs : Array[(String, Array[String], Filter)],
  env : Map[String, Value],
) -> RuntimeDefinition? {
  let mut out = parent
  for def_ in defs {
    out = Some({
      name: def_.0,
      params: def_.1,
      body: def_.2,
      env: clone_runtime_env(env),
      parent: out,
    })
  }
  out
}

///|
fn find_runtime_definition(
  scope : RuntimeDefinition?,
  name : String,
  arity : Int32,
) -> RuntimeDefinition? {
  match scope {
    Some(def_) =>
      if def_.name == name && def_.params.length() == arity {
        Some(def_)
      } else {
        find_runtime_definition(def_.parent, name, arity)
      }
    None => None
  }
}

///|
fn filter_param_needs_direct_inline(filter : Filter, name : String) -> Bool {
  match filter {
    Call("path", args) =>
      if args.length() == 1 {
        match args[0] {
          Builtin(n) if n == name => true
          Call(n, call_args) if n == name && call_args.length() == 0 => true
          _ => filter_param_needs_direct_inline(args[0], name)
        }
      } else {
        false
      }
    Pipe(left, right)
    | Comma(left, right)
    | Eq(left, right)
    | Neq(left, right)
    | Lt(left, right)
    | Lte(left, right)
    | Gt(left, right)
    | Gte(left, right)
    | And(left, right)
    | Or(left, right)
    | Add(left, right)
    | Sub(left, right)
    | Mul(left, right)
    | Div(left, right)
    | Mod(left, right)
    | Fallback(left, right) =>
      filter_param_needs_direct_inline(left, name) ||
      filter_param_needs_direct_inline(right, name)
    Not(inner) | Try(inner) => filter_param_needs_direct_inline(inner, name)
    TryCatch(inner, handler) | TryCatchNoBreak(inner, handler) =>
      filter_param_needs_direct_inline(inner, name) ||
      filter_param_needs_direct_inline(handler, name)
    As(value, _, body) =>
      filter_param_needs_direct_inline(value, name) ||
      filter_param_needs_direct_inline(body, name)
    Label(_, body) => filter_param_needs_direct_inline(body, name)
    Reduce(source, _, init, update) =>
      filter_param_needs_direct_inline(source, name) ||
      filter_param_needs_direct_inline(init, name) ||
      filter_param_needs_direct_inline(update, name)
    Foreach(source, _, init, update, extract) =>
      filter_param_needs_direct_inline(source, name) ||
      filter_param_needs_direct_inline(init, name) ||
      filter_param_needs_direct_inline(update, name) ||
      filter_param_needs_direct_inline(extract, name)
    Array(items) => {
      for item in items {
        if filter_param_needs_direct_inline(item, name) {
          return true
        }
      }
      false
    }
    Object(items) => {
      for item in items {
        if filter_param_needs_direct_inline(item.1, name) {
          return true
        }
      }
      false
    }
    IfElse(cond, then_branch, else_branch) =>
      filter_param_needs_direct_inline(cond, name) ||
      filter_param_needs_direct_inline(then_branch, name) ||
      filter_param_needs_direct_inline(else_branch, name)
    Scope(local_defs, body) => {
      for def_ in local_defs {
        if filter_param_needs_direct_inline(def_.2, name) {
          return true
        }
      }
      filter_param_needs_direct_inline(body, name)
    }
    Call(_, args) => {
      for arg in args {
        if filter_param_needs_direct_inline(arg, name) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
fn clone_runtime_env(env : Map[String, Value]) -> Map[String, Value] {
  let out = Map([])
  for kv in env {
    out[kv.0] = kv.1
  }
  out
}

///|
fn fresh_filter_closure_name(runtime : RuntimeContext) -> String {
  let id = runtime.next_filter_closure_id
  runtime.next_filter_closure_id += 1
  "__jqx_filter_param_" + id.to_string()
}

///|
priv struct RuntimeFilterClosureSeed {
  name : String
  arg : Filter
  env : Map[String, Value]
  definitions : RuntimeDefinition?
  closures : RuntimeFilterClosure?
}

///|
fn append_runtime_filter_closures(
  parent : RuntimeFilterClosure?,
  seeds : Array[RuntimeFilterClosureSeed],
) -> RuntimeFilterClosure? {
  let mut out = parent
  for seed in seeds {
    out = Some({
      name: seed.name,
      arg: seed.arg,
      env: seed.env,
      definitions: seed.definitions,
      closures: seed.closures,
      parent: out,
    })
  }
  out
}

///|
fn find_runtime_filter_closure(
  scope : RuntimeFilterClosure?,
  name : String,
) -> RuntimeFilterClosure? {
  match scope {
    Some(closure) =>
      if closure.name == name {
        Some(closure)
      } else {
        find_runtime_filter_closure(closure.parent, name)
      }
    None => None
  }
}

///|
fn filter_closure_ref_name(filter : Filter) -> String? {
  match filter {
    Builtin(name) => Some(name)
    Call(name, args) if args.length() == 0 => Some(name)
    _ => None
  }
}

///|
fn eval_runtime_filter_closure(
  runtime : RuntimeContext,
  closure : RuntimeFilterClosure,
  input : Value,
  next : (Value) -> Bool raise EvalError,
  tail~ : Bool = false,
  once~ : Bool = true,
) -> Bool raise EvalError {
  if runtime.filter_closure_depth >= runtime.host.max_call_depth {
    raise TypeError("Function call depth exceeded")
  }
  let previous_closure_depth = runtime.filter_closure_depth
  runtime.filter_closure_depth = previous_closure_depth + 1
  defer {
    runtime.filter_closure_depth = previous_closure_depth
  }
  let previous_definitions = runtime.current_definitions
  let prev_closures = runtime.current_filter_closures
  runtime.current_definitions = closure.definitions
  runtime.current_filter_closures = closure.closures
  defer {
    runtime.current_definitions = previous_definitions
    runtime.current_filter_closures = prev_closures
  }
  let next_outer : (Value) -> Bool raise EvalError = fn(value) raise EvalError {
    runtime.current_definitions = previous_definitions
    runtime.current_filter_closures = prev_closures
    let stopped = next(value)
    runtime.current_definitions = closure.definitions
    runtime.current_filter_closures = closure.closures
    stopped
  }
  eval_filter(
    runtime,
    closure.arg,
    input,
    clone_runtime_env(closure.env),
    next_outer,
    tail~,
    once~,
  )
}

///|
fn eval_runtime_def_call(
  runtime : RuntimeContext,
  def_ : RuntimeDefinition,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
) -> Bool raise EvalError {
  if runtime.call_depth >= runtime.host.max_call_depth {
    raise TypeError("Function call depth exceeded")
  }
  let previous_call_depth = runtime.call_depth
  let loop_depth = previous_call_depth + 1
  runtime.call_depth = loop_depth
  let previous_definitions = runtime.current_definitions
  let prev_closures = runtime.current_filter_closures
  defer {
    runtime.call_depth = previous_call_depth
    runtime.current_definitions = previous_definitions
    runtime.current_filter_closures = prev_closures
    match runtime.pending_tail_call {
      Some(pending) if pending.owner_depth == loop_depth =>
        runtime.pending_tail_call = None
      _ => ()
    }
  }
  let mut current_def = def_
  let mut current_args = args
  let mut current_input = input
  let mut current_env = env
  let mut call_site_definitions = previous_definitions
  let mut call_site_closures = prev_closures
  let mut tail_steps = 0
  while true {
    let closure_args = []
    let closure_seeds = []
    for i in 0..<current_def.params.length() {
      let param = current_def.params[i]
      if def_param_is_value(param) {
        closure_args.push(current_args[i])
      } else if filter_param_needs_direct_inline(
          current_def.body,
          def_param_name(param),
        ) {
        closure_args.push(current_args[i])
      } else {
        let reused = match filter_closure_ref_name(current_args[i]) {
          Some(name) =>
            find_runtime_filter_closure(call_site_closures, name) is Some(_)
          None => false
        }
        if reused {
          closure_args.push(current_args[i])
        } else {
          let closure_name = fresh_filter_closure_name(runtime)
          closure_args.push(Filter::builtin(closure_name))
          closure_seeds.push({
            name: closure_name,
            arg: current_args[i],
            env: clone_runtime_env(current_env),
            definitions: call_site_definitions,
            closures: call_site_closures,
          })
        }
      }
    }
    let expanded = lower_filter_def_call(
      current_def.body,
      current_def.params,
      closure_args,
      current_def.env,
    )
    let scoped_closures = append_runtime_filter_closures(
      call_site_closures, closure_seeds,
    )
    let iteration_def = current_def
    runtime.current_definitions = Some(iteration_def)
    runtime.current_filter_closures = scoped_closures
    runtime.pending_tail_call = None
    let next_outer : (Value) -> Bool raise EvalError = fn(
      value,
    ) raise EvalError {
      runtime.call_depth = previous_call_depth
      runtime.current_definitions = previous_definitions
      runtime.current_filter_closures = prev_closures
      let stopped = next(value)
      runtime.call_depth = loop_depth
      runtime.current_definitions = Some(iteration_def)
      runtime.current_filter_closures = scoped_closures
      stopped
    }
    let stopped = eval_filter(
      runtime,
      expanded,
      current_input,
      current_env,
      next_outer,
      tail=true,
    )
    match runtime.pending_tail_call {
      Some(pending) if pending.owner_depth == loop_depth => {
        runtime.pending_tail_call = None
        if tail_steps >= runtime.host.max_tail_call_steps {
          raise TypeError("Function call depth exceeded")
        }
        tail_steps += 1
        current_def = pending.def_
        current_args = pending.args
        current_input = pending.input
        current_env = pending.env
        call_site_definitions = pending.definitions
        call_site_closures = pending.closures
      }
      _ => return stopped
    }
  }
  false
}

///|
fn eval_runtime_definition_tail_or_call(
  runtime : RuntimeContext,
  def_ : RuntimeDefinition,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
  next : (Value) -> Bool raise EvalError,
  tail : Bool,
  once : Bool,
) -> Bool raise EvalError {
  if tail && once && runtime.call_depth > 0 {
    runtime.pending_tail_call = Some({
      def_,
      args,
      input,
      env: clone_runtime_env(env),
      definitions: runtime.current_definitions,
      closures: runtime.current_filter_closures,
      owner_depth: runtime.call_depth,
    })
    true
  } else {
    eval_runtime_def_call(runtime, def_, args, input, env, next)
  }
}

///|
pub fn execute(
  filter : CompiledFilter,
  input : Value,
) -> Array[Value] raise EvalError {
  execute_with_host(filter, input, RuntimeHost::default())
}

///|
pub fn execute_with_host(
  filter : CompiledFilter,
  input : Value,
  host : RuntimeHost,
) -> Array[Value] raise EvalError {
  let runtime = RuntimeContext::with_host(host)
  execute_with_runtime(
    runtime,
    filter.filter,
    input,
    initial_env_for_host(host),
  )
}

///|
fn default_input_origin() -> (Value, Int32) {
  (Value::null(), 0)
}

///|
/// Executes a filter with a pull-based input source shared by `input` and
/// `inputs`. The callback returns the next input value, or `None` at EOF.
pub fn execute_with_input(
  filter : CompiledFilter,
  input : Value,
  next_input : () -> Result[Value?, String],
  input_origin~ : () -> (Value, Int32) = default_input_origin,
) -> Array[Value] raise EvalError {
  execute_with_input_host(
    filter,
    input,
    next_input,
    RuntimeHost::default(),
    input_origin~,
  )
}

///|
/// Executes a filter with a host capability object and a pull-based input
/// source shared by `input` and `inputs`.
pub fn execute_with_input_host(
  filter : CompiledFilter,
  input : Value,
  next_input : () -> Result[Value?, String],
  host : RuntimeHost,
  input_origin~ : () -> (Value, Int32) = default_input_origin,
) -> Array[Value] raise EvalError {
  let read_next = fn() raise EvalError {
    match next_input() {
      Ok(value) => value
      Err(message) => raise TypeError(message)
    }
  }
  let runtime = RuntimeContext::with_input_next_host(
    host,
    read_next,
    Some(input_origin),
  )
  let env = initial_env_for_host(host)
  execute_with_runtime(runtime, filter.filter, input, env)
}

///|
pub fn execute_for_cli(
  filter : CompiledFilter,
  input : Value,
) -> (Array[Value], String?) {
  try (execute(filter, input), None) catch {
    err => (eval_error_outputs(err), Some(eval_error_message(err)))
  } noraise {
    result => result
  }
}

///|
fn execute_with_runtime(
  runtime : RuntimeContext,
  filter : Filter,
  input : Value,
  env : Map[String, Value],
) -> Array[Value] raise EvalError {
  let out = []
  let emit : (Value) -> Bool raise EvalError = fn(value) {
    out.push(value)
    false
  }
  try ignore(eval_filter(runtime, filter, input, env, emit)) catch {
    err => raise_with_prefix(out, err)
  } noraise {
    _ => ()
  }
  out
}
