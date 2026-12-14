///|
/// Minimal JS/TS-facing API.
/// Keep this surface area small for stability.
/// Export FixedArray for output collections so JS callers receive native arrays.

///|
#derive(Eq, Debug)
pub struct JqxError {
  code : String
  message : String
  line : Int32
  column : Int32
  offset : Int32
}

///|
pub impl Show for JqxError with fn output(self, logger) {
  logger.write_string("JqxError { code: ")
  Show::output(self.code, logger)
  logger.write_string(", message: ")
  Show::output(self.message, logger)
  logger.write_string(", line: ")
  Show::output(self.line, logger)
  logger.write_string(", column: ")
  Show::output(self.column, logger)
  logger.write_string(", offset: ")
  Show::output(self.offset, logger)
  logger.write_string(" }")
}

///|
fn jqx_error(
  code : String,
  message : String,
  line~ : Int32 = -1,
  column~ : Int32 = -1,
  offset~ : Int32 = -1,
) -> JqxError {
  { code, message, line, column, offset, }
}

///|
fn offset_from_line_column(
  input : String,
  line : Int32,
  column : Int32,
) -> Int32 {
  if line <= 0 || column <= 0 {
    return -1
  }
  let mut offset = 0
  let mut current_line = 1
  let mut current_column = 1
  while offset < input.length() {
    if current_line == line && current_column == column {
      return offset
    }
    let ch = input.unsafe_get(offset).to_int().unsafe_to_char()
    offset += 1
    if ch == '\n' {
      current_line += 1
      current_column = 1
    } else {
      current_column += 1
    }
  }
  if current_line == line && current_column == column {
    offset
  } else {
    -1
  }
}

///|
fn parse_error_to_jqx_error(input : String, err : @core.ParseError) -> JqxError {
  match err {
    InvalidChar({ line, column, }, _) =>
      jqx_error(
        "parse_invalid_char",
        err.to_string(),
        line~,
        column~,
        offset=offset_from_line_column(input, line, column),
      )
    InvalidEof => jqx_error("parse_invalid_eof", err.to_string())
    DepthLimitExceeded =>
      jqx_error("parse_depth_limit_exceeded", err.to_string())
    InvalidNumericLiteral({ line, column, }) =>
      jqx_error(
        "parse_invalid_numeric_literal",
        err.to_string(),
        line~,
        column~,
        offset=offset_from_line_column(input, line, column),
      )
    InvalidNumericLiteralAtEof({ line, column, }) =>
      jqx_error(
        "parse_invalid_numeric_literal_at_eof",
        err.to_string(),
        line~,
        column~,
        offset=offset_from_line_column(input, line, column),
      )
    InvalidStringLiteral({ line, column, }) =>
      jqx_error(
        "parse_invalid_string_literal",
        err.to_string(),
        line~,
        column~,
        offset=offset_from_line_column(input, line, column),
      )
    InvalidStringLiteralAtEof({ line, column, }) =>
      jqx_error(
        "parse_invalid_string_literal_at_eof",
        err.to_string(),
        line~,
        column~,
        offset=offset_from_line_column(input, line, column),
      )
  }
}

///|
fn filter_error_to_jqx_error(
  input : String,
  err : @core.FilterError,
) -> JqxError {
  match err {
    InvalidChar({ line, column, }, _) =>
      jqx_error(
        "filter_invalid_char",
        err.to_string(),
        line~,
        column~,
        offset=offset_from_line_column(input, line, column),
      )
    InvalidEof => jqx_error("filter_invalid_eof", err.to_string())
    InvalidNumber({ line, column, }, _) =>
      jqx_error(
        "filter_invalid_number",
        err.to_string(),
        line~,
        column~,
        offset=offset_from_line_column(input, line, column),
      )
    Diagnostics(_) => jqx_error("filter_diagnostics", err.to_string())
  }
}

///|
fn eval_error_to_jqx_error(err : @core.EvalError) -> JqxError {
  match err {
    TypeError(msg) => jqx_error("eval_type_error", msg)
    Thrown(_) => jqx_error("eval_thrown", err.to_string())
    UnknownFunction(_) => jqx_error("eval_unknown_function", err.to_string())
    UnknownVariable(_) => jqx_error("eval_unknown_variable", err.to_string())
    BreakSignal(_, _) => jqx_error("eval_break", err.to_string())
    HaltSignal(_, _, _) => jqx_error("eval_halt", err.to_string())
    Partial(_, _, _) => jqx_error("eval_partial", err.to_string())
  }
}

///|
#export_name("parse_json")
pub fn parse_json(input : String) -> @core.Value raise @core.ParseError {
  @core.parse(input)
}

///|
#export_name("is_valid_json")
pub fn is_valid_json(input : String) -> Bool {
  @core.valid(input)
}

///|
#export_name("try_parse_json")
pub fn try_parse_json(input : String) -> Result[@core.Value, JqxError] {
  Ok(@core.parse(input)) catch {
    err => Err(parse_error_to_jqx_error(input, err))
  }
}

///|
#export_name("compile")
pub fn compile(input : String) -> @core.Filter raise @core.FilterError {
  @core.compile(input)
}

///|
#export_name("try_compile")
pub fn try_compile(input : String) -> Result[@core.Filter, JqxError] {
  Ok(@core.compile(input)) catch {
    err => Err(filter_error_to_jqx_error(input, err))
  }
}

///|
#export_name("execute")
pub fn execute(
  filter : @core.Filter,
  input : @core.Value,
) -> FixedArray[@core.Value] raise @core.EvalError {
  FixedArray::from_iter(@core.execute(filter, input).iter())
}

///|
#export_name("try_execute")
pub fn try_execute(
  filter : @core.Filter,
  input : @core.Value,
) -> Result[FixedArray[@core.Value], JqxError] {
  Ok(FixedArray::from_iter(@core.execute(filter, input).iter())) catch {
    err => Err(eval_error_to_jqx_error(err))
  }
}

///|
fn run_error_to_jqx_error(
  err : @core.RunError,
  filter_input~ : String = "",
  json_input~ : String = "",
) -> JqxError {
  match err {
    Parse(parse_err) => parse_error_to_jqx_error(json_input, parse_err)
    Filter(filter_err) => filter_error_to_jqx_error(filter_input, filter_err)
    Eval(eval_err) => eval_error_to_jqx_error(eval_err)
  }
}

///|
/// Compatibility lane for precompiled filters:
/// parse input JSON, execute filter, and return JSON text outputs.
#export_name("run_compiled_json_text")
pub fn run_compiled_json_text(
  filter : @core.Filter,
  input : String,
) -> Result[FixedArray[String], JqxError] {
  Ok(FixedArray::from_iter(@core.run_compiled_json_text(filter, input).iter())) catch {
    err => Err(run_error_to_jqx_error(err, json_input=input))
  }
}

///|
/// Convenience lane for precompiled filters.
#export_name("run_compiled_values")
pub fn run_compiled_values(
  filter : @core.Filter,
  input : String,
) -> Result[FixedArray[@core.Value], JqxError] {
  Ok(FixedArray::from_iter(@core.run_compiled_values(filter, input).iter())) catch {
    err => Err(run_error_to_jqx_error(err, json_input=input))
  }
}

///|
/// Compatibility lane:
/// returns JSON text so large numbers and repr are preserved.
#export_name("run_json_text")
pub fn run_json_text(
  filter : String,
  input : String,
) -> Result[FixedArray[String], JqxError] {
  Ok(FixedArray::from_iter(@core.run_json_text(filter, input).iter())) catch {
    err =>
      Err(run_error_to_jqx_error(err, filter_input=filter, json_input=input))
  }
}

///|
/// Convenience lane:
/// returns core Value values (Number uses Double semantics internally).
#export_name("run_values")
pub fn run_values(
  filter : String,
  input : String,
) -> Result[FixedArray[@core.Value], JqxError] {
  Ok(FixedArray::from_iter(@core.run_values(filter, input).iter())) catch {
    err =>
      Err(run_error_to_jqx_error(err, filter_input=filter, json_input=input))
  }
}
