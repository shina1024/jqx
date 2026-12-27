///|
// Source under test: core/execute*.mbt
//
// Shared test helper for execute-related test files.

///|
using @core {
  type CompiledFilter,
  type LocalDateTime,
  type RuntimeHost,
  type JsonReadMode,
  type JsonReader,
  type Value,
  clear_module_sources,
  compile,
  compile_with_initial_vars,
  execute,
  execute_for_cli,
  execute_with_host,
  execute_with_input,
  parse,
  parse_json,
  register_module_source,
  run_compiled_json_text,
  run_compiled_values,
  run_json_text,
  run_values,
  valid,
}

///|
pub fn must_parse(input : String) -> Value raise Failure {
  parse(input) catch {
    err => fail("parse failed: " + err.to_string())
  }
}

///|
pub fn must_execute(
  f : CompiledFilter,
  j : Value,
) -> Array[Value] raise Failure {
  execute(f, j) catch {
    err => fail("execute failed: " + err.to_string())
  }
}

///|
pub fn must_run_values(
  filter : String,
  input : String,
) -> Array[Value] raise Failure {
  run_values(filter, input) catch {
    err => fail("run_values failed: " + err.to_string())
  }
}

///|
pub fn must_run_json_text(
  filter : String,
  input : String,
) -> Array[String] raise Failure {
  run_json_text(filter, input) catch {
    err => fail("run_json_text failed: " + err.to_string())
  }
}
