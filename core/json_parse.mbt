///|
priv struct ParseContext {
  mut offset : Int32
  input : StringView
  end_offset : Int32
  mut remaining_available_depth : Int32
}

///|
fn ParseContext::make(
  input : StringView,
  max_nesting_depth : Int32,
) -> ParseContext {
  {
    offset: 0,
    input,
    end_offset: input.length(),
    remaining_available_depth: max_nesting_depth,
  }
}

///|
priv enum Token {
  Null
  True
  False
  Number(Double, String?)
  String(String)
  LBrace
  RBrace
  LBracket
  RBracket
  Comma
}

///|
priv enum ParseFrame {
  ParsingArray(Array[Value])
  ParsingObject(Map[String, Value], Array[String], String)
}

///|
fn strip_leading_bom(input : StringView) -> StringView {
  if input.length() > 0 && input.unsafe_get(0) == '\u{FEFF}' {
    input.exact_view(start=1)
  } else {
    input
  }
}

///|
pub fn valid(input : StringView) -> Bool {
  try {
    parse(strip_leading_bom(input)) |> ignore
    true
  } catch {
    _ => return false
  }
}

///|
pub fn parse_json(
  input : StringView,
  max_nesting_depth~ : Int32 = MAX_PARSE_DEPTH,
) -> Json raise ParseError {
  Value::to_json(parse(strip_leading_bom(input), max_nesting_depth~))
}

///|
pub fn parse(
  input : StringView,
  max_nesting_depth~ : Int32 = MAX_PARSE_DEPTH,
) -> Value raise ParseError {
  let ctx = ParseContext::make(input, max_nesting_depth)
  ctx.lex_skip_whitespace()
  if ctx.offset >= ctx.end_offset {
    raise ExpectedJsonValue
  }
  let val = ctx.parse_value()
  ctx.lex_skip_whitespace()
  if ctx.offset >= ctx.end_offset {
    val
  } else {
    ignore(ctx.parse_value())
    raise UnexpectedExtraJsonValues
  }
}

///|
fn ParseContext::parse_value(ctx : ParseContext) -> Value raise ParseError {
  let frames : Array[ParseFrame] = []
  let mut token = ctx.lex_value(allow_rbracket=false)
  let mut completed : Value? = None
  while true {
    match completed {
      None =>
        match token {
          Null => completed = Some(Value::null())
          True => completed = Some(Value::boolean(true))
          False => completed = Some(Value::boolean(false))
          Number(n, repr) => completed = Some(Value::number(n, repr?))
          String(s) => completed = Some(Value::string(s))
          LBracket => {
            if ctx.remaining_available_depth <= 0 {
              raise DepthLimitExceeded
            }
            ctx.remaining_available_depth -= 1
            let values = []
            token = ctx.lex_value(allow_rbracket=true)
            if token is RBracket {
              ctx.remaining_available_depth += 1
              completed = Some(Value::array(values))
            } else {
              frames.push(ParsingArray(values))
            }
          }
          LBrace => {
            if ctx.remaining_available_depth <= 0 {
              raise DepthLimitExceeded
            }
            ctx.remaining_available_depth -= 1
            let map = Map([])
            let key_order = []
            match ctx.lex_property_name() {
              RBrace => {
                ctx.remaining_available_depth += 1
                completed = Some(Value::object_with_order(map, key_order))
              }
              String(name) => {
                ctx.lex_after_property_name()
                frames.push(ParsingObject(map, key_order, name))
                token = ctx.lex_value(allow_rbracket=false)
              }
              _ => abort("unreachable")
            }
          }
          RBracket | RBrace | Comma => abort("unreachable")
        }
      Some(value) =>
        match frames.pop() {
          None => return value
          Some(ParsingArray(values)) => {
            values.push(value)
            match ctx.lex_after_array_value() {
              Comma => {
                frames.push(ParsingArray(values))
                token = ctx.lex_value(allow_rbracket=false)
                completed = None
              }
              RBracket => {
                ctx.remaining_available_depth += 1
                completed = Some(Value::array(values))
              }
              _ => abort("unreachable")
            }
          }
          Some(ParsingObject(map, key_order, name)) => {
            if !map.contains(name) {
              key_order.push(name)
            }
            map[name] = value
            match ctx.lex_after_object_value() {
              Comma =>
                match ctx.lex_property_name2() {
                  String(next_name) => {
                    ctx.lex_after_property_name()
                    frames.push(ParsingObject(map, key_order, next_name))
                    token = ctx.lex_value(allow_rbracket=false)
                    completed = None
                  }
                  _ => abort("unreachable")
                }
              RBrace => {
                ctx.remaining_available_depth += 1
                completed = Some(Value::object_with_order(map, key_order))
              }
              _ => abort("unreachable")
            }
          }
        }
    }
  }
  abort("unreachable")
}

///|
fn offset_to_position(input : StringView, offset : Int32) -> Position {
  let mut line = 1
  let mut column = 1
  for i in 0..<offset {
    if input.unsafe_get(i) == '\n' {
      line += 1
      column = 1
    } else {
      column += 1
    }
  }
  return { line, column, }
}

///|
fn eof_position(input : StringView) -> Position {
  let mut line = 1
  let mut column = 0
  for i in 0..<input.length() {
    if input.unsafe_get(i) == '\n' {
      line += 1
      column = 0
    } else {
      column += 1
    }
  }
  { line, column, }
}

///|
fn position_after_separator(input : StringView, offset : Int32) -> Position {
  let pos = offset_to_position(input, offset)
  if input.unsafe_get(offset) == '\n' {
    { line: pos.line + 1, column: 0, }
  } else {
    pos
  }
}

///|
fn is_json_delimiter(ch : Char) -> Bool {
  ch == ' ' ||
  ch == '\t' ||
  ch == '\r' ||
  ch == '\n' ||
  ch == '{' ||
  ch == '}' ||
  ch == '[' ||
  ch == ']' ||
  ch == ':' ||
  ch == ',' ||
  ch == '"'
}

///|
fn[T] ParseContext::invalid_char(
  ctx : ParseContext,
  shift~ : Int32 = 0,
) -> T raise ParseError {
  let offset = ctx.offset + shift
  let replacement_char : Char = '\u{fffd}'
  raise InvalidChar(
    offset_to_position(ctx.input, offset),
    ctx.input.get_char(offset).unwrap_or(replacement_char),
  )
}

///|
fn ParseContext::read_char(ctx : ParseContext) -> Char? {
  if ctx.offset < ctx.end_offset {
    let c1 = ctx.input.unsafe_get(ctx.offset).to_int()
    ctx.offset += 1
    if c1 >= 0xD800 && c1 <= 0xDBFF {
      if ctx.offset < ctx.end_offset {
        let c2 = ctx.input.unsafe_get(ctx.offset).to_int()
        if c2 >= 0xDC00 && c2 <= 0xDFFF {
          ctx.offset += 1
          let c3 = (c1 << 10) + c2 - 0x35fdc00
          return Some(c3.unsafe_to_char())
        }
      }
    }
    Some(c1.unsafe_to_char())
  } else {
    None
  }
}

///|
fn ParseContext::peek_char(ctx : ParseContext) -> Char? {
  let saved = ctx.offset
  let c = ctx.read_char()
  ctx.offset = saved
  c
}

///|
fn parse_ascii_downcase_char(c : Char) -> Char {
  if c is ('A'..<='Z') {
    (c.to_int() + 32).unsafe_to_char()
  } else {
    c
  }
}

///|
fn parse_ascii_downcase_string(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    buf.write_char(parse_ascii_downcase_char(ch))
  }
  buf.to_string()
}

///|
fn json_number_token_valid(token : StringView) -> Bool {
  let len = token.length()
  let mut i = 0
  if i < len {
    let first = token.unsafe_get(i).to_int().unsafe_to_char()
    if first == '+' || first == '-' {
      i += 1
    }
  }
  let mut digits = 0
  while i < len && is_ascii_digit(token.unsafe_get(i).to_int().unsafe_to_char()) {
    i += 1
    digits += 1
  }
  if i < len && token.unsafe_get(i).to_int().unsafe_to_char() == '.' {
    i += 1
    while i < len &&
          is_ascii_digit(token.unsafe_get(i).to_int().unsafe_to_char()) {
      i += 1
      digits += 1
    }
  }
  if digits == 0 {
    return false
  }
  if i < len {
    let exp = token.unsafe_get(i).to_int().unsafe_to_char()
    if exp == 'e' || exp == 'E' {
      i += 1
      if i < len {
        let sign = token.unsafe_get(i).to_int().unsafe_to_char()
        if sign == '+' || sign == '-' {
          i += 1
        }
      }
      let mut exp_digits = 0
      while i < len &&
            is_ascii_digit(token.unsafe_get(i).to_int().unsafe_to_char()) {
        i += 1
        exp_digits += 1
      }
      if exp_digits == 0 {
        return false
      }
    }
  }
  i == len
}

///|
fn ParseContext::token_error_position(
  ctx : ParseContext,
  delimiter : Int32?,
) -> Position {
  match delimiter {
    Some(offset) => position_after_separator(ctx.input, offset)
    None => eof_position(ctx.input)
  }
}

///|
fn ParseContext::lex_bare_token(ctx : ParseContext) -> Token raise ParseError {
  let start = ctx.offset
  let mut end = ctx.offset
  while end < ctx.end_offset {
    let ch = ctx.input.unsafe_get(end).to_int().unsafe_to_char()
    if is_json_delimiter(ch) {
      break
    }
    end += 1
  }
  let delimiter = if end < ctx.end_offset { Some(end) } else { None }
  ctx.offset = end
  let token = ctx.input.exact_view(start~, end~)
  let raw = token.to_owned()
  if raw == "true" {
    return True
  }
  if raw == "false" {
    return False
  }
  if raw == "null" {
    return Null
  }
  let first = token.unsafe_get(0).to_int().unsafe_to_char()
  if first == '\'' {
    ctx.offset = start + 1
    return ctx.invalid_single_quoted_string()
  }
  let literal_token = first == 't' ||
    first == 'f' ||
    (
      first == 'n' &&
      token.length() > 1 &&
      token.unsafe_get(1).to_int().unsafe_to_char() == 'u'
    )
  if literal_token {
    let pos = ctx.token_error_position(delimiter)
    if delimiter is Some(_) {
      raise InvalidLiteral(pos)
    } else {
      raise InvalidLiteralAtEof(pos)
    }
  }
  let lower = parse_ascii_downcase_string(raw)
  match lower {
    "inf" | "+inf" | "infinity" | "+infinity" => Number(@double.infinity, None)
    "-inf" | "-infinity" => Number(@double.neg_infinity, None)
    "nan" | "+nan" | "-nan" => Number(@double.infinity - @double.infinity, None)
    _ =>
      if json_number_token_valid(token) {
        let (n, repr) = ctx.lex_number_end(start, end)
        Number(n, repr.map(s => s.to_owned()))
      } else {
        let pos = ctx.token_error_position(delimiter)
        if delimiter is Some(_) {
          raise InvalidNumericLiteral(pos)
        } else {
          raise InvalidNumericLiteralAtEof(pos)
        }
      }
  }
}

///|
fn ParseContext::lex_skip_whitespace(ctx : ParseContext) -> Unit {
  let end = ctx.end_offset
  ctx.offset = for offset = ctx.offset {
    if offset >= end {
      break offset
    }
    match ctx.input.unsafe_get(offset) {
      ' ' | '\t' | '\r' | '\n' => continue offset + 1
      _ => break offset
    }
  }
}

///|
fn ParseContext::lex_after_array_value(
  ctx : ParseContext,
) -> Token raise ParseError {
  ctx.lex_skip_whitespace()
  match ctx.read_char() {
    Some(']') => RBracket
    Some(',') => Comma
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise UnfinishedJsonTermAtEof(eof_position(ctx.input))
  }
}

///|
fn ParseContext::lex_after_property_name(
  ctx : ParseContext,
) -> Unit raise ParseError {
  ctx.lex_skip_whitespace()
  match ctx.read_char() {
    Some(':') => ()
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise UnfinishedJsonTermAtEof(eof_position(ctx.input))
  }
}

///|
fn ParseContext::lex_after_object_value(
  ctx : ParseContext,
) -> Token raise ParseError {
  ctx.lex_skip_whitespace()
  match ctx.read_char() {
    Some('}') => RBrace
    Some(',') => Comma
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise UnfinishedJsonTermAtEof(eof_position(ctx.input))
  }
}

///|
fn ParseContext::lex_property_name(
  ctx : ParseContext,
) -> Token raise ParseError {
  ctx.lex_skip_whitespace()
  match ctx.read_char() {
    Some('}') => RBrace
    Some('\'') => ctx.invalid_single_quoted_string()
    Some('"') => {
      let s = ctx.lex_string()
      String(s)
    }
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise UnfinishedJsonTermAtEof(eof_position(ctx.input))
  }
}

///|
fn ParseContext::lex_property_name2(
  ctx : ParseContext,
) -> Token raise ParseError {
  ctx.lex_skip_whitespace()
  match ctx.read_char() {
    Some('\'') => ctx.invalid_single_quoted_string()
    Some('"') => {
      let s = ctx.lex_string()
      String(s)
    }
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise UnfinishedJsonTermAtEof(eof_position(ctx.input))
  }
}

///|
fn ParseContext::lex_value(
  ctx : ParseContext,
  allow_rbracket~ : Bool,
) -> Token raise ParseError {
  ctx.lex_skip_whitespace()
  match ctx.read_char() {
    Some('{') => return LBrace
    Some('[') => return LBracket
    Some(']') =>
      if allow_rbracket {
        return RBracket
      } else {
        ctx.invalid_char(shift=-1)
      }
    Some('"') => {
      let s = ctx.lex_string()
      return String(s)
    }
    Some('}') => ctx.invalid_char(shift=-1)
    Some(',') => ctx.invalid_char(shift=-1)
    Some(':') => ctx.invalid_char(shift=-1)
    Some(_) => {
      ctx.offset -= 1
      return ctx.lex_bare_token()
    }
    None => raise UnfinishedJsonTermAtEof(eof_position(ctx.input))
  }
}

///|
fn hex_digit_value(c : Char) -> Int32? {
  if c >= '0' && c <= '9' {
    Some(c.to_int() - '0'.to_int())
  } else if c >= 'a' && c <= 'f' {
    Some(c.to_int() - 'a'.to_int() + 10)
  } else if c >= 'A' && c <= 'F' {
    Some(c.to_int() - 'A'.to_int() + 10)
  } else {
    None
  }
}

///|
fn[T] raise_json_string_error(
  kind : Int32,
  pos : Position,
) -> T raise ParseError {
  match kind {
    1 => raise InvalidEscape(pos)
    2 => raise InvalidUnicodeEscape(pos)
    3 => raise InvalidUnicodeEscapeCharacters(pos)
    4 => raise InvalidSurrogateEscape(pos)
    5 => raise InvalidStringControl(pos)
    _ => raise InvalidStringLiteral(pos)
  }
}

///|
fn ParseContext::read_json_hex4(
  ctx : ParseContext,
) -> (Int32, Bool, Bool) raise ParseError {
  let mut value = 0
  let mut digits = 0
  let mut bad = false
  while digits < 4 {
    match ctx.read_char() {
      Some('"') => return (0, false, true)
      Some(c) =>
        match hex_digit_value(c) {
          Some(d) => {
            value = (value << 4) | d
            digits += 1
          }
          None => {
            bad = true
            digits += 1
          }
        }
      None => raise UnfinishedString(eof_position(ctx.input))
    }
  }
  (value, bad, false)
}

///|
fn ParseContext::lex_string(ctx : ParseContext) -> String raise ParseError {
  let buf = StringBuilder()
  let mut error_kind = 0
  while true {
    match ctx.read_char() {
      Some('"') => {
        let closing = ctx.offset - 1
        if error_kind != 0 {
          raise_json_string_error(
            error_kind,
            offset_to_position(ctx.input, closing),
          )
        }
        return buf.to_string()
      }
      Some('\\') =>
        match ctx.read_char() {
          Some('b') => buf.write_char('\b')
          Some('f') => buf.write_char('\u{0C}')
          Some('n') => buf.write_char('\n')
          Some('r') => buf.write_char('\r')
          Some('t') => buf.write_char('\t')
          Some('"') => buf.write_char('"')
          Some('\\') => buf.write_char('\\')
          Some('/') => buf.write_char('/')
          Some('u') => {
            let (value, bad, closed_quote) = ctx.read_json_hex4()
            if closed_quote {
              let closing = ctx.offset - 1
              raise_json_string_error(2, offset_to_position(ctx.input, closing))
            }
            if bad {
              if error_kind == 0 {
                error_kind = 3
              }
            } else if value >= 0xD800 && value <= 0xDBFF {
              let after_first = ctx.offset
              let mut paired = false
              if ctx.peek_char() is Some('\\') {
                ctx.read_char() |> ignore
                match ctx.read_char() {
                  Some('u') => {
                    let (low, low_bad, low_closed) = ctx.read_json_hex4()
                    if low_closed {
                      let closing = ctx.offset - 1
                      raise_json_string_error(
                        4,
                        offset_to_position(ctx.input, closing),
                      )
                    }
                    if !low_bad && low >= 0xDC00 && low <= 0xDFFF {
                      let combined = 0x10000 +
                        ((value - 0xD800) << 10) +
                        (low - 0xDC00)
                      buf.write_char(combined.unsafe_to_char())
                      paired = true
                    } else if error_kind == 0 {
                      error_kind = 4
                    }
                  }
                  _ => {
                    ctx.offset = after_first
                    if error_kind == 0 {
                      error_kind = 4
                    }
                  }
                }
              } else if error_kind == 0 {
                error_kind = 4
              }
              if !paired && error_kind == 0 {
                error_kind = 4
              }
            } else if value >= 0xDC00 && value <= 0xDFFF {
              buf.write_char('\u{fffd}')
            } else {
              buf.write_char(value.unsafe_to_char())
            }
          }
          Some(_) => if error_kind == 0 { error_kind = 1 }
          None => raise UnfinishedString(eof_position(ctx.input))
        }
      Some(ch) =>
        if ch.to_int() < 32 {
          if error_kind == 0 {
            error_kind = 5
          }
        } else {
          buf.write_char(ch)
        }
      None => raise UnfinishedString(eof_position(ctx.input))
    }
  }
  buf.to_string()
}

///|
fn[T] ParseContext::invalid_single_quoted_string(
  ctx : ParseContext,
) -> T raise ParseError {
  let mut has_closing_quote = false
  while !has_closing_quote && ctx.offset < ctx.end_offset {
    match ctx.read_char() {
      Some('\'') => has_closing_quote = true
      Some(_) => ()
      None => ()
    }
  }
  if has_closing_quote {
    if ctx.offset < ctx.end_offset {
      raise InvalidStringLiteral(offset_to_position(ctx.input, ctx.offset))
    } else {
      raise InvalidStringLiteralAtEof(
        offset_to_position(
          ctx.input,
          if ctx.offset > 0 {
            ctx.offset - 1
          } else {
            0
          },
        ),
      )
    }
  } else {
    raise InvalidStringLiteralAtEof(
      offset_to_position(
        ctx.input,
        if ctx.offset > 0 {
          ctx.offset - 1
        } else {
          0
        },
      ),
    )
  }
}

///|
fn number_literal_exponent_index(token : StringView) -> Int32? {
  for i in 0..<token.length() {
    let ch = token.unsafe_get(i).to_int().unsafe_to_char()
    if ch == 'e' || ch == 'E' {
      return Some(i)
    }
  }
  None
}

///|
fn is_ascii_digit(ch : Char) -> Bool {
  ch >= '0' && ch <= '9'
}

///|
fn number_literal_exponent_digit_count(token : StringView) -> Int32? {
  match number_literal_exponent_index(token) {
    Some(exp_index) => {
      let mut pos = exp_index + 1
      if pos < token.length() {
        let sign = token.unsafe_get(pos).to_int().unsafe_to_char()
        if sign == '+' || sign == '-' {
          pos += 1
        }
      }
      Some(token.length() - pos)
    }
    None => None
  }
}

///|
fn number_literal_has_large_exponent(token : StringView) -> Bool {
  match number_literal_exponent_digit_count(token) {
    Some(digit_count) => {
      let mut pos = match number_literal_exponent_index(token) {
        Some(exp_index) => exp_index + 1
        None => 0
      }
      if pos < token.length() {
        let sign = token.unsafe_get(pos).to_int().unsafe_to_char()
        if sign == '+' || sign == '-' {
          pos += 1
        }
      }
      if digit_count > 3 {
        return true
      }
      let mut abs_exp = 0
      for i in pos..<token.length() {
        let ch = token.unsafe_get(i).to_int().unsafe_to_char()
        if !is_ascii_digit(ch) {
          return false
        }
        abs_exp = abs_exp * 10 + (ch.to_int() - '0'.to_int())
      }
      abs_exp > 308
    }
    None => false
  }
}

///|
fn number_literal_needs_exponent_normalization(token : StringView) -> Bool {
  match number_literal_exponent_digit_count(token) {
    Some(count) => count > 3
    None => false
  }
}

///|
fn number_literal_significant_digits(token : StringView) -> Int32 {
  let end = match number_literal_exponent_index(token) {
    Some(idx) => idx
    None => token.length()
  }
  let mut start = 0
  if start < end {
    let first = token.unsafe_get(start).to_int().unsafe_to_char()
    if first == '+' || first == '-' {
      start += 1
    }
  }
  let mut dot = end
  for i in start..<end {
    let ch = token.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '.' {
      dot = i
      break
    }
  }
  let mut left_start = start
  while left_start < dot &&
        token.unsafe_get(left_start).to_int().unsafe_to_char() == '0' {
    left_start += 1
  }
  let left_digits = if dot > left_start { dot - left_start } else { 0 }
  let mut right_start = end
  if dot < end {
    right_start = dot + 1
  }
  let mut right_end = end
  while right_end > right_start &&
        token.unsafe_get(right_end - 1).to_int().unsafe_to_char() == '0' {
    right_end -= 1
  }
  let right_digits = if right_end > right_start {
    right_end - right_start
  } else {
    0
  }
  let digits = left_digits + right_digits
  if digits == 0 {
    1
  } else {
    digits
  }
}

///|
fn number_literal_should_preserve_repr(token : StringView) -> Bool {
  token.contains(".") ||
  token.contains("e") ||
  token.contains("E") ||
  number_literal_has_large_exponent(token) ||
  number_literal_significant_digits(token) > 17
}

///|
fn number_literal_is_negative_zero(token : StringView) -> Bool {
  token.length() == 2 &&
  token.unsafe_get(0).to_int().unsafe_to_char() == '-' &&
  token.unsafe_get(1).to_int().unsafe_to_char() == '0'
}

///|
fn number_literal_normalized_large_exponent_repr(token : StringView) -> String {
  let exp_index = match number_literal_exponent_index(token) {
    Some(i) => i
    None => return token.to_owned()
  }
  let mut exp_pos = exp_index + 1
  let mut exp_sign = 1
  if exp_pos < token.length() {
    let ch = token.unsafe_get(exp_pos).to_int().unsafe_to_char()
    if ch == '+' {
      exp_pos += 1
    } else if ch == '-' {
      exp_sign = -1
      exp_pos += 1
    }
  }
  let mut exp_value = 0
  for i in exp_pos..<token.length() {
    let ch = token.unsafe_get(i).to_int().unsafe_to_char()
    if !is_ascii_digit(ch) {
      return token.to_owned()
    }
    exp_value = exp_value * 10 + (ch.to_int() - '0'.to_int())
  }
  exp_value = exp_value * exp_sign

  let mut mant_start = 0
  let mut negative = false
  if mant_start < exp_index {
    let first = token.unsafe_get(mant_start).to_int().unsafe_to_char()
    if first == '-' {
      negative = true
      mant_start += 1
    } else if first == '+' {
      mant_start += 1
    }
  }
  let digits_raw_buf = StringBuilder()
  let mut frac_digits = 0
  let mut saw_dot = false
  for i in mant_start..<exp_index {
    let ch = token.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '.' {
      if saw_dot {
        return token.to_owned()
      }
      saw_dot = true
    } else if is_ascii_digit(ch) {
      digits_raw_buf.write_char(ch)
      if saw_dot {
        frac_digits += 1
      }
    } else {
      return token.to_owned()
    }
  }
  let digits_raw = digits_raw_buf.to_string()
  if digits_raw.length() == 0 {
    return token.to_owned()
  }
  let mut lead = 0
  while lead < digits_raw.length() &&
        digits_raw.unsafe_get(lead).to_int().unsafe_to_char() == '0' {
    lead += 1
  }
  if lead >= digits_raw.length() {
    return "0E+0"
  }
  let trimmed = digits_raw
    .exact_view(start=lead, end=digits_raw.length())
    .to_owned()
  let mut end = trimmed.length()
  let mut exp_base = exp_value - frac_digits
  while end > 1 && trimmed.unsafe_get(end - 1).to_int().unsafe_to_char() == '0' {
    end -= 1
    exp_base += 1
  }
  let digits = trimmed.exact_view(start=0, end~).to_owned()
  let exp_final = exp_base + digits.length() - 1
  let sign = if negative { "-" } else { "" }
  let mantissa = if digits.length() == 1 {
    digits
  } else {
    digits.exact_view(start=0, end=1).to_owned() +
    "." +
    digits.exact_view(start=1, end=digits.length()).to_owned()
  }
  let exp_mark = if exp_final >= 0 { "+" } else { "-" }
  let exp_abs = if exp_final >= 0 { exp_final } else { -exp_final }
  sign + mantissa + "E" + exp_mark + exp_abs.to_string()
}

///|
fn ParseContext::lex_number_end(
  ctx : ParseContext,
  start : Int32,
  end : Int32,
) -> (Double, StringView?) {
  let s = ctx.input.exact_view(start~, end~)
  if !s.contains(".") && !s.contains("e") && !s.contains("E") {
    try @string.parse_int64(s) catch {
      _ =>
        try @string.parse_double(s) catch {
          _ =>
            if s is ['-', ..] {
              if number_literal_needs_exponent_normalization(s) {
                (
                  @double.neg_infinity,
                  Some(number_literal_normalized_large_exponent_repr(s)),
                )
              } else {
                (@double.neg_infinity, Some(s))
              }
            } else if number_literal_needs_exponent_normalization(s) {
              (
                @double.infinity,
                Some(number_literal_normalized_large_exponent_repr(s)),
              )
            } else {
              (@double.infinity, Some(s))
            }
        } noraise {
          d =>
            if number_literal_needs_exponent_normalization(s) {
              (d, Some(number_literal_normalized_large_exponent_repr(s)))
            } else {
              (d, Some(s))
            }
        }
    } noraise {
      i => {
        if number_literal_is_negative_zero(s) {
          return (-0.0, Some(s))
        }
        let d = i.to_double()
        if i <= 9007199254740991 && i >= -9007199254740991 {
          return (d, None)
        }
        return (d, Some(s))
      }
    }
  } else {
    try @string.parse_double(s) catch {
      _ =>
        if s is ['-', ..] {
          if number_literal_needs_exponent_normalization(s) {
            (
              @double.neg_infinity,
              Some(number_literal_normalized_large_exponent_repr(s)),
            )
          } else {
            (@double.neg_infinity, Some(s))
          }
        } else if number_literal_needs_exponent_normalization(s) {
          (
            @double.infinity,
            Some(number_literal_normalized_large_exponent_repr(s)),
          )
        } else {
          (@double.infinity, Some(s))
        }
    } noraise {
      d =>
        if number_literal_should_preserve_repr(s) {
          if number_literal_needs_exponent_normalization(s) {
            (d, Some(number_literal_normalized_large_exponent_repr(s)))
          } else {
            (d, Some(s))
          }
        } else {
          (d, None)
        }
    }
  }
}
