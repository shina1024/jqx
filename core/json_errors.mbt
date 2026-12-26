///|
#derive(Eq, Debug)
pub struct Position {
  line : Int32 // 1-based
  column : Int32 // 1-based
}

///|
#derive(Eq, Debug)
pub suberror ParseError {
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
pub impl Show for ParseError with fn output(self, logger) {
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
#derive(Eq, Debug)
pub suberror RunError {
  Parse(ParseError)
  Filter(FilterError)
  Eval(EvalError)
}

///|
pub impl Show for RunError with fn output(self, logger) {
  match self {
    Parse(err) => Show::output(err, logger)
    Filter(err) => Show::output(err, logger)
    Eval(err) => Show::output(err, logger)
  }
}
