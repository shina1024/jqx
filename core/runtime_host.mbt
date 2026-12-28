///|
/// Host-provided capabilities shared by the CLI, MoonBit, and JS/TS surfaces.
/// The default host is deterministic and uses UTC for local-time operations.
/// Hosts that need the real process environment, clock, or timezone can
/// override the corresponding fields.

///|
#derive(Debug)
pub struct LocalDateTime {
  year : Int32
  month : Int32 // 1-based
  day : Int32
  hour : Int32
  minute : Int32
  second : Double
  day_of_week : Int32
  day_of_year : Int32
  zone_name : String
}

///|
pub fn LocalDateTime::new(
  year~ : Int32,
  month~ : Int32,
  day~ : Int32,
  hour~ : Int32,
  minute~ : Int32,
  second~ : Double,
  day_of_week~ : Int32,
  day_of_year~ : Int32,
  zone_name~ : String = "GMT",
) -> LocalDateTime {
  {
    year,
    month,
    day,
    hour,
    minute,
    second,
    day_of_week,
    day_of_year,
    zone_name,
  }
}

///|
pub struct RuntimeHost {
  env : Map[String, String]
  initial_vars : Map[String, Value]
  now_millis : () -> UInt64
  local_datetime : ((Double) -> LocalDateTime?)?
  max_call_depth : Int32
  max_tail_call_steps : Int32
  max_value_depth : Int32
  jq_origin : String
  prog_origin : String
  search_list : Array[String]
  module_loader : ((String, Array[String]) -> ModuleSource?)?
  stderr_write : (String) -> Unit
  debug_format : JsonFormatOptions
}

///|
fn clone_string_env(env : Map[String, String]) -> Map[String, String] {
  let out = Map([])
  for kv in env {
    out[kv.0] = kv.1
  }
  out
}

///|
fn clone_value_env(env : Map[String, Value]) -> Map[String, Value] {
  let out = Map([])
  for kv in env {
    out[kv.0] = kv.1
  }
  out
}

///|
pub fn RuntimeHost::default() -> RuntimeHost {
  {
    env: Map([]),
    initial_vars: Map([]),
    now_millis: fn() { @env.now() },
    local_datetime: None,
    max_call_depth: DEFAULT_MAX_CALL_DEPTH,
    max_tail_call_steps: DEFAULT_MAX_TAIL_CALL_STEPS,
    max_value_depth: MAX_VALUE_DEPTH,
    jq_origin: ".",
    prog_origin: ".",
    search_list: ["~/.jq", "$ORIGIN/../lib/jq", "$ORIGIN/../lib"],
    module_loader: None,
    stderr_write: fn(_text) { () },
    debug_format: JsonFormatOptions::new(pretty=false),
  }
}

///|
pub fn RuntimeHost::with_env(
  self : RuntimeHost,
  env : Map[String, String],
) -> RuntimeHost {
  {
    env: clone_string_env(env),
    initial_vars: clone_value_env(self.initial_vars),
    now_millis: self.now_millis,
    local_datetime: self.local_datetime,
    max_call_depth: self.max_call_depth,
    max_tail_call_steps: self.max_tail_call_steps,
    max_value_depth: self.max_value_depth,
    jq_origin: self.jq_origin,
    prog_origin: self.prog_origin,
    search_list: self.search_list.copy(),
    module_loader: self.module_loader,
    stderr_write: self.stderr_write,
    debug_format: self.debug_format,
  }
}

///|
pub fn RuntimeHost::with_initial_vars(
  self : RuntimeHost,
  vars : Map[String, Value],
) -> RuntimeHost {
  {
    env: clone_string_env(self.env),
    initial_vars: clone_value_env(vars),
    now_millis: self.now_millis,
    local_datetime: self.local_datetime,
    max_call_depth: self.max_call_depth,
    max_tail_call_steps: self.max_tail_call_steps,
    max_value_depth: self.max_value_depth,
    jq_origin: self.jq_origin,
    prog_origin: self.prog_origin,
    search_list: self.search_list.copy(),
    module_loader: self.module_loader,
    stderr_write: self.stderr_write,
    debug_format: self.debug_format,
  }
}

///|
pub fn RuntimeHost::with_initial_var(
  self : RuntimeHost,
  name : String,
  value : Value,
) -> RuntimeHost {
  let vars = clone_value_env(self.initial_vars)
  vars[name] = value
  self.with_initial_vars(vars)
}

///|
pub fn RuntimeHost::with_now_millis(
  self : RuntimeHost,
  now_millis : () -> UInt64,
) -> RuntimeHost {
  {
    env: clone_string_env(self.env),
    initial_vars: clone_value_env(self.initial_vars),
    now_millis,
    local_datetime: self.local_datetime,
    max_call_depth: self.max_call_depth,
    max_tail_call_steps: self.max_tail_call_steps,
    max_value_depth: self.max_value_depth,
    jq_origin: self.jq_origin,
    prog_origin: self.prog_origin,
    search_list: self.search_list.copy(),
    module_loader: self.module_loader,
    stderr_write: self.stderr_write,
    debug_format: self.debug_format,
  }
}

///|
pub fn RuntimeHost::with_local_datetime(
  self : RuntimeHost,
  local_datetime : (Double) -> LocalDateTime?,
) -> RuntimeHost {
  {
    env: clone_string_env(self.env),
    initial_vars: clone_value_env(self.initial_vars),
    now_millis: self.now_millis,
    local_datetime: Some(local_datetime),
    max_call_depth: self.max_call_depth,
    max_tail_call_steps: self.max_tail_call_steps,
    max_value_depth: self.max_value_depth,
    jq_origin: self.jq_origin,
    prog_origin: self.prog_origin,
    search_list: self.search_list.copy(),
    module_loader: self.module_loader,
    stderr_write: self.stderr_write,
    debug_format: self.debug_format,
  }
}

///|
pub fn RuntimeHost::with_limits(
  self : RuntimeHost,
  max_call_depth~ : Int32,
  max_value_depth~ : Int32,
  max_tail_call_steps~ : Int32 = DEFAULT_MAX_TAIL_CALL_STEPS,
) -> RuntimeHost {
  {
    env: clone_string_env(self.env),
    initial_vars: clone_value_env(self.initial_vars),
    now_millis: self.now_millis,
    local_datetime: self.local_datetime,
    max_call_depth,
    max_tail_call_steps,
    max_value_depth,
    jq_origin: self.jq_origin,
    prog_origin: self.prog_origin,
    search_list: self.search_list.copy(),
    module_loader: self.module_loader,
    stderr_write: self.stderr_write,
    debug_format: self.debug_format,
  }
}

///|
pub fn RuntimeHost::with_jq_origin(
  self : RuntimeHost,
  jq_origin : String,
) -> RuntimeHost {
  {
    env: clone_string_env(self.env),
    initial_vars: clone_value_env(self.initial_vars),
    now_millis: self.now_millis,
    local_datetime: self.local_datetime,
    max_call_depth: self.max_call_depth,
    max_tail_call_steps: self.max_tail_call_steps,
    max_value_depth: self.max_value_depth,
    jq_origin,
    prog_origin: self.prog_origin,
    search_list: self.search_list.copy(),
    module_loader: self.module_loader,
    stderr_write: self.stderr_write,
    debug_format: self.debug_format,
  }
}

///|
pub fn RuntimeHost::with_prog_origin(
  self : RuntimeHost,
  prog_origin : String,
) -> RuntimeHost {
  {
    env: clone_string_env(self.env),
    initial_vars: clone_value_env(self.initial_vars),
    now_millis: self.now_millis,
    local_datetime: self.local_datetime,
    max_call_depth: self.max_call_depth,
    max_tail_call_steps: self.max_tail_call_steps,
    max_value_depth: self.max_value_depth,
    jq_origin: self.jq_origin,
    prog_origin,
    search_list: self.search_list.copy(),
    module_loader: self.module_loader,
    stderr_write: self.stderr_write,
    debug_format: self.debug_format,
  }
}

///|
pub fn RuntimeHost::with_search_list(
  self : RuntimeHost,
  search_list : Array[String],
) -> RuntimeHost {
  {
    env: clone_string_env(self.env),
    initial_vars: clone_value_env(self.initial_vars),
    now_millis: self.now_millis,
    local_datetime: self.local_datetime,
    max_call_depth: self.max_call_depth,
    max_tail_call_steps: self.max_tail_call_steps,
    max_value_depth: self.max_value_depth,
    jq_origin: self.jq_origin,
    prog_origin: self.prog_origin,
    search_list: search_list.copy(),
    module_loader: self.module_loader,
    stderr_write: self.stderr_write,
    debug_format: self.debug_format,
  }
}

///|
pub fn RuntimeHost::with_module_loader(
  self : RuntimeHost,
  module_loader : (String, Array[String]) -> ModuleSource?,
) -> RuntimeHost {
  {
    env: clone_string_env(self.env),
    initial_vars: clone_value_env(self.initial_vars),
    now_millis: self.now_millis,
    local_datetime: self.local_datetime,
    max_call_depth: self.max_call_depth,
    max_tail_call_steps: self.max_tail_call_steps,
    max_value_depth: self.max_value_depth,
    jq_origin: self.jq_origin,
    prog_origin: self.prog_origin,
    search_list: self.search_list.copy(),
    module_loader: Some(module_loader),
    stderr_write: self.stderr_write,
    debug_format: self.debug_format,
  }
}

///|
pub fn RuntimeHost::with_stderr(
  self : RuntimeHost,
  stderr_write : (String) -> Unit,
) -> RuntimeHost {
  {
    env: clone_string_env(self.env),
    initial_vars: clone_value_env(self.initial_vars),
    now_millis: self.now_millis,
    local_datetime: self.local_datetime,
    max_call_depth: self.max_call_depth,
    max_tail_call_steps: self.max_tail_call_steps,
    max_value_depth: self.max_value_depth,
    jq_origin: self.jq_origin,
    prog_origin: self.prog_origin,
    search_list: self.search_list.copy(),
    module_loader: self.module_loader,
    stderr_write,
    debug_format: self.debug_format,
  }
}

///|
pub fn RuntimeHost::with_debug_format(
  self : RuntimeHost,
  debug_format : JsonFormatOptions,
) -> RuntimeHost {
  {
    env: clone_string_env(self.env),
    initial_vars: clone_value_env(self.initial_vars),
    now_millis: self.now_millis,
    local_datetime: self.local_datetime,
    max_call_depth: self.max_call_depth,
    max_tail_call_steps: self.max_tail_call_steps,
    max_value_depth: self.max_value_depth,
    jq_origin: self.jq_origin,
    prog_origin: self.prog_origin,
    search_list: self.search_list.copy(),
    module_loader: self.module_loader,
    stderr_write: self.stderr_write,
    debug_format,
  }
}

///|
fn RuntimeHost::env_value(self : RuntimeHost) -> Value {
  let builder = JsonObjectBuilder::new()
  for kv in self.env {
    builder.set(kv.0, Value::string(kv.1))
  }
  builder.build_value()
}

///|
fn RuntimeHost::now_seconds(self : RuntimeHost) -> Double {
  (self.now_millis)().to_double() / 1000.0
}

///|
fn RuntimeHost::local_datetime_for(
  self : RuntimeHost,
  seconds : Double,
) -> LocalDateTime? {
  match self.local_datetime {
    Some(local_datetime) => local_datetime(seconds)
    None => None
  }
}

///|
fn RuntimeHost::search_list_value(self : RuntimeHost) -> Value {
  let values = []
  for path in self.search_list {
    values.push(Value::string(path))
  }
  Value::array(values)
}

///|
fn RuntimeHost::write_stderr(self : RuntimeHost, text : String) -> Unit {
  (self.stderr_write)(text)
}

///|
fn default_args_value() -> Value {
  Value::object_from_entries([
    ("positional", Value::array([])),
    ("named", Value::object(Map([]))),
  ])
}

///|
fn initial_env_for_host(host : RuntimeHost) -> Map[String, Value] {
  let env = clone_value_env(host.initial_vars)
  env["ENV"] = host.env_value()
  if !env.contains("ARGS") {
    env["ARGS"] = default_args_value()
  }
  env
}
