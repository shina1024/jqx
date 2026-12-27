///|
#derive(Eq)
pub struct Position {
  line : Int32
  column : Int32
}

///|
pub impl Show for Position with fn output(self, logger) {
  logger
  ..write_string("Position(line=")
  ..write_object(self.line)
  ..write_string(", column=")
  ..write_object(self.column)
  .write_char(')')
}

///|
/// One compile diagnostic. `line == 0` marks a location-free message such as
/// a missing module.
#derive(Eq)
pub struct Diagnostic {
  message : String
  line : Int32
  column : Int32
  caret_length : Int32
}

///|
pub impl Show for Diagnostic with fn output(self, logger) {
  if self.line > 0 {
    logger
    ..write_string(self.message)
    ..write_string(" at <top-level>, line ")
    ..write_object(self.line)
    ..write_string(", column ")
    ..write_object(self.column)
    .write_string(":")
  } else {
    logger.write_string(self.message)
  }
}

///|
#derive(Eq)
pub suberror JsonParseError {
  InvalidChar(Position, Char)
  ExpectedJsonValue
  UnfinishedJsonTermAtEof(Position)
  UnexpectedExtraJsonValues
  DepthLimitExceeded
  InvalidNumericLiteral(Position)
  InvalidNumericLiteralAtEof(Position)
  InvalidLiteral(Position)
  InvalidLiteralAtEof(Position)
  InvalidStringLiteral(Position)
  InvalidStringLiteralAtEof(Position)
  InvalidEscape(Position)
  InvalidUnicodeEscape(Position)
  InvalidUnicodeEscapeCharacters(Position)
  InvalidSurrogateEscape(Position)
  InvalidStringControl(Position)
  UnfinishedString(Position)
}

///|
pub impl Show for JsonParseError with fn output(self, logger) {
  match self {
    InvalidChar({ line, column, }, c) =>
      logger
      ..write_string("Invalid character ")
      ..write_string(Repr(c).to_string())
      ..write_string(" at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    ExpectedJsonValue => logger.write_string("Expected JSON value")
    UnfinishedJsonTermAtEof({ line, column, }) =>
      logger
      ..write_string("Unfinished JSON term at EOF at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    UnexpectedExtraJsonValues =>
      logger.write_string("Unexpected extra JSON values")
    DepthLimitExceeded => logger.write_string("Exceeds depth limit for parsing")
    InvalidNumericLiteral({ line, column, }) =>
      logger
      ..write_string("Invalid numeric literal at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    InvalidNumericLiteralAtEof({ line, column, }) =>
      logger
      ..write_string("Invalid numeric literal at EOF at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    InvalidLiteral({ line, column, }) =>
      logger
      ..write_string("Invalid literal at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    InvalidLiteralAtEof({ line, column, }) =>
      logger
      ..write_string("Invalid literal at EOF at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    InvalidStringLiteral({ line, column, }) =>
      logger
      ..write_string("Invalid string literal; expected \", but got ' at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    InvalidStringLiteralAtEof({ line, column, }) =>
      logger
      ..write_string(
        "Invalid string literal; expected \", but got ' at EOF at line ",
      )
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    InvalidEscape({ line, column, }) =>
      logger
      ..write_string("Invalid escape at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    InvalidUnicodeEscape({ line, column, }) =>
      logger
      ..write_string("Invalid \\uXXXX escape at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    InvalidUnicodeEscapeCharacters({ line, column, }) =>
      logger
      ..write_string("Invalid characters in \\uXXXX escape at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    InvalidSurrogateEscape({ line, column, }) =>
      logger
      ..write_string("Invalid \\uXXXX\\uXXXX surrogate pair escape at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    InvalidStringControl({ line, column, }) =>
      logger
      ..write_string(
        "Invalid string: control characters from U+0000 through U+001F must be escaped at line ",
      )
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    UnfinishedString({ line, column, }) =>
      logger
      ..write_string("Unfinished string at EOF at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
  }
}

///|
#derive(Eq)
pub suberror CompileError {
  InvalidChar(Position, Char)
  InvalidEof(Position)
  InvalidNumber(Position, String)
  Diagnostics(Array[Diagnostic])
}

///|
pub impl Show for CompileError with fn output(self, logger) {
  match self {
    InvalidChar({ line, column, }, _) =>
      logger
      ..write_string(
        "syntax error, unexpected INVALID_CHARACTER at <top-level>, line ",
      )
      ..write_object(line)
      ..write_string(", column ")
      ..write_object(column)
      .write_string(":")
    InvalidEof({ line, column, }) =>
      logger
      ..write_string(
        "syntax error, unexpected end of file at <top-level>, line ",
      )
      ..write_object(line)
      ..write_string(", column ")
      ..write_object(column)
      .write_string(":")
    InvalidNumber({ line, column, }, s) =>
      logger
      ..write_string("Invalid number ")
      ..write_string(s)
      ..write_string(" at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    Diagnostics(lines) =>
      for i in 0..<lines.length() {
        if i > 0 {
          logger.write_char('\n')
        }
        Show::output(lines[i], logger)
      }
  }
}

///|
#derive(Eq)
pub suberror RuntimeError {
  TypeError(String)
  Thrown(Json)
  UnknownFunction(String)
  UnknownVariable(String)
  BreakSignal(String, Array[Json])
  HaltSignal(Int32, Json, Array[Json])
  Partial(Array[Json], Json, String)
}

///|
pub impl Show for RuntimeError with fn output(self, logger) {
  match self {
    TypeError(msg) => logger.write_string(msg)
    Thrown(value) =>
      match value {
        String(s) => logger.write_string(s)
        _ =>
          logger
          ..write_string("(not a string): ")
          .write_string(value.stringify())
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
struct CompiledFilter {
  compiled : @core.CompiledFilter
}

///|
#derive(Eq)
pub suberror RunError {
  Compile(CompileError)
  Runtime(RuntimeError)
}

///|
pub impl Show for RunError with fn output(self, logger) {
  match self {
    Compile(err) => Show::output(err, logger)
    Runtime(err) => Show::output(err, logger)
  }
}

///|
#derive(Eq)
pub suberror JsonTextRunError {
  JsonParse(JsonParseError)
  Compile(CompileError)
  Runtime(RuntimeError)
}

///|
pub impl Show for JsonTextRunError with fn output(self, logger) {
  match self {
    JsonParse(err) => Show::output(err, logger)
    Compile(err) => Show::output(err, logger)
    Runtime(err) => Show::output(err, logger)
  }
}

///|
#derive(Eq)
pub suberror CompiledJsonTextRunError {
  JsonParse(JsonParseError)
  Runtime(RuntimeError)
}

///|
pub impl Show for CompiledJsonTextRunError with fn output(self, logger) {
  match self {
    JsonParse(err) => Show::output(err, logger)
    Runtime(err) => Show::output(err, logger)
  }
}

///|
#derive(Eq)
pub suberror JsonReadError {
  JsonReadMessage(String)
}

///|
pub impl Show for JsonReadError with fn output(self, logger) {
  match self {
    JsonReadMessage(message) => logger.write_string(message)
  }
}

///|
fn compiled_json_text_run_error_from_core(
  input : @core.RunError,
) -> CompiledJsonTextRunError {
  match input {
    Parse(err) => JsonParse(json_parse_error_from_core(err))
    Eval(err) => Runtime(runtime_error_from_core(err))
    Filter(_) =>
      abort("unreachable: compiled JSON-text run does not recompile filters")
  }
}

///|
fn position_from_core(input : @core.Position) -> Position {
  { line: input.line, column: input.column, }
}

///|
fn json_parse_error_from_core(input : @core.ParseError) -> JsonParseError {
  match input {
    InvalidChar(pos, ch) => InvalidChar(position_from_core(pos), ch)
    ExpectedJsonValue => ExpectedJsonValue
    UnfinishedJsonTermAtEof(pos) =>
      UnfinishedJsonTermAtEof(position_from_core(pos))
    UnexpectedExtraJsonValues => UnexpectedExtraJsonValues
    DepthLimitExceeded => DepthLimitExceeded
    InvalidNumericLiteral(pos) => InvalidNumericLiteral(position_from_core(pos))
    InvalidNumericLiteralAtEof(pos) =>
      InvalidNumericLiteralAtEof(position_from_core(pos))
    InvalidLiteral(pos) => InvalidLiteral(position_from_core(pos))
    InvalidLiteralAtEof(pos) => InvalidLiteralAtEof(position_from_core(pos))
    InvalidStringLiteral(pos) => InvalidStringLiteral(position_from_core(pos))
    InvalidStringLiteralAtEof(pos) =>
      InvalidStringLiteralAtEof(position_from_core(pos))
    InvalidEscape(pos) => InvalidEscape(position_from_core(pos))
    InvalidUnicodeEscape(pos) => InvalidUnicodeEscape(position_from_core(pos))
    InvalidUnicodeEscapeCharacters(pos) =>
      InvalidUnicodeEscapeCharacters(position_from_core(pos))
    InvalidSurrogateEscape(pos) =>
      InvalidSurrogateEscape(position_from_core(pos))
    InvalidStringControl(pos) => InvalidStringControl(position_from_core(pos))
    UnfinishedString(pos) => UnfinishedString(position_from_core(pos))
  }
}

///|
fn compile_error_from_core(input : @core.FilterError) -> CompileError {
  match input {
    InvalidChar(pos, ch) => InvalidChar(position_from_core(pos), ch)
    InvalidEof(pos) => InvalidEof(position_from_core(pos))
    InvalidNumber(pos, raw) => InvalidNumber(position_from_core(pos), raw)
    Diagnostics(lines) =>
      Diagnostics(
        lines.map(fn(diag) {
          {
            message: diag.message,
            line: diag.line,
            column: diag.column,
            caret_length: diag.caret_length,
          }
        }),
      )
  }
}

///|
fn runtime_error_from_core(input : @core.EvalError) -> RuntimeError {
  match input {
    TypeError(msg) => TypeError(msg)
    Thrown(value) => Thrown(@core.Value::to_json(value))
    UnknownFunction(name) => UnknownFunction(name)
    UnknownVariable(name) => UnknownVariable(name)
    BreakSignal(name, values) => BreakSignal(name, @core.values_to_json(values))
    HaltSignal(code, message, values) =>
      HaltSignal(code, message.to_json(), @core.values_to_json(values))
    Partial(values, catch_input, message) =>
      Partial(
        @core.values_to_json(values),
        @core.Value::to_json(catch_input),
        message,
      )
  }
}
