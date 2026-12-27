///|
/// Scalar JSON token decoding shared by the incremental reader and strict
/// parser. Positions are supplied by the caller because stream and strict
/// parsing report different jq-compatible locations for some tokens.

///|
priv enum JsonScalarError {
  InvalidNumericLiteral
  InvalidLiteral
  InvalidStringLiteral(Bool) // at EOF
  InvalidEscape
  InvalidUnicodeEscape
  InvalidUnicodeEscapeCharacters
  InvalidSurrogateEscape
  InvalidStringControl
  UnfinishedString
}

///|
priv enum JsonHex4Result {
  JsonHex4Digits(Int32, Bool)
  JsonHex4ClosedQuote
  JsonHex4Eof
}

///|
fn json_scalar_error_message(err : JsonScalarError) -> String {
  match err {
    InvalidNumericLiteral => "Invalid numeric literal"
    InvalidLiteral => "Invalid literal"
    InvalidStringLiteral(_) => "Invalid string literal; expected \", but got '"
    InvalidEscape => "Invalid escape"
    InvalidUnicodeEscape => "Invalid \\uXXXX escape"
    InvalidUnicodeEscapeCharacters => "Invalid characters in \\uXXXX escape"
    InvalidSurrogateEscape => "Invalid \\uXXXX\\uXXXX surrogate pair escape"
    InvalidStringControl =>
      "Invalid string: control characters from U+0000 through U+001F must be escaped"
    UnfinishedString => "Unfinished string at EOF"
  }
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
fn is_ascii_digit(ch : Char) -> Bool {
  ch >= '0' && ch <= '9'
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
fn json_number_token_value(token : StringView) -> (Double, String?) {
  if !token.contains(".") && !token.contains("e") && !token.contains("E") {
    try @string.parse_int64(token) catch {
      _ =>
        try @string.parse_double(token) catch {
          _ =>
            if token is ['-', ..] {
              if number_literal_needs_exponent_normalization(token) {
                (
                  @double.neg_infinity,
                  Some(number_literal_normalized_large_exponent_repr(token)),
                )
              } else {
                (@double.neg_infinity, Some(token.to_owned()))
              }
            } else if number_literal_needs_exponent_normalization(token) {
              (
                @double.infinity,
                Some(number_literal_normalized_large_exponent_repr(token)),
              )
            } else {
              (@double.infinity, Some(token.to_owned()))
            }
        } noraise {
          d =>
            if number_literal_needs_exponent_normalization(token) {
              (d, Some(number_literal_normalized_large_exponent_repr(token)))
            } else {
              (d, Some(token.to_owned()))
            }
        }
    } noraise {
      i => {
        if number_literal_is_negative_zero(token) {
          return (-0.0, Some(token.to_owned()))
        }
        let d = i.to_double()
        if i <= 9007199254740991 && i >= -9007199254740991 {
          return (d, None)
        }
        return (d, Some(token.to_owned()))
      }
    }
  } else {
    try @string.parse_double(token) catch {
      _ =>
        if token is ['-', ..] {
          if number_literal_needs_exponent_normalization(token) {
            (
              @double.neg_infinity,
              Some(number_literal_normalized_large_exponent_repr(token)),
            )
          } else {
            (@double.neg_infinity, Some(token.to_owned()))
          }
        } else if number_literal_needs_exponent_normalization(token) {
          (
            @double.infinity,
            Some(number_literal_normalized_large_exponent_repr(token)),
          )
        } else {
          (@double.infinity, Some(token.to_owned()))
        }
    } noraise {
      d =>
        if number_literal_should_preserve_repr(token) {
          if number_literal_needs_exponent_normalization(token) {
            (d, Some(number_literal_normalized_large_exponent_repr(token)))
          } else {
            (d, Some(token.to_owned()))
          }
        } else {
          (d, None)
        }
    }
  }
}

///|
fn parse_json_bare_token(token : StringView) -> Result[Value, JsonScalarError] {
  let len = token.length()
  if len == 0 {
    return Err(InvalidNumericLiteral)
  }
  let raw = token.to_owned()
  match raw {
    "true" => return Ok(Value::boolean(true))
    "false" => return Ok(Value::boolean(false))
    "null" => return Ok(Value::null())
    _ => ()
  }
  let first = token.unsafe_get(0).to_int().unsafe_to_char()
  if first == '\'' {
    let mut i = 1
    let mut closing = -1
    while i < len {
      if token.unsafe_get(i).to_int().unsafe_to_char() == '\'' {
        closing = i
        break
      }
      i += 1
    }
    if closing >= 0 && closing + 1 < len {
      return Err(InvalidStringLiteral(false))
    }
    return Err(InvalidStringLiteral(true))
  }
  let literal_token = first == 't' ||
    first == 'f' ||
    (
      first == 'n' &&
      len > 1 &&
      token.unsafe_get(1).to_int().unsafe_to_char() == 'u'
    )
  if literal_token {
    return Err(InvalidLiteral)
  }
  let lower = parse_ascii_downcase_string(raw)
  match lower {
    "inf" | "+inf" | "infinity" | "+infinity" =>
      return Ok(Value::number(@double.infinity))
    "-inf" | "-infinity" => return Ok(Value::number(@double.neg_infinity))
    "nan" | "+nan" | "-nan" =>
      return Ok(Value::number(@double.infinity - @double.infinity))
    _ => ()
  }
  if json_number_token_valid(token) {
    let (n, repr) = json_number_token_value(token)
    Ok(Value::number(n, repr?))
  } else {
    Err(InvalidNumericLiteral)
  }
}

///|
fn json_read_raw_char(token : StringView, index : Int32) -> (Char, Int32) {
  let c1 = token.unsafe_get(index).to_int()
  if c1 >= 0xD800 && c1 <= 0xDBFF && index + 1 < token.length() {
    let c2 = token.unsafe_get(index + 1).to_int()
    if c2 >= 0xDC00 && c2 <= 0xDFFF {
      let combined = (c1 << 10) + c2 - 0x35fdc00
      return (combined.unsafe_to_char(), index + 2)
    }
  }
  (c1.unsafe_to_char(), index + 1)
}

///|
fn json_read_hex4(token : StringView, start : Int32) -> (JsonHex4Result, Int32) {
  let mut i = start
  let mut value = 0
  let mut digits = 0
  let mut bad = false
  while digits < 4 {
    if i >= token.length() {
      return (JsonHex4Eof, i)
    }
    let (ch, next_i) = json_read_raw_char(token, i)
    if ch == '"' {
      return (JsonHex4ClosedQuote, next_i)
    }
    match hex_digit_value(ch) {
      Some(d) => {
        value = (value << 4) | d
        digits += 1
      }
      None => {
        bad = true
        digits += 1
      }
    }
    i = next_i
  }
  (JsonHex4Digits(value, bad), i)
}

///|
fn json_string_error_kind(kind : Int32) -> JsonScalarError {
  match kind {
    1 => InvalidEscape
    2 => InvalidUnicodeEscape
    3 => InvalidUnicodeEscapeCharacters
    4 => InvalidSurrogateEscape
    5 => InvalidStringControl
    _ => InvalidStringLiteral(false)
  }
}

///|
fn parse_json_string_token(
  token : StringView,
) -> Result[String, JsonScalarError] {
  if token.length() == 0 || token.unsafe_get(0).to_int().unsafe_to_char() != '"' {
    return Err(UnfinishedString)
  }
  let buf = StringBuilder()
  let mut i = 1
  let mut error_kind = 0
  while i < token.length() {
    let (ch, next_i) = json_read_raw_char(token, i)
    if ch == '"' {
      if error_kind != 0 {
        return Err(json_string_error_kind(error_kind))
      }
      return Ok(buf.to_string())
    }
    if ch == '\\' {
      i = next_i
      if i >= token.length() {
        return Err(UnfinishedString)
      }
      let (escaped, after_escape) = json_read_raw_char(token, i)
      match escaped {
        'b' => {
          buf.write_char('\b')
          i = after_escape
        }
        'f' => {
          buf.write_char('\u{0C}')
          i = after_escape
        }
        'n' => {
          buf.write_char('\n')
          i = after_escape
        }
        'r' => {
          buf.write_char('\r')
          i = after_escape
        }
        't' => {
          buf.write_char('\t')
          i = after_escape
        }
        '"' => {
          buf.write_char('"')
          i = after_escape
        }
        '\\' => {
          buf.write_char('\\')
          i = after_escape
        }
        '/' => {
          buf.write_char('/')
          i = after_escape
        }
        'u' => {
          i = after_escape
          let (hex, after_hex) = json_read_hex4(token, i)
          i = after_hex
          match hex {
            JsonHex4ClosedQuote => return Err(InvalidUnicodeEscape)
            JsonHex4Eof => return Err(UnfinishedString)
            JsonHex4Digits(value, bad) =>
              if bad {
                if error_kind == 0 {
                  error_kind = 3
                }
              } else if value >= 0xD800 && value <= 0xDBFF {
                let after_first = i
                let mut paired = false
                if i < token.length() &&
                  token.unsafe_get(i).to_int().unsafe_to_char() == '\\' {
                  if i + 1 < token.length() &&
                    token.unsafe_get(i + 1).to_int().unsafe_to_char() == 'u' {
                    i += 2
                    let (low_hex, after_low) = json_read_hex4(token, i)
                    i = after_low
                    match low_hex {
                      JsonHex4ClosedQuote => return Err(InvalidSurrogateEscape)
                      JsonHex4Eof => return Err(UnfinishedString)
                      JsonHex4Digits(low, low_bad) =>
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
                  } else {
                    i = after_first
                    if error_kind == 0 {
                      error_kind = 4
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
        }
        _ => {
          if error_kind == 0 {
            error_kind = 1
          }
          i = after_escape
        }
      }
    } else {
      if ch.to_int() < 32 {
        if error_kind == 0 {
          error_kind = 5
        }
      } else {
        buf.write_char(ch)
      }
      i = next_i
    }
  }
  Err(UnfinishedString)
}
