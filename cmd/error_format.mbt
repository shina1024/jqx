///|
priv struct CompileDiagnosticLocation {
  message : String
  line : Int32
  column : Int32
}

///|
fn repeat_ascii_char(ch : Char, count : Int32) -> String {
  let buf = StringBuilder()
  let n = if count > 0 { count } else { 0 }
  for _ in 0..<n {
    buf.write_char(ch)
  }
  buf.to_string()
}

///|
fn source_line_at(source : String, line : Int32) -> String? {
  if line < 1 {
    return None
  }
  let len = source.length()
  let mut current = 1
  let mut start = 0
  let mut i = 0
  while i <= len {
    if current == line {
      let mut end = i
      while end < len && source.unsafe_get(end) != '\n' {
        end += 1
      }
      let mut text_end = end
      if text_end > start && source.unsafe_get(text_end - 1) == '\r' {
        text_end -= 1
      }
      return Some(source.exact_view(start~, end=text_end).to_owned())
    }
    if i >= len {
      break
    }
    if source.unsafe_get(i) == '\n' {
      current += 1
      start = i + 1
    }
    i += 1
  }
  None
}

///|
fn string_char_at(s : String, offset : Int32) -> Char? {
  if offset >= 0 && offset < s.length() {
    Some(s.unsafe_get(offset).to_int().unsafe_to_char())
  } else {
    None
  }
}

///|
fn string_char_is_ident(c : Char) -> Bool {
  c is ('a'..<='z' | 'A'..<='Z' | '_' | '0'..<='9')
}

///|
fn string_char_is_ascii_alnum(c : Char) -> Bool {
  c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9')
}

///|
fn string_char_is_ws(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

///|
fn string_starts_with_at(s : String, start : Int32, token : String) -> Bool {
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
fn scan_operator_span(s : String, start : Int32) -> Int32 {
  for
    token in [
      "//=", "?//", "//", "==", "!=", "<=", ">=", "|=", "+=", "-=", "*=", "/=", "%=",
    ] {
    if string_starts_with_at(s, start, token) {
      return token.length()
    }
  }
  1
}

///|
fn scan_number_span(s : String, start : Int32) -> Int32 {
  let len = s.length()
  let mut i = start
  if string_char_at(s, i) is Some('-') {
    i += 1
  }
  while i < len {
    match string_char_at(s, i) {
      Some(c) if c is ('0'..<='9') => i += 1
      _ => break
    }
  }
  if string_char_at(s, i) is Some('.') {
    i += 1
    while i < len {
      match string_char_at(s, i) {
        Some(c) if c is ('0'..<='9') => i += 1
        _ => break
      }
    }
  }
  match string_char_at(s, i) {
    Some('e' | 'E') => {
      i += 1
      match string_char_at(s, i) {
        Some('+' | '-') => i += 1
        _ => ()
      }
      while i < len {
        match string_char_at(s, i) {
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
fn scan_word_span(s : String, start : Int32) -> Int32 {
  let len = s.length()
  let mut i = start
  while i < len {
    match string_char_at(s, i) {
      Some(c) if string_char_is_ident(c) => i += 1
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
fn scan_field_span(s : String, start : Int32) -> Int32 {
  if string_char_at(s, start) is Some('.') {
    let len = s.length()
    let mut i = start + 1
    while i < len {
      match string_char_at(s, i) {
        Some(c) if string_char_is_ident(c) => i += 1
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
    scan_word_span(s, start)
  }
}

///|
fn scan_quoted_span(s : String, start : Int32) -> Int32 {
  if string_char_at(s, start) is Some('"') {
    let len = s.length()
    let mut i = start + 1
    let mut escaped = false
    while i < len {
      match string_char_at(s, i) {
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
fn scan_string_escape_token_span(s : String, start : Int32) -> Int32 {
  let len = s.length()
  let mut end = start
  while end < len {
    if string_char_at(s, end) != Some('\\') {
      break
    }
    if end + 1 >= len {
      break
    }
    match string_char_at(s, end + 1) {
      Some('(') => break
      Some('u') => {
        end += 2
        let mut count = 0
        while end < len && count < 4 {
          match string_char_at(s, end) {
            Some(c) if string_char_is_ascii_alnum(c) => {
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
fn scan_balanced_expression_span(s : String, start : Int32) -> Int32 {
  let len = s.length()
  match string_char_at(s, start) {
    Some('(' | '[' | '{') => {
      let mut i = start
      let mut depth = 0
      while i < len {
        match string_char_at(s, i) {
          Some('(' | '[' | '{') => depth += 1
          Some(')' | ']' | '}') => {
            depth -= 1
            if depth == 0 {
              i += 1
              break
            }
          }
          _ => ()
        }
        i += 1
      }
      let span = i - start
      if span > 0 {
        span
      } else {
        1
      }
    }
    _ => {
      let mut i = start
      while i < len {
        match string_char_at(s, i) {
          Some(';') => break
          _ => i += 1
        }
      }
      while i > start {
        match string_char_at(s, i - 1) {
          Some(c) if string_char_is_ws(c) => i -= 1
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
  }
}

///|
fn skip_quoted_string(s : String, start : Int32) -> Int32 {
  let len = s.length()
  let mut i = start + 1
  while i < len {
    match string_char_at(s, i) {
      Some('\\') => i += 2
      Some('"') => return i + 1
      _ => i += 1
    }
  }
  len
}

///|
fn scan_object_key_colon_index(s : String, start : Int32) -> Int32? {
  let len = s.length()
  let mut i = start
  let mut depth = 0
  while i < len {
    match string_char_at(s, i) {
      Some('"') => i = skip_quoted_string(s, i)
      Some('(' | '[' | '{') => {
        depth += 1
        i += 1
      }
      Some(')' | ']' | '}') => {
        if depth > 0 {
          depth -= 1
        }
        if depth == 0 && string_char_at(s, i) == Some('}') {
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
fn trim_trailing_ws_before(s : String, start : Int32, end : Int32) -> Int32 {
  let mut i = end
  while i > start {
    match string_char_at(s, i - 1) {
      Some(c) if string_char_is_ws(c) => i -= 1
      _ => break
    }
  }
  i
}

///|
fn scan_object_key_span(s : String, start : Int32) -> Int32 {
  let end = match scan_object_key_colon_index(s, start) {
    Some(colon) => colon
    None => start
  }
  let trimmed = trim_trailing_ws_before(s, start, end)
  let span = trimmed - start
  if span > 0 {
    span
  } else {
    1
  }
}

///|
fn line_next_non_ws(s : String, start : Int32) -> Int32 {
  let len = s.length()
  let mut i = start
  while i < len {
    match string_char_at(s, i) {
      Some(c) if string_char_is_ws(c) => i += 1
      _ => break
    }
  }
  i
}

///|
fn line_token_can_start_value(s : String, start : Int32) -> Bool {
  let len = s.length()
  let i = line_next_non_ws(s, start)
  if i >= len {
    return false
  }
  match string_char_at(s, i) {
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
        match string_char_at(s, i + 1) {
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
fn scan_object_key_recovery_colon(s : String, start : Int32) -> Int32? {
  let len = s.length()
  let mut i = start
  let mut depth = 0
  while i < len {
    match string_char_at(s, i) {
      Some('"') => i = skip_quoted_string(s, i)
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
        if line_token_can_start_value(s, i + 1) {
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
fn scan_unexpected_token_span(s : String, start : Int32) -> Int32 {
  if string_starts_with_at(s, start, "..") {
    return 2
  }
  let op_span = scan_operator_span(s, start)
  if op_span > 1 {
    return op_span
  }
  match string_char_at(s, start) {
    Some('0'..<='9') => scan_number_span(s, start)
    Some('-') =>
      match string_char_at(s, start + 1) {
        Some('0'..<='9') => scan_number_span(s, start)
        _ => 1
      }
    Some('.') =>
      match string_char_at(s, start + 1) {
        Some(c) if string_char_is_ident(c) => scan_field_span(s, start)
        _ => 1
      }
    Some(c) if string_char_is_ident(c) => scan_word_span(s, start)
    Some('"') => scan_quoted_span(s, start)
    _ => 1
  }
}

///|
fn object_key_caret_length(
  line_text : String,
  line : Int32,
  column : Int32,
  prev_location : CompileDiagnosticLocation?,
) -> Int32 {
  let start = if column > 1 { column - 1 } else { 0 }
  match prev_location {
    Some(prev) if prev.line == line && prev.column > column => {
      let error_index = prev.column - 1
      match scan_object_key_colon_index(line_text, start) {
        Some(first_colon) if error_index > first_colon =>
          match scan_object_key_recovery_colon(line_text, error_index) {
            Some(recovery_colon) =>
              if recovery_colon == error_index {
                recovery_colon - start + 1
              } else {
                let end = trim_trailing_ws_before(
                  line_text, start, recovery_colon,
                )
                let span = end - start
                if span > 0 {
                  span
                } else {
                  1
                }
              }
            None => {
              let len = line_text.length()
              let span = len - start + 1
              if span > 0 {
                span
              } else {
                1
              }
            }
          }
        _ => scan_object_key_span(line_text, start)
      }
    }
    _ => scan_object_key_span(line_text, start)
  }
}

///|
fn unusual_field_caret_length(
  line_text : String,
  line : Int32,
  column : Int32,
  prev_location : CompileDiagnosticLocation?,
) -> Int32 {
  let start = if column > 1 { column - 1 } else { 0 }
  match prev_location {
    Some(prev) if prev.line == line && prev.column > column => {
      let error_index = prev.column - 1
      let token_span = scan_unexpected_token_span(line_text, error_index)
      let span = error_index + token_span - start
      if span > 0 {
        span
      } else {
        1
      }
    }
    _ => {
      let len = line_text.length()
      let span = len - start
      if span > 0 {
        span
      } else {
        1
      }
    }
  }
}

///|
fn defined_caret_length(
  message : String,
  line_text : String,
  start : Int32,
) -> Int32 {
  if message.has_prefix("$*label-") {
    let len = line_text.length()
    let mut i = start
    while i < len {
      match string_char_at(line_text, i) {
        Some(c) if string_char_is_ident(c) => i += 1
        _ => break
      }
    }
    while i < len {
      match string_char_at(line_text, i) {
        Some(c) if string_char_is_ws(c) => i += 1
        _ => break
      }
    }
    if string_char_at(line_text, i) is Some('$') {
      i += 1
    }
    while i < len {
      match string_char_at(line_text, i) {
        Some(c) if string_char_is_ident(c) => i += 1
        _ => break
      }
    }
    let span = i - start
    if span > 0 {
      span
    } else {
      1
    }
  } else if message.has_prefix("$") {
    let len = line_text.length()
    let mut i = start
    if string_char_at(line_text, i) is Some('$') {
      i += 1
    }
    while i < len {
      match string_char_at(line_text, i) {
        Some(c) if string_char_is_ident(c) => i += 1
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
    match message.find("/") {
      Some(slash) if slash > 0 => slash
      _ => 1
    }
  }
}

///|
fn compile_caret_length(
  message : String,
  line_text : String,
  line : Int32,
  column : Int32,
  prev_location : CompileDiagnosticLocation?,
) -> Int32 {
  let start = if column > 1 { column - 1 } else { 0 }
  if message.has_prefix("May need parentheses around object key expression") {
    return object_key_caret_length(line_text, line, column, prev_location)
  }
  if message.has_prefix(
      "try .[\"field\"] instead of .field for unusually named fields",
    ) {
    return unusual_field_caret_length(line_text, line, column, prev_location)
  }
  if message.has_prefix("syntax error, unexpected end of file") {
    let len = line_text.length()
    return if len > start { len - start } else { 1 }
  }
  if message.has_prefix("Possibly unterminated '") {
    let len = line_text.length()
    return if len > start { len - start } else { 1 }
  }
  if message.has_prefix("Module metadata must be ") {
    return scan_balanced_expression_span(line_text, start)
  }
  if message.has_prefix("Import path must be constant") {
    return scan_quoted_span(line_text, start)
  }
  if message.contains("\\uXXXX") {
    return scan_string_escape_token_span(line_text, start)
  }
  if message.has_prefix("Invalid escape") {
    return 2
  }
  if message.contains(" is not defined") {
    return defined_caret_length(message, line_text, start)
  }
  if message.has_prefix("Cannot use number") {
    return scan_number_span(line_text, start)
  }
  if message.has_prefix("Cannot use boolean") ||
    message.has_prefix("Cannot use null") {
    return scan_word_span(line_text, start)
  }
  if message.has_prefix("syntax error, unexpected LITERAL") {
    return scan_number_span(line_text, start)
  }
  if message.has_prefix("syntax error, unexpected ..") {
    return 2
  }
  if message.has_prefix("syntax error, unexpected ") {
    let span = scan_operator_span(line_text, start)
    if span > 1 {
      return span
    }
  }
  if message.has_prefix("syntax error, unexpected FIELD") {
    return scan_field_span(line_text, start)
  }
  if message.has_prefix("syntax error, unexpected IDENT") {
    return scan_word_span(line_text, start)
  }
  1
}

///|
fn parse_compile_diagnostic_line(line : String) -> CompileDiagnosticLocation? {
  let marker = " at <top-level>, line "
  match line.find(marker) {
    Some(marker_index) => {
      let base = line.exact_view(end=marker_index).to_owned()
      let line_start = marker_index + marker.length()
      let rest = line.exact_view(start=line_start).to_owned()
      match rest.find(", column ") {
        Some(column_marker) => {
          let line_part = rest.exact_view(end=column_marker).to_owned()
          let column_start = column_marker + ", column ".length()
          let column_part_full = rest.exact_view(start=column_start).to_owned()
          let column_part = if column_part_full.has_suffix(":") {
            column_part_full
            .exact_view(end=column_part_full.length() - 1)
            .to_owned()
          } else {
            column_part_full
          }
          let parsed_line = try @string.parse_int(line_part) catch {
            _ => None
          } noraise {
            value => Some(value)
          }
          let parsed_column = try @string.parse_int(column_part) catch {
            _ => None
          } noraise {
            value => Some(value)
          }
          match (parsed_line, parsed_column) {
            (Some(line_number), Some(column_number)) =>
              Some({ message: base, line: line_number, column: column_number, })
            _ => None
          }
        }
        None => None
      }
    }
    None => None
  }
}

///|
fn render_compile_diagnostic_block(
  out : Array[String],
  message : String,
  line : Int32,
  column : Int32,
  caret_length : Int32,
  source : String,
) -> Unit {
  out.push(
    "jqx: error: " +
    message +
    " at <top-level>, line " +
    line.to_string() +
    ", column " +
    column.to_string() +
    ":",
  )
  match source_line_at(source, line) {
    Some(line_text) => {
      out.push("    " + line_text)
      let spaces = if column > 1 { column - 1 } else { 0 }
      out.push(
        "    " +
        repeat_ascii_char(' ', spaces) +
        repeat_ascii_char('^', caret_length),
      )
    }
    None => ()
  }
}

///|
fn render_compile_error(
  err : @lib.FilterError,
  source : String,
) -> Array[String] {
  let out = []
  let mut error_count = 0
  match err {
    InvalidChar({ line, column, }, _) => {
      error_count = 1
      render_compile_diagnostic_block(
        out, "syntax error, unexpected INVALID_CHARACTER", line, column, 1, source,
      )
    }
    InvalidEof({ line, column, }) => {
      error_count = 1
      let line_text = match source_line_at(source, line) {
        Some(text) => text
        None => ""
      }
      let caret_length = compile_caret_length(
        "syntax error, unexpected end of file",
        line_text,
        line,
        column,
        None,
      )
      render_compile_diagnostic_block(
        out, "syntax error, unexpected end of file", line, column, caret_length,
        source,
      )
    }
    InvalidNumber({ line, column, }, text) => {
      error_count = 1
      render_compile_diagnostic_block(
        out,
        "Invalid number " + text,
        line,
        column,
        text.length(),
        source,
      )
    }
    Diagnostics(lines) => {
      let mut previous_location : CompileDiagnosticLocation? = None
      for line in lines {
        if line.length() == 0 {
          continue
        }
        error_count += 1
        match parse_compile_diagnostic_line(line) {
          Some(location) => {
            let line_text = match source_line_at(source, location.line) {
              Some(text) => text
              None => ""
            }
            let caret_length = compile_caret_length(
              location.message,
              line_text,
              location.line,
              location.column,
              previous_location,
            )
            render_compile_diagnostic_block(
              out,
              location.message,
              location.line,
              location.column,
              caret_length,
              source,
            )
            previous_location = Some(location)
          }
          None => {
            previous_location = None
            out.push("jqx: error: " + line)
            if !line.has_prefix("Top-level program not given") {
              out.push("")
            }
          }
        }
      }
    }
  }
  if error_count == 0 {
    out.push("jqx: error: " + err.to_string())
    error_count = 1
  }
  let suffix = if error_count == 1 {
    " compile error"
  } else {
    " compile errors"
  }
  out.push("jqx: " + error_count.to_string() + suffix)
  out
}

///|
fn render_parse_error(message : String) -> String {
  "jqx: parse error: " + message
}

///|
fn runtime_origin_location(filename : @lib.Value, line : Int32) -> String {
  match filename {
    String(name) => " (at " + name + ":" + line.to_string() + ")"
    _ => " (at <unknown>)"
  }
}

///|
fn render_runtime_error(
  message : String,
  location : String,
  not_a_string~ : Bool = false,
) -> String {
  if not_a_string {
    "jqx: error" + location + " (not a string): " + message
  } else {
    "jqx: error" + location + ": " + message
  }
}
