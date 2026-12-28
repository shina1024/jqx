///|
/// Top-level MoonBit public API.
/// This surface may change before 1.0 while it is reshaped for MoonBit users.

///|
pub fn parse_json(
  input : StringView,
  max_nesting_depth~ : Int32 = @core.MAX_PARSE_DEPTH,
) -> Json raise JsonParseError {
  @core.parse_json(input, max_nesting_depth~) catch {
    err => raise json_parse_error_from_core(err)
  }
}

///|
fn default_compile_host() -> @core.CompileHost {
  let host = @core.CompileHost::default()
    .with_module_loader(@core.filesystem_module_loader())
    .with_data_loader(@core.filesystem_data_loader())
  let home = match @env.get_env_var("HOME") {
    Some(home) => Some(home)
    None =>
      match @env.get_env_var("USERPROFILE") {
        Some(profile) => Some(profile)
        None =>
          match @env.get_env_var("HOMEPATH") {
            Some(path) =>
              match @env.get_env_var("HOMEDRIVE") {
                Some(drive) => Some(drive + path)
                None => Some(path)
              }
            None => None
          }
      }
  }
  match home {
    Some(home) => host.with_home_dir(home)
    None => host
  }
}

///|
pub fn compile(input : StringView) -> CompiledFilter raise CompileError {
  let filter = @core.compile_with_host(input, default_compile_host()) catch {
    err => raise compile_error_from_core(err)
  }
  { compiled: filter, }
}

///|
fn CompiledFilter::execute(
  self : CompiledFilter,
  input : Json,
) -> Array[Json] raise RuntimeError {
  @core.execute_json(self.compiled, input) catch {
    err => raise runtime_error_from_core(err)
  }
}

///|
pub fn is_valid_json(input : StringView) -> Bool {
  @core.valid(input)
}

///|
pub fn run(filter : StringView, input : Json) -> Array[Json] raise RunError {
  let compiled = compile(filter) catch { err => raise Compile(err) }
  compiled.run(input) catch {
    err => raise Runtime(err)
  }
}

///|
pub fn CompiledFilter::run(
  self : CompiledFilter,
  input : Json,
) -> Array[Json] raise RuntimeError {
  self.execute(input)
}

///|
pub fn run_json_text(
  filter : StringView,
  input : StringView,
  max_nesting_depth~ : Int32 = @core.MAX_PARSE_DEPTH,
) -> Array[String] raise JsonTextRunError {
  let compiled = compile(filter) catch { err => raise Compile(err) }
  compiled.run_json_text(input, max_nesting_depth~) catch {
    err =>
      match err {
        JsonParse(err) => raise JsonParse(err)
        Runtime(err) => raise Runtime(err)
      }
  }
}

///|
pub fn CompiledFilter::run_json_text(
  self : CompiledFilter,
  input : StringView,
  max_nesting_depth~ : Int32 = @core.MAX_PARSE_DEPTH,
) -> Array[String] raise CompiledJsonTextRunError {
  @core.run_compiled_json_text(self.compiled, input, max_nesting_depth~) catch {
    err => raise compiled_json_text_run_error_from_core(err)
  }
}

///|
/// Pull-based JSON text reader that yields standard `Json` values.
/// Feed chunks with `feed`, signal end of input with `finish`, and pull
/// values with `next`.
struct JsonReader {
  inner : @core.JsonReader
}

///|
pub fn JsonReader::new() -> JsonReader {
  { inner: @core.JsonReader::new(mode=@core.JsonReadMode::Values), }
}

///|
pub fn JsonReader::feed(self : JsonReader, chunk : StringView) -> Unit {
  self.inner.feed(chunk)
}

///|
pub fn JsonReader::finish(self : JsonReader) -> Unit {
  self.inner.finish()
}

///|
pub fn JsonReader::next(self : JsonReader) -> Json? raise JsonReadError {
  let mut result : Json? = None
  let mut done = false
  while !done {
    match self.inner.next() {
      Some(@core.JsonReadItem::Value(value)) => {
        result = Some(@core.Value::to_json(value))
        done = true
      }
      Some(@core.JsonReadItem::Fatal(message)) => raise JsonReadMessage(message)
      Some(@core.JsonReadItem::Warning(_)) => ()
      None => done = true
    }
  }
  result
}

///|
/// Executes a compiled filter with a pull-based input source shared by
/// `input` and `inputs`. The callback returns the next input value, or `None`
/// at EOF.
pub fn CompiledFilter::run_with_input(
  self : CompiledFilter,
  input : Json,
  next_input : () -> Json? raise JsonReadError,
) -> Array[Json] raise RuntimeError {
  let read_next = fn() -> Result[@core.Value?, String] {
    Ok(
      match next_input() {
        Some(value) => Some(@core.Value::from_json(value))
        None => None
      },
    ) catch {
      JsonReadMessage(message) => Err(message)
    }
  }
  let values = @core.execute_with_input(
    self.compiled,
    @core.Value::from_json(input),
    read_next,
  ) catch {
    err => raise runtime_error_from_core(err)
  }
  @core.values_to_json(values)
}
