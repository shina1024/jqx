///|
/// One compile diagnostic. `message` carries no location suffix, `line` and
/// `column` are 1-based source coordinates (`line == 0` for location-free
/// messages such as a missing module), and `caret_length` is the span the CLI
/// renders under the source line.
#derive(Eq, Debug)
pub struct Diagnostic {
  message : String
  line : Int32
  column : Int32
  caret_length : Int32
  source_name : String?
  source_line : String?
}

///|
fn diagnostic_raw(message : String) -> Diagnostic {
  {
    message,
    line: 0,
    column: 0,
    caret_length: 0,
    source_name: None,
    source_line: None,
  }
}

///|
fn diagnostic_at(
  input : StringView,
  offset : Int32,
  message : String,
  prev? : Position,
) -> Diagnostic {
  let pos = filter_offset_to_position(input, offset)
  {
    message,
    line: pos.line,
    column: pos.column,
    caret_length: diagnostic_caret_length(input, offset, message, prev),
    source_name: None,
    source_line: None,
  }
}

///|
pub fn Diagnostic::has_location(self : Diagnostic) -> Bool {
  self.line > 0
}

///|
/// jq-style text for embedders that only consume the message string.
pub fn Diagnostic::text(self : Diagnostic) -> String {
  if self.line > 0 {
    let source_name = match self.source_name {
      Some(name) => name
      None => "<top-level>"
    }
    self.message +
    " at " +
    source_name +
    ", line " +
    self.line.to_string() +
    ", column " +
    self.column.to_string() +
    ":"
  } else {
    self.message
  }
}

///|
fn diagnostic_source_line_at(input : StringView, line : Int32) -> String {
  if line < 1 {
    return ""
  }
  let len = input.length()
  let mut current = 1
  let mut start = 0
  let mut i = 0
  while i <= len {
    if current == line {
      let mut end = i
      while end < len && input.unsafe_get(end) != '\n' {
        end += 1
      }
      let mut text_end = end
      if text_end > start && input.unsafe_get(text_end - 1) == '\r' {
        text_end -= 1
      }
      return input.exact_view(start~, end=text_end).to_owned()
    }
    if i >= len {
      break
    }
    if input.unsafe_get(i) == '\n' {
      current += 1
      start = i + 1
    }
    i += 1
  }
  ""
}

///|
fn diagnostic_char_at(s : String, offset : Int32) -> Char? {
  if offset >= 0 && offset < s.length() {
    Some(s.unsafe_get(offset).to_int().unsafe_to_char())
  } else {
    None
  }
}

///|
fn diagnostic_char_is_ident(c : Char) -> Bool {
  c is ('a'..<='z' | 'A'..<='Z' | '_' | '0'..<='9')
}

///|
fn diagnostic_char_is_ascii_alnum(c : Char) -> Bool {
  c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9')
}

///|
fn diagnostic_char_is_ws(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

///|
fn diagnostic_utf8_column_to_index(line_text : String, column : Int32) -> Int32 {
  let target = if column > 1 { column - 1 } else { 0 }
  let mut bytes = 0
  let mut index = 0
  for ch in line_text {
    if bytes >= target {
      break
    }
    let code = ch.to_int()
    bytes += utf8_codepoint_byte_length(code)
    index += if code > 0xffff { 2 } else { 1 }
  }
  index
}

///|
fn diagnostic_utf8_len_between(
  line_text : String,
  start : Int32,
  end : Int32,
) -> Int32 {
  let len = line_text.length()
  let s = if start < 0 { 0 } else if start > len { len } else { start }
  let e = if end < 0 { 0 } else if end > len { len } else { end }
  if e <= s {
    return 0
  }
  builtin_utf8_byte_length(line_text.exact_view(start=s, end=e).to_owned())
}

///|
fn diagnostic_span_to_utf8_bytes(
  line_text : String,
  start : Int32,
  unit_span : Int32,
) -> Int32 {
  let bytes = diagnostic_utf8_len_between(line_text, start, start + unit_span)
  if bytes > 0 {
    bytes
  } else {
    1
  }
}

///|
fn diagnostic_starts_with_at(s : String, start : Int32, token : String) -> Bool {
  if start < 0 || start + token.length() > s.length() {
    return false
  }
  for i in 0..<token.length() {
    if s.unsafe_get(start + i).to_int() != token.unsafe_get(i).to_int() {
      return false
    }
  }
  true
}

///|
fn diagnostic_operator_span(s : String, start : Int32) -> Int32 {
  for
    token in [
      "//=", "?//", "//", "==", "!=", "<=", ">=", "|=", "+=", "-=", "*=", "/=", "%=",
    ] {
    if diagnostic_starts_with_at(s, start, token) {
      return token.length()
    }
  }
  1
}

///|
fn diagnostic_number_span(s : String, start : Int32) -> Int32 {
  let len = s.length()
  let mut i = start
  if diagnostic_char_at(s, i) is Some('-') {
    i += 1
  }
  while i < len {
    match diagnostic_char_at(s, i) {
      Some(c) if c is ('0'..<='9') => i += 1
      _ => break
    }
  }
  if diagnostic_char_at(s, i) is Some('.') {
    i += 1
    while i < len {
      match diagnostic_char_at(s, i) {
        Some(c) if c is ('0'..<='9') => i += 1
        _ => break
      }
    }
  }
  match diagnostic_char_at(s, i) {
    Some('e' | 'E') => {
      i += 1
      match diagnostic_char_at(s, i) {
        Some('+' | '-') => i += 1
        _ => ()
      }
      while i < len {
        match diagnostic_char_at(s, i) {
          Some(c) if c is ('0'..<='9') => i += 1
          _ => break
        }
      }
    }
    _ => ()
  }
  let span = i - start
  if span > 0 {
    span
  } else {
    1
  }
}

///|
fn diagnostic_word_span(s : String, start : Int32) -> Int32 {
  let len = s.length()
  let mut i = start
  while i < len {
    match diagnostic_char_at(s, i) {
      Some(c) if diagnostic_char_is_ident(c) => i += 1
      _ => break
    }
  }
  let span = i - start
  if span > 0 {
    span
  } else {
    1
  }
}

///|
fn diagnostic_field_span(s : String, start : Int32) -> Int32 {
  if diagnostic_char_at(s, start) is Some('.') {
    let len = s.length()
    let mut i = start + 1
    while i < len {
      match diagnostic_char_at(s, i) {
        Some(c) if diagnostic_char_is_ident(c) => i += 1
        _ => break
      }
    }
    let span = i - start
    if span > 0 {
      span
    } else {
      1
    }
  } else {
    diagnostic_word_span(s, start)
  }
}

///|
fn diagnostic_quoted_span(s : String, start : Int32) -> Int32 {
  if diagnostic_char_at(s, start) is Some('"') {
    let len = s.length()
    let mut i = start + 1
    let mut escaped = false
    while i < len {
      match diagnostic_char_at(s, i) {
        Some(c) =>
          if escaped {
            escaped = false
          } else if c == '\\' {
            escaped = true
          } else if c == '"' {
            return i - start + 1
          }
        None => break
      }
      i += 1
    }
  }
  1
}

///|
fn diagnostic_string_escape_token_span(s : String, start : Int32) -> Int32 {
  let len = s.length()
  let mut end = start
  while end < len {
    if diagnostic_char_at(s, end) != Some('\\') {
      break
    }
    if end + 1 >= len {
      break
    }
    match diagnostic_char_at(s, end + 1) {
      Some('(') => break
      Some('u') => {
        end += 2
        let mut count = 0
        while end < len && count < 4 {
          match diagnostic_char_at(s, end) {
            Some(c) if diagnostic_char_is_ascii_alnum(c) => {
              end += 1
              count += 1
            }
            _ => break
          }
        }
      }
      Some(_) => end += 2
      None => break
    }
  }
  let span = end - start
  if span > 0 {
    span
  } else {
    1
  }
}

///|
fn diagnostic_balanced_expression_span(s : String, start : Int32) -> Int32 {
  let len = s.length()
  let mut i = start
  let mut depth = 0
  while i < len {
    match diagnostic_char_at(s, i) {
      Some('"') => i = diagnostic_skip_quoted_string(s, i)
      Some('(' | '[' | '{') => {
        depth += 1
        i += 1
      }
      Some(')' | ']' | '}') => {
        if depth > 0 {
          depth -= 1
        }
        i += 1
      }
      Some(';') if depth == 0 => break
      _ => i += 1
    }
  }
  i = diagnostic_trim_trailing_ws_before(s, start, i)
  let span = i - start
  if span > 0 {
    span
  } else {
    1
  }
}

///|
fn diagnostic_skip_quoted_string(s : String, start : Int32) -> Int32 {
  let len = s.length()
  let mut i = start + 1
  while i < len {
    match diagnostic_char_at(s, i) {
      Some('\\') => i += 2
      Some('"') => return i + 1
      _ => i += 1
    }
  }
  len
}

///|
fn diagnostic_object_key_colon_index(s : String, start : Int32) -> Int32? {
  let len = s.length()
  let mut i = start
  let mut depth = 0
  while i < len {
    match diagnostic_char_at(s, i) {
      Some('"') => i = diagnostic_skip_quoted_string(s, i)
      Some('(' | '[' | '{') => {
        depth += 1
        i += 1
      }
      Some(')' | ']' | '}') => {
        if depth > 0 {
          depth -= 1
        }
        if depth == 0 && diagnostic_char_at(s, i) == Some('}') {
          return None
        }
        i += 1
      }
      Some(':') if depth == 0 => return Some(i)
      _ => i += 1
    }
  }
  None
}

///|
fn diagnostic_trim_trailing_ws_before(
  s : String,
  start : Int32,
  end : Int32,
) -> Int32 {
  let mut i = end
  while i > start {
    match diagnostic_char_at(s, i - 1) {
      Some(c) if diagnostic_char_is_ws(c) => i -= 1
      _ => break
    }
  }
  i
}

///|
fn diagnostic_object_key_span(s : String, start : Int32) -> Int32 {
  let end = match diagnostic_object_key_colon_index(s, start) {
    Some(colon) => colon
    None => start
  }
  let trimmed = diagnostic_trim_trailing_ws_before(s, start, end)
  let span = trimmed - start
  if span > 0 {
    span
  } else {
    1
  }
}

///|
fn diagnostic_line_next_non_ws(s : String, start : Int32) -> Int32 {
  let len = s.length()
  let mut i = start
  while i < len {
    match diagnostic_char_at(s, i) {
      Some(c) if diagnostic_char_is_ws(c) => i += 1
      _ => break
    }
  }
  i
}

///|
fn diagnostic_token_can_start_value(s : String, start : Int32) -> Bool {
  let len = s.length()
  let i = diagnostic_line_next_non_ws(s, start)
  if i >= len {
    return false
  }
  match diagnostic_char_at(s, i) {
    Some(c) if c
      is ('a'..<='z'
      | 'A'..<='Z'
      | '_'
      | '0'..<='9'
      | '-'
      | '"'
      | '['
      | '{'
      | '('
      | '$'
      | '.') => true
    Some('@') =>
      if i + 1 < len {
        match diagnostic_char_at(s, i + 1) {
          Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_') => true
          _ => false
        }
      } else {
        false
      }
    _ => false
  }
}

///|
fn diagnostic_object_key_recovery_colon(s : String, start : Int32) -> Int32? {
  let len = s.length()
  let mut i = start
  let mut depth = 0
  while i < len {
    match diagnostic_char_at(s, i) {
      Some('"') => i = diagnostic_skip_quoted_string(s, i)
      Some('{') => {
        depth += 1
        i += 1
      }
      Some('}') =>
        if depth == 0 {
          return None
        } else {
          depth -= 1
          i += 1
        }
      Some(':') if depth == 0 =>
        if diagnostic_token_can_start_value(s, i + 1) {
          return Some(i)
        } else {
          i += 1
        }
      _ => i += 1
    }
  }
  None
}

///|
fn diagnostic_unexpected_token_span(s : String, start : Int32) -> Int32 {
  if diagnostic_starts_with_at(s, start, "..") {
    return 2
  }
  let op_span = diagnostic_operator_span(s, start)
  if op_span > 1 {
    return op_span
  }
  match diagnostic_char_at(s, start) {
    Some('0'..<='9') => diagnostic_number_span(s, start)
    Some('-') =>
      match diagnostic_char_at(s, start + 1) {
        Some('0'..<='9') => diagnostic_number_span(s, start)
        _ => 1
      }
    Some('.') =>
      match diagnostic_char_at(s, start + 1) {
        Some(c) if diagnostic_char_is_ident(c) =>
          diagnostic_field_span(s, start)
        _ => 1
      }
    Some(c) if diagnostic_char_is_ident(c) => diagnostic_word_span(s, start)
    Some('"') => diagnostic_quoted_span(s, start)
    _ => 1
  }
}

///|
fn diagnostic_object_key_caret_length(
  line_text : String,
  line : Int32,
  column : Int32,
  prev : Position?,
) -> Int32 {
  let start = diagnostic_utf8_column_to_index(line_text, column)
  match prev {
    Some(prev) if prev.line == line && prev.column > column => {
      let error_index = diagnostic_utf8_column_to_index(line_text, prev.column)
      match diagnostic_object_key_colon_index(line_text, start) {
        Some(first_colon) if error_index > first_colon =>
          match diagnostic_object_key_recovery_colon(line_text, error_index) {
            Some(recovery_colon) =>
              if recovery_colon == error_index {
                diagnostic_span_to_utf8_bytes(
                  line_text,
                  start,
                  recovery_colon - start + 1,
                )
              } else {
                let end = diagnostic_trim_trailing_ws_before(
                  line_text, start, recovery_colon,
                )
                diagnostic_span_to_utf8_bytes(line_text, start, end - start)
              }
            None => {
              let len = line_text.length()
              let span = diagnostic_utf8_len_between(line_text, start, len) + 1
              if span > 0 {
                span
              } else {
                1
              }
            }
          }
        _ =>
          diagnostic_span_to_utf8_bytes(
            line_text,
            start,
            diagnostic_object_key_span(line_text, start),
          )
      }
    }
    _ =>
      diagnostic_span_to_utf8_bytes(
        line_text,
        start,
        diagnostic_object_key_span(line_text, start),
      )
  }
}

///|
fn diagnostic_unusual_field_caret_length(
  line_text : String,
  line : Int32,
  column : Int32,
  prev : Position?,
) -> Int32 {
  let start = diagnostic_utf8_column_to_index(line_text, column)
  match prev {
    Some(prev) if prev.line == line && prev.column > column => {
      let error_index = diagnostic_utf8_column_to_index(line_text, prev.column)
      let token_span = diagnostic_unexpected_token_span(line_text, error_index)
      let span = diagnostic_utf8_len_between(
        line_text,
        start,
        error_index + token_span,
      )
      if span > 0 {
        span
      } else {
        1
      }
    }
    _ => {
      let len = line_text.length()
      let span = diagnostic_utf8_len_between(line_text, start, len)
      if span > 0 {
        span
      } else {
        1
      }
    }
  }
}

///|
fn diagnostic_dollar_reference_span(line_text : String, start : Int32) -> Int32 {
  let len = line_text.length()
  let mut i = start
  if diagnostic_char_at(line_text, i) is Some('$') {
    i += 1
  }
  while i < len {
    match diagnostic_char_at(line_text, i) {
      Some(c) if diagnostic_char_is_ident(c) => i += 1
      _ => break
    }
  }
  let mut qualified = true
  while qualified {
    qualified = false
    if diagnostic_char_at(line_text, i) is Some(':') &&
      diagnostic_char_at(line_text, i + 1) is Some(':') &&
      diagnostic_char_at(line_text, i + 2) is Some(c) &&
      diagnostic_char_is_ident(c) {
      i += 3
      while i < len {
        match diagnostic_char_at(line_text, i) {
          Some(c) if diagnostic_char_is_ident(c) => i += 1
          _ => break
        }
      }
      qualified = true
    }
  }
  if diagnostic_char_at(line_text, i) is Some(':') {
    i += 1
    let mut depth = 0
    while i < len {
      match diagnostic_char_at(line_text, i) {
        Some('"') => i = diagnostic_skip_quoted_string(line_text, i)
        Some('(' | '[' | '{') => {
          depth += 1
          i += 1
        }
        Some(')' | ']') => {
          if depth > 0 {
            depth -= 1
          }
          i += 1
        }
        Some('}') =>
          if depth == 0 {
            break
          } else {
            depth -= 1
            i += 1
          }
        Some(',') => if depth == 0 { break } else { i += 1 }
        _ => i += 1
      }
    }
    i = diagnostic_trim_trailing_ws_before(line_text, start, i)
  }
  let span = diagnostic_utf8_len_between(line_text, start, i)
  if span > 0 {
    span
  } else {
    1
  }
}

///|
fn diagnostic_defined_caret_length(
  message : String,
  line_text : String,
  start : Int32,
) -> Int32 {
  if message.has_prefix("$*label-") {
    let len = line_text.length()
    let mut i = start
    while i < len {
      match diagnostic_char_at(line_text, i) {
        Some(c) if diagnostic_char_is_ident(c) => i += 1
        _ => break
      }
    }
    while i < len {
      match diagnostic_char_at(line_text, i) {
        Some(c) if diagnostic_char_is_ws(c) => i += 1
        _ => break
      }
    }
    if diagnostic_char_at(line_text, i) is Some('$') {
      i += 1
    }
    while i < len {
      match diagnostic_char_at(line_text, i) {
        Some(c) if diagnostic_char_is_ident(c) => i += 1
        _ => break
      }
    }
    let span = diagnostic_utf8_len_between(line_text, start, i)
    if span > 0 {
      span
    } else {
      1
    }
  } else if message.has_prefix("$") {
    diagnostic_dollar_reference_span(line_text, start)
  } else {
    match message.find("/") {
      Some(slash) if slash > 0 => slash
      _ => 1
    }
  }
}

///|
fn diagnostic_caret_length(
  input : StringView,
  offset : Int32,
  message : String,
  prev : Position?,
) -> Int32 {
  let pos = filter_offset_to_position(input, offset)
  let line_text = diagnostic_source_line_at(input, pos.line)
  let start = diagnostic_utf8_column_to_index(line_text, pos.column)
  let byte_start = if pos.column > 1 { pos.column - 1 } else { 0 }
  if message.has_prefix("May need parentheses around object key expression") {
    return diagnostic_object_key_caret_length(
      line_text,
      pos.line,
      pos.column,
      prev,
    )
  }
  if message.has_prefix(
      "try .[\"field\"] instead of .field for unusually named fields",
    ) {
    return diagnostic_unusual_field_caret_length(
      line_text,
      pos.line,
      pos.column,
      prev,
    )
  }
  if message.has_prefix("syntax error, unexpected end of file") {
    let len = builtin_utf8_byte_length(line_text)
    return if len > byte_start { len - byte_start } else { 1 }
  }
  if message.has_prefix("Possibly unterminated '") {
    let len = builtin_utf8_byte_length(line_text)
    return if len > byte_start { len - byte_start } else { 1 }
  }
  if message.has_prefix("syntax error, unexpected INVALID_CHARACTER") {
    return 1
  }
  let unit_span = if message.has_prefix("Module metadata must be ") {
    diagnostic_balanced_expression_span(line_text, start)
  } else if message.has_prefix("Import path must be constant") {
    diagnostic_quoted_span(line_text, start)
  } else if message.contains("\\uXXXX") {
    diagnostic_string_escape_token_span(line_text, start)
  } else if message.has_prefix("Invalid escape") {
    2
  } else if message.contains(" is not defined") {
    diagnostic_defined_caret_length(message, line_text, start)
  } else if message.has_prefix("Cannot use number") {
    diagnostic_number_span(line_text, start)
  } else if message.has_prefix("Cannot use boolean") ||
    message.has_prefix("Cannot use null") {
    diagnostic_word_span(line_text, start)
  } else if message.has_prefix("syntax error, unexpected LITERAL") {
    diagnostic_number_span(line_text, start)
  } else if message.has_prefix("syntax error, unexpected ..") {
    2
  } else if message.has_prefix("syntax error, unexpected ") {
    let span = diagnostic_operator_span(line_text, start)
    if span > 1 {
      span
    } else {
      1
    }
  } else if message.has_prefix("syntax error, unexpected FIELD") {
    diagnostic_field_span(line_text, start)
  } else if message.has_prefix("syntax error, unexpected IDENT") {
    diagnostic_word_span(line_text, start)
  } else {
    1
  }
  diagnostic_span_to_utf8_bytes(line_text, start, unit_span)
}
