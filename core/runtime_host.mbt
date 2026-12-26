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
) -> LocalDateTime {
  { year, month, day, hour, minute, second, day_of_week, day_of_year, }
}

///|
pub struct RuntimeHost {
  env : Map[String, String]
  initial_vars : Map[String, Value]
  now_millis : () -> UInt64
  local_datetime : ((Double) -> LocalDateTime?)?
  max_call_depth : Int32
  max_value_depth : Int32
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
    max_value_depth: MAX_VALUE_DEPTH,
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
    max_value_depth: self.max_value_depth,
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
    max_value_depth: self.max_value_depth,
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
    max_value_depth: self.max_value_depth,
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
    max_value_depth: self.max_value_depth,
  }
}

///|
pub fn RuntimeHost::with_limits(
  self : RuntimeHost,
  max_call_depth~ : Int32,
  max_value_depth~ : Int32,
) -> RuntimeHost {
  {
    env: clone_string_env(self.env),
    initial_vars: clone_value_env(self.initial_vars),
    now_millis: self.now_millis,
    local_datetime: self.local_datetime,
    max_call_depth,
    max_value_depth,
  }
}

///|
fn RuntimeHost::env_value(self : RuntimeHost) -> Value {
  let map = Map([])
  let order = []
  for kv in self.env {
    order.push(kv.0)
    map[kv.0] = Value::string(kv.1)
  }
  Value::object_with_order(map, order)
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
fn default_args_value() -> Value {
  Value::object_from_entries([
    ("positional", Value::array([])),
    ("named", Value::object(Map([]))),
  ])
}

///|
fn initial_env_for_host(host : RuntimeHost) -> Map[String, Value] {
  let env = clone_value_env(host.initial_vars)
  if !env.contains("ENV") {
    env["ENV"] = host.env_value()
  }
  if !env.contains("ARGS") {
    env["ARGS"] = default_args_value()
  }
  env
}
