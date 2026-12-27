///|
priv struct FilterCursor {
  mut offset : Int32
  input : StringView
  end_offset : Int32
  mut gensym : Int32
  compile_context : CompileContext
  mut nesting_depth : Int32
  mut error_consumed : Bool
}

///|
priv enum UpdateAssignOp {
  Set
  Update
  Add
  Sub
  Mul
  Div
  Mod
  Fallback
}

///|
priv enum AsPattern {
  Var(String)
  Array(Array[AsPattern])
  Object(Array[AsObjectPatternEntry])
}

///|
priv struct AsObjectPatternEntry {
  key : Filter
  bindings : Array[AsPattern]
}

///|
fn FilterCursor::make_with_compile_context(
  input : StringView,
  compile_context : CompileContext,
) -> FilterCursor {
  {
    offset: 0,
    input,
    end_offset: input.length(),
    gensym: 0,
    compile_context,
    nesting_depth: 0,
    error_consumed: false,
  }
}

///|
fn FilterCursor::make_with_range(
  input : StringView,
  compile_context : CompileContext,
  start : Int32,
  end : Int32,
) -> FilterCursor {
  {
    offset: start,
    input,
    end_offset: end,
    gensym: 0,
    compile_context,
    nesting_depth: 0,
    error_consumed: false,
  }
}

///|
fn filter_offset_to_position(input : StringView, offset : Int32) -> Position {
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
fn filter_position_to_offset(input : StringView, pos : Position) -> Int32 {
  let mut offset = 0
  let mut line = 1
  let mut column = 1
  while offset < input.length() {
    if line == pos.line && column == pos.column {
      return offset
    }
    let ch = input.unsafe_get(offset).to_int().unsafe_to_char()
    offset += 1
    if ch == '\n' {
      line += 1
      column = 1
    } else {
      column += 1
    }
  }
  offset
}

///|
fn filter_eof_token_start_offset(input : StringView, len : Int32) -> Int32 {
  if len <= 0 {
    return 0
  }
  let last = input.unsafe_get(len - 1).to_int().unsafe_to_char()
  if len >= 3 {
    let a = input.unsafe_get(len - 3).to_int().unsafe_to_char()
    let b = input.unsafe_get(len - 2).to_int().unsafe_to_char()
    if a == '/' && b == '/' && last == '=' {
      return len - 3
    }
    if a == '?' && b == '/' && last == '/' {
      return len - 3
    }
  }
  if len >= 2 {
    let prev = input.unsafe_get(len - 2).to_int().unsafe_to_char()
    if last == '=' &&
      (
        prev == '=' ||
        prev == '!' ||
        prev == '<' ||
        prev == '>' ||
        prev == '|' ||
        prev == '+' ||
        prev == '-' ||
        prev == '*' ||
        prev == '/' ||
        prev == '%'
      ) {
      return len - 2
    }
    if last == '/' && prev == '/' {
      return len - 2
    }
  }
  if last is ('0'..<='9') {
    let mut start = len - 1
    while start > 0 {
      let prev = input.unsafe_get(start - 1).to_int().unsafe_to_char()
      if prev is ('0'..<='9' | '.') {
        start -= 1
      } else {
        break
      }
    }
    if start > 0 {
      let prev = input.unsafe_get(start - 1).to_int().unsafe_to_char()
      if prev == '+' || prev == '-' {
        if start >= 2 {
          let before = input.unsafe_get(start - 2).to_int().unsafe_to_char()
          if before == 'e' || before == 'E' {
            start -= 2
            while start > 0 {
              let digit = input.unsafe_get(start - 1).to_int().unsafe_to_char()
              if digit is ('0'..<='9' | '.') {
                start -= 1
              } else {
                break
              }
            }
          }
        }
      } else if prev == 'e' || prev == 'E' {
        start -= 1
        while start > 0 {
          let digit = input.unsafe_get(start - 1).to_int().unsafe_to_char()
          if digit is ('0'..<='9' | '.') {
            start -= 1
          } else {
            break
          }
        }
      }
    }
    return start
  }
  if last == '"' {
    return len - 1
  }
  if last is ('a'..<='z' | 'A'..<='Z' | '_') {
    let mut start = len - 1
    while start > 0 {
      let prev = input.unsafe_get(start - 1).to_int().unsafe_to_char()
      if prev is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_') {
        start -= 1
      } else if prev == ':' &&
        start >= 2 &&
        input.unsafe_get(start - 2).to_int().unsafe_to_char() == ':' {
        start -= 2
      } else {
        break
      }
    }
    if start > 0 {
      let prev = input.unsafe_get(start - 1).to_int().unsafe_to_char()
      if prev == '$' || prev == '.' {
        start -= 1
      }
    }
    return start
  }
  len - 1
}

///|
fn filter_eof_position(input : StringView) -> Position {
  let len = input.length()
  if len == 0 {
    return { line: 1, column: 1, }
  }
  let mut trimmed = len
  while trimmed > 0 {
    match input.unsafe_get(trimmed - 1).to_int().unsafe_to_char() {
      ' ' | '\t' | '\r' | '\n' => trimmed -= 1
      _ => break
    }
  }
  let offset = if trimmed < len {
    trimmed
  } else {
    filter_eof_token_start_offset(input, len)
  }
  filter_offset_to_position(input, offset)
}

///|
fn filter_position_suffix(input : StringView, offset : Int32) -> String {
  let pos = filter_offset_to_position(input, offset)
  "at <top-level>, line " +
  pos.line.to_string() +
  ", column " +
  pos.column.to_string() +
  ":"
}

///|
fn filter_char_is_ws(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

///|
fn filter_skip_string(input : StringView, start : Int32, end : Int32) -> Int32 {
  let mut i = start + 1
  while i < end {
    let ch = input.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '\\' {
      i += 2
    } else if ch == '"' {
      return i + 1
    } else {
      i += 1
    }
  }
  end
}

///|
fn filter_next_non_ws(input : StringView, start : Int32, end : Int32) -> Int32 {
  let mut i = start
  while i < end {
    if filter_char_is_ws(input.unsafe_get(i).to_int().unsafe_to_char()) {
      i += 1
    } else {
      break
    }
  }
  i
}

///|
fn filter_token_starts_object_value(
  input : StringView,
  start : Int32,
  end : Int32,
) -> Bool {
  let i = filter_next_non_ws(input, start, end)
  if i >= end {
    return false
  }
  let ch = input.unsafe_get(i).to_int().unsafe_to_char()
  if ch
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
    | '.') {
    return true
  }
  if ch == '@' && i + 1 < end {
    let next = input.unsafe_get(i + 1).to_int().unsafe_to_char()
    return next is ('a'..<='z' | 'A'..<='Z' | '_')
  }
  false
}

///|
fn filter_find_object_recovery_colon(
  input : StringView,
  search_start : Int32,
  end : Int32,
) -> Int32? {
  let mut i = search_start
  let mut brace_depth = 1
  while i < end {
    let ch = input.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '"' {
      i = filter_skip_string(input, i, end)
    } else if ch == '{' {
      brace_depth += 1
      i += 1
    } else if ch == '}' {
      if brace_depth == 1 {
        return None
      }
      brace_depth -= 1
      i += 1
    } else if ch == ':' && brace_depth == 1 {
      if filter_token_starts_object_value(input, i + 1, end) {
        return Some(i)
      }
      i += 1
    } else {
      i += 1
    }
  }
  None
}

///|
fn filter_parse_diagnostic_position(line : String) -> Position? {
  let marker = " at <top-level>, line "
  match line.find(marker) {
    Some(marker_index) => {
      let rest_start = marker_index + marker.length()
      let rest = line.exact_view(start=rest_start)
      match rest.find(", column ") {
        Some(column_marker) => {
          let line_part = rest.exact_view(end=column_marker).to_owned()
          let column_start = column_marker + ", column ".length()
          let column_full = rest.exact_view(start=column_start)
          let column_part = if column_full.has_suffix(":") {
            column_full.exact_view(end=column_full.length() - 1).to_owned()
          } else {
            column_full.to_owned()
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
              Some({ line: line_number, column: column_number, })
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
fn filter_error_first_offset(input : StringView, err : FilterError) -> Int32? {
  match err {
    Diagnostics(lines) => {
      for line in lines {
        if line.length() > 0 {
          match filter_parse_diagnostic_position(line) {
            Some(pos) => return Some(filter_position_to_offset(input, pos))
            None => ()
          }
        }
      }
      None
    }
    InvalidChar(pos, _) => Some(filter_position_to_offset(input, pos))
    InvalidEof(pos) => Some(filter_position_to_offset(input, pos))
    InvalidNumber(pos, _) => Some(filter_position_to_offset(input, pos))
  }
}

///|
fn filter_error_to_diagnostics(
  input : StringView,
  err : FilterError,
) -> Array[String]? {
  match err {
    Diagnostics(lines) => Some(lines)
    InvalidChar(pos, _) => {
      let offset = filter_position_to_offset(input, pos)
      Some([
        "syntax error, unexpected INVALID_CHARACTER " +
        filter_position_suffix(input, offset),
      ])
    }
    InvalidEof(pos) => {
      let offset = filter_position_to_offset(input, pos)
      Some([
        "syntax error, unexpected end of file " +
        filter_position_suffix(input, offset),
      ])
    }
    InvalidNumber(_, _) => None
  }
}

///|
fn filter_error_should_skip_object_hint(err : FilterError) -> Bool {
  match err {
    Diagnostics(lines) =>
      if lines.length() == 0 {
        false
      } else {
        let first = lines[0]
        first.has_prefix("Cannot use ") ||
        first.has_prefix("Invalid ") ||
        first.contains("QQSTRING_TEXT") ||
        first.contains("QQSTRING_INTERP")
      }
    _ => false
  }
}

///|
fn[T] FilterCursor::raise_diagnostic(
  _ctx : FilterCursor,
  lines : Array[String],
) -> T raise FilterError {
  raise Diagnostics(lines)
}

///|
fn[T] FilterCursor::raise_diagnostic_at(
  ctx : FilterCursor,
  offset : Int32,
  prefix : String,
) -> T raise FilterError {
  ctx.raise_diagnostic([
    prefix + " " + filter_position_suffix(ctx.input, offset),
  ])
}

///|
fn[T] FilterCursor::raise_syntax_error_at(
  ctx : FilterCursor,
  offset : Int32,
  unexpected : String,
  expecting? : String,
) -> T raise FilterError {
  let prefix = match expecting {
    Some(exp) => "syntax error, unexpected " + unexpected + ", expecting " + exp
    None => "syntax error, unexpected " + unexpected
  }
  ctx.raise_diagnostic_at(offset, prefix)
}

///|
fn filter_is_ident_start(c : Char) -> Bool {
  c is ('a'..<='z' | 'A'..<='Z' | '_')
}

///|
fn filter_input_starts_with(
  input : StringView,
  offset : Int32,
  token : String,
) -> Bool {
  if offset < 0 || offset + token.length() > input.length() {
    return false
  }
  for i in 0..<token.length() {
    if input.unsafe_get(offset + i).to_int() != token.unsafe_get(i).to_int() {
      return false
    }
  }
  true
}

///|
fn filter_unexpected_token_name(input : StringView, offset : Int32) -> String {
  if offset < 0 || offset >= input.length() {
    return "INVALID_CHARACTER"
  }
  if filter_input_starts_with(input, offset, "//=") {
    return "//="
  }
  if filter_input_starts_with(input, offset, "?//") {
    return "?//"
  }
  for
    token in ["//", "==", "!=", "<=", ">=", "|=", "+=", "-=", "*=", "/=", "%="] {
    if filter_input_starts_with(input, offset, token) {
      return token
    }
  }
  if filter_input_starts_with(input, offset, "..") {
    return ".."
  }
  let ch = input.unsafe_get(offset).to_int().unsafe_to_char()
  if ch is ('0'..<='9') {
    return "LITERAL"
  }
  if ch == '-' {
    if offset + 1 < input.length() {
      let next = input.unsafe_get(offset + 1).to_int().unsafe_to_char()
      if next is ('0'..<='9') {
        return "LITERAL"
      }
    }
  }
  if ch == '.' {
    if offset + 1 < input.length() {
      let next = input.unsafe_get(offset + 1).to_int().unsafe_to_char()
      if next is ('0'..<='9') {
        return "LITERAL"
      }
      if filter_is_ident_start(next) {
        return "FIELD"
      }
    }
    return "'.'"
  }
  if filter_is_ident_start(ch) {
    return "IDENT"
  }
  match ch {
    ')' => "')'"
    ']' => "']'"
    '}' => "'}'"
    ',' => "','"
    ';' => "';'"
    ':' => "':'"
    '|' => "'|'"
    '(' => "'('"
    '[' => "'['"
    '{' => "'{'"
    '*' => "'*'"
    '/' => "'/'"
    '%' => "'%'"
    '+' => "'+'"
    '-' => "'-'"
    '=' => "'='"
    '<' => "'<'"
    '>' => "'>'"
    '?' => "'?'"
    '"' => "QQSTRING_START"
    _ => "INVALID_CHARACTER"
  }
}

///|
fn[T] FilterCursor::raise_unexpected_at(
  ctx : FilterCursor,
  offset : Int32,
  expecting? : String,
) -> T raise FilterError {
  ctx.raise_syntax_error_at(
    offset,
    filter_unexpected_token_name(ctx.input, offset),
    expecting?,
  )
}

///|
fn[T] FilterCursor::raise_eof_expecting(
  ctx : FilterCursor,
  expecting? : String,
) -> T raise FilterError {
  let pos = filter_eof_position(ctx.input)
  match expecting {
    Some(exp) =>
      ctx.raise_diagnostic([
        "syntax error, unexpected end of file, expecting " +
        exp +
        " at <top-level>, line " +
        pos.line.to_string() +
        ", column " +
        pos.column.to_string() +
        ":",
      ])
    None => raise InvalidEof(pos)
  }
}

///|
fn filter_last_non_ws_offset(input : StringView, end_offset : Int32) -> Int32? {
  let mut i = end_offset - 1
  while i >= 0 {
    let ch = input.unsafe_get(i).to_int().unsafe_to_char()
    if ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' {
      i -= 1
    } else {
      return Some(i)
    }
  }
  None
}

///|
fn[T] FilterCursor::raise_invalid_escape_at(
  ctx : FilterCursor,
  backslash_offset : Int32,
  escaped_char : Char,
) -> T raise FilterError {
  let snippet = "\"\\" + escaped_char.to_string() + "\""
  let prefix = "Invalid escape at line 1, column 4 (while parsing '" +
    snippet +
    "')"
  ctx.raise_diagnostic_at(backslash_offset, prefix)
}

///|
fn[T] FilterCursor::invalid_char(
  ctx : FilterCursor,
  shift~ : Int32 = 0,
) -> T raise FilterError {
  let offset = ctx.offset + shift
  let replacement_char : Char = '\u{fffd}'
  raise InvalidChar(
    filter_offset_to_position(ctx.input, offset),
    ctx.input.get_char(offset).unwrap_or(replacement_char),
  )
}

///|
fn FilterCursor::read_char(ctx : FilterCursor) -> Char? {
  if ctx.offset < ctx.end_offset {
    let c = ctx.input.unsafe_get(ctx.offset).to_int()
    ctx.offset += 1
    Some(c.unsafe_to_char())
  } else {
    None
  }
}

///|
fn FilterCursor::peek_char(ctx : FilterCursor) -> Char? {
  let saved = ctx.offset
  let c = ctx.read_char()
  ctx.offset = saved
  c
}

///|
fn is_ident_continue(c : Char) -> Bool {
  c is ('a'..<='z' | 'A'..<='Z' | '_' | '0'..<='9')
}

///|
fn FilterCursor::try_keyword(ctx : FilterCursor, kw : String) -> Bool {
  let saved = ctx.offset
  for ch in kw {
    match ctx.read_char() {
      Some(c) if c == ch => ()
      _ => {
        ctx.offset = saved
        return false
      }
    }
  }
  match ctx.peek_char() {
    Some(c) if is_ident_continue(c) => {
      ctx.offset = saved
      false
    }
    _ => true
  }
}

///|
fn FilterCursor::peek_keyword(ctx : FilterCursor, kw : String) -> Bool {
  ctx.skip_ws()
  let saved = ctx.offset
  let ok = ctx.try_keyword(kw)
  ctx.offset = saved
  ok
}

///|
fn FilterCursor::try_qslash_fallback_sep(ctx : FilterCursor) -> Bool {
  ctx.skip_ws()
  let saved = ctx.offset
  match ctx.read_char() {
    Some('?') =>
      match ctx.read_char() {
        Some('/') =>
          match ctx.read_char() {
            Some('/') => true
            _ => {
              ctx.offset = saved
              false
            }
          }
        _ => {
          ctx.offset = saved
          false
        }
      }
    _ => {
      ctx.offset = saved
      false
    }
  }
}

///|
fn FilterCursor::skip_ws(ctx : FilterCursor) -> Unit {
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
fn FilterCursor::expect_char(
  ctx : FilterCursor,
  c : Char,
) -> Unit raise FilterError {
  ctx.skip_ws()
  match ctx.read_char() {
    Some(ch) if ch == c => ()
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise InvalidEof(filter_eof_position(ctx.input))
  }
}

///|
fn FilterCursor::parse_identifier(
  ctx : FilterCursor,
) -> String raise FilterError {
  ctx.skip_ws()
  let start = ctx.offset
  match ctx.read_char() {
    Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_') => ()
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise InvalidEof(filter_eof_position(ctx.input))
  }
  while ctx.offset < ctx.end_offset {
    match ctx.peek_char() {
      Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_' | '0'..<='9') =>
        ignore(ctx.read_char())
      _ => break
    }
  }
  ctx.input.exact_view(start~, end=ctx.offset).to_owned()
}

///|
fn FilterCursor::try_double_colon(ctx : FilterCursor) -> Bool {
  let saved = ctx.offset
  match (ctx.read_char(), ctx.read_char()) {
    (Some(':'), Some(':')) => true
    _ => {
      ctx.offset = saved
      false
    }
  }
}

///|
fn FilterCursor::parse_qualified_identifier(
  ctx : FilterCursor,
) -> String raise FilterError {
  let mut name = ctx.parse_identifier()
  while ctx.try_double_colon() {
    name = name + "::" + ctx.parse_identifier()
  }
  name
}

///|
fn FilterCursor::parse_int(ctx : FilterCursor) -> Int32 raise FilterError {
  ctx.skip_ws()
  let start = ctx.offset
  match ctx.read_char() {
    Some('-') => ()
    Some(c) if c is ('0'..<='9') => ()
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise InvalidEof(filter_eof_position(ctx.input))
  }
  while ctx.offset < ctx.end_offset {
    match ctx.peek_char() {
      Some(c) if c is ('0'..<='9') => ignore(ctx.read_char())
      _ => break
    }
  }
  let end = ctx.offset
  let s = ctx.input.exact_view(start~, end~)
  try @string.parse_int64(s) catch {
    _ =>
      raise InvalidNumber(
        filter_offset_to_position(ctx.input, start),
        s.to_owned(),
      )
  } noraise {
    v => v.to_int()
  }
}

///|
fn FilterCursor::parse_optional_int(
  ctx : FilterCursor,
) -> Int32? raise FilterError {
  ctx.skip_ws()
  match ctx.peek_char() {
    Some('-') => Some(ctx.parse_int())
    Some(c) => if c is ('0'..<='9') { Some(ctx.parse_int()) } else { None }
    None => None
  }
}

///|
fn filter_string_ascii_alnum(c : Char) -> Bool {
  c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9')
}

///|
fn filter_hex_nibble(c : Char) -> Int32? {
  if c is ('0'..<='9') {
    Some(c.to_int() - '0'.to_int())
  } else if c is ('a'..<='f') {
    Some(c.to_int() - 'a'.to_int() + 10)
  } else if c is ('A'..<='F') {
    Some(c.to_int() - 'A'.to_int() + 10)
  } else {
    None
  }
}

///|
fn filter_parse_hex4(s : String, start : Int32) -> Int32? {
  if start < 0 || start + 4 > s.length() {
    return None
  }
  let mut value = 0
  for i in 0..<4 {
    let ch = s.unsafe_get(start + i).to_int().unsafe_to_char()
    match filter_hex_nibble(ch) {
      Some(digit) => value = (value << 4) | digit
      None => return None
    }
  }
  Some(value)
}

///|
fn FilterCursor::scan_string_escape_token(
  ctx : FilterCursor,
) -> (Int32, String) {
  let start = ctx.offset
  let mut end = start
  let input = ctx.input
  while end < ctx.end_offset {
    let ch = input.unsafe_get(end).to_int().unsafe_to_char()
    if ch != '\\' {
      break
    }
    if end + 1 >= ctx.end_offset {
      break
    }
    let next = input.unsafe_get(end + 1).to_int().unsafe_to_char()
    if next == '(' {
      break
    }
    if next == 'u' {
      end += 2
      let mut count = 0
      while end < ctx.end_offset && count < 4 {
        let digit = input.unsafe_get(end).to_int().unsafe_to_char()
        if filter_string_ascii_alnum(digit) {
          end += 1
          count += 1
        } else {
          break
        }
      }
    } else {
      end += 2
    }
  }
  (start, input.exact_view(start~, end~).to_owned())
}

///|
fn FilterCursor::string_escape_error_line(
  ctx : FilterCursor,
  backslash_offset : Int32,
  snippet : String,
  message : String,
) -> String {
  let prefix = message +
    " at line 1, column " +
    snippet.length().to_string() +
    " (while parsing '" +
    snippet +
    "')"
  prefix + " " + filter_position_suffix(ctx.input, backslash_offset)
}

///|
fn FilterCursor::decode_string_escape_token(
  ctx : FilterCursor,
  token : String,
  backslash_offset : Int32,
) -> (String, Array[String]) {
  let snippet = "\"" + token + "\""
  let errors : Array[String] = []
  let buf = StringBuilder()
  let mut i = 0
  while i < token.length() {
    if token.unsafe_get(i).to_int().unsafe_to_char() != '\\' {
      buf.write_char(token.unsafe_get(i).to_int().unsafe_to_char())
      i += 1
      continue
    }
    if i + 1 >= token.length() {
      errors.push(
        ctx.string_escape_error_line(
          backslash_offset, snippet, "Invalid escape",
        ),
      )
      return (buf.to_string(), errors)
    }
    let ch = token.unsafe_get(i + 1).to_int().unsafe_to_char()
    match ch {
      'b' => {
        buf.write_char('\b')
        i += 2
      }
      'f' => {
        buf.write_char('\u{0C}')
        i += 2
      }
      'n' => {
        buf.write_char('\n')
        i += 2
      }
      'r' => {
        buf.write_char('\r')
        i += 2
      }
      't' => {
        buf.write_char('\t')
        i += 2
      }
      '"' => {
        buf.write_char('"')
        i += 2
      }
      '\\' => {
        buf.write_char('\\')
        i += 2
      }
      '/' => {
        buf.write_char('/')
        i += 2
      }
      'u' => {
        if i + 6 > token.length() {
          errors.push(
            ctx.string_escape_error_line(
              backslash_offset, snippet, "Invalid \\uXXXX escape",
            ),
          )
          return (buf.to_string(), errors)
        }
        let code = match filter_parse_hex4(token, i + 2) {
          Some(value) => value
          None => {
            errors.push(
              ctx.string_escape_error_line(
                backslash_offset, snippet, "Invalid characters in \\uXXXX escape",
              ),
            )
            return (buf.to_string(), errors)
          }
        }
        i += 6
        let mut codepoint = code
        if code >= 0xD800 && code <= 0xDBFF {
          if i + 6 > token.length() ||
            token.unsafe_get(i).to_int().unsafe_to_char() != '\\' ||
            token.unsafe_get(i + 1).to_int().unsafe_to_char() != 'u' {
            errors.push(
              ctx.string_escape_error_line(
                backslash_offset, snippet, "Invalid \\uXXXX\\uXXXX surrogate pair escape",
              ),
            )
            return (buf.to_string(), errors)
          }
          let low = match filter_parse_hex4(token, i + 2) {
            Some(value) => value
            None => {
              errors.push(
                ctx.string_escape_error_line(
                  backslash_offset, snippet, "Invalid \\uXXXX\\uXXXX surrogate pair escape",
                ),
              )
              return (buf.to_string(), errors)
            }
          }
          if low < 0xDC00 || low > 0xDFFF {
            errors.push(
              ctx.string_escape_error_line(
                backslash_offset, snippet, "Invalid \\uXXXX\\uXXXX surrogate pair escape",
              ),
            )
            return (buf.to_string(), errors)
          }
          codepoint = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
          i += 6
        }
        if codepoint > 0x10FFFF || (codepoint >= 0xDC00 && codepoint <= 0xDFFF) {
          codepoint = 0xFFFD
        }
        buf.write_char(codepoint.unsafe_to_char())
      }
      _ => {
        errors.push(
          ctx.string_escape_error_line(
            backslash_offset, snippet, "Invalid escape",
          ),
        )
        return (buf.to_string(), errors)
      }
    }
  }
  (buf.to_string(), errors)
}

///|
fn[T] FilterCursor::raise_string_content_eof(
  ctx : FilterCursor,
  segment_start : Int32,
  errors : Array[String],
) -> T raise FilterError {
  let line = "syntax error, unexpected end of file, expecting QQSTRING_TEXT or QQSTRING_INTERP_START or QQSTRING_END " +
    filter_position_suffix(ctx.input, segment_start)
  if errors.length() > 0 {
    errors.push(line)
    raise Diagnostics(errors)
  }
  raise Diagnostics([line])
}

///|
fn filter_interpolation_expecting_after(c : Char) -> String? {
  match c {
    '|'
    | ','
    | '+'
    | '-'
    | '*'
    | '/'
    | '%'
    | '<'
    | '>'
    | '='
    | '!'
    | '('
    | '['
    | '{'
    | ';'
    | ':' => None
    _ => Some("QQSTRING_INTERP_END or '|' or ','")
  }
}

///|
fn[T] FilterCursor::raise_interpolation_eof(
  ctx : FilterCursor,
  backslash_offset : Int32,
  expr_start : Int32,
) -> T raise FilterError {
  if ctx.offset <= expr_start {
    return ctx.raise_syntax_error_at(backslash_offset, "end of file")
  }
  match filter_last_non_ws_offset(ctx.input, ctx.offset) {
    None => ctx.raise_syntax_error_at(backslash_offset, "end of file")
    Some(last) => {
      let has_trailing_ws = last + 1 < ctx.offset
      let offset = if has_trailing_ws { last + 1 } else { last }
      let ch = ctx.input.unsafe_get(last).to_int().unsafe_to_char()
      ctx.raise_syntax_error_at(
        offset,
        "end of file",
        expecting?=filter_interpolation_expecting_after(ch),
      )
    }
  }
}

///|
fn FilterCursor::parse_string_literal(
  ctx : FilterCursor,
) -> String raise FilterError {
  ctx.skip_ws()
  let quote_offset = ctx.offset
  match ctx.read_char() {
    Some('"') => ()
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
  }
  let buf = StringBuilder()
  let errors : Array[String] = []
  let mut segment_start = quote_offset
  let mut closed = false
  while !closed {
    let run_start = ctx.offset
    while ctx.offset < ctx.end_offset {
      let ch = ctx.input.unsafe_get(ctx.offset).to_int().unsafe_to_char()
      if ch == '\\' || ch == '"' {
        break
      }
      ctx.offset += 1
    }
    if ctx.offset > run_start {
      buf.write_view(ctx.input.exact_view(start=run_start, end=ctx.offset))
      segment_start = run_start
    }
    if ctx.offset >= ctx.end_offset {
      ctx.raise_string_content_eof(segment_start, errors)
    }
    let ch = ctx.input.unsafe_get(ctx.offset).to_int().unsafe_to_char()
    if ch == '"' {
      ctx.offset += 1
      closed = true
      continue
    }
    let backslash_offset = ctx.offset
    ctx.offset += 1
    match ctx.peek_char() {
      None =>
        ctx.raise_syntax_error_at(
          backslash_offset,
          "INVALID_CHARACTER",
          expecting="QQSTRING_TEXT or QQSTRING_INTERP_START or QQSTRING_END",
        )
      Some('(') => ctx.raise_invalid_escape_at(backslash_offset, '(')
      Some(_) => {
        ctx.offset = backslash_offset
        let (_, token) = ctx.scan_string_escape_token()
        ctx.offset += token.length()
        let (decoded, escape_errors) = ctx.decode_string_escape_token(
          token, backslash_offset,
        )
        for line in escape_errors {
          errors.push(line)
        }
        buf.write_string(decoded)
        segment_start = backslash_offset
      }
    }
  }
  if errors.length() > 0 {
    raise Diagnostics(errors)
  }
  buf.to_string()
}

///|
fn FilterCursor::parse_string_parts(
  ctx : FilterCursor,
  format_filter_name : String?,
) -> Filter raise FilterError {
  ctx.skip_ws()
  let quote_offset = ctx.offset
  match ctx.read_char() {
    Some('"') => ()
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
  }
  let parts = []
  let mut text = StringBuilder()
  let errors : Array[String] = []
  fn flush_text() {
    let s = text.to_string()
    if s.length() > 0 {
      parts.push(Filter::literal(Value::string(s)))
      text = StringBuilder()
    }
  }
  let mut segment_start = quote_offset
  let mut closed = false
  while !closed {
    let run_start = ctx.offset
    while ctx.offset < ctx.end_offset {
      let ch = ctx.input.unsafe_get(ctx.offset).to_int().unsafe_to_char()
      if ch == '\\' || ch == '"' {
        break
      }
      ctx.offset += 1
    }
    if ctx.offset > run_start {
      text.write_view(ctx.input.exact_view(start=run_start, end=ctx.offset))
      segment_start = run_start
    }
    if ctx.offset >= ctx.end_offset {
      ctx.raise_string_content_eof(segment_start, errors)
    }
    let ch = ctx.input.unsafe_get(ctx.offset).to_int().unsafe_to_char()
    if ch == '"' {
      ctx.offset += 1
      closed = true
      continue
    }
    let backslash_offset = ctx.offset
    ctx.offset += 1
    match ctx.peek_char() {
      None =>
        ctx.raise_syntax_error_at(
          backslash_offset,
          "INVALID_CHARACTER",
          expecting="QQSTRING_TEXT or QQSTRING_INTERP_START or QQSTRING_END",
        )
      Some('(') => {
        ctx.offset += 1
        let expr_start = ctx.offset
        ctx.skip_ws()
        if ctx.offset >= ctx.end_offset {
          ctx.raise_interpolation_eof(backslash_offset, expr_start)
        }
        let inner_result : Result[Filter, FilterError] = try
          ctx.parse_comma()
        catch {
          err => Err(err)
        } noraise {
          value => Ok(value)
        }
        let inner = match inner_result {
          Ok(value) => value
          Err(InvalidEof(_)) =>
            ctx.raise_interpolation_eof(backslash_offset, expr_start)
          Err(InvalidChar(pos, _)) => {
            let offset = filter_position_to_offset(ctx.input, pos)
            ctx.raise_unexpected_at(
              offset,
              expecting="QQSTRING_INTERP_END or '|' or ','",
            )
          }
          Err(other) => raise other
        }
        ctx.skip_ws()
        if ctx.offset >= ctx.end_offset {
          ctx.raise_interpolation_eof(backslash_offset, expr_start)
        }
        match ctx.peek_char() {
          Some(')') => {
            let close_offset = ctx.offset
            ctx.offset += 1
            flush_text()
            let filter = match format_filter_name {
              Some(name) => Filter::builtin(name)
              None => Filter::builtin("tostring")
            }
            parts.push(Filter::pipe(inner, filter))
            segment_start = close_offset
          }
          Some(_) =>
            ctx.raise_unexpected_at(
              ctx.offset,
              expecting="QQSTRING_INTERP_END or '|' or ','",
            )
          None => ()
        }
      }
      Some(_) => {
        ctx.offset = backslash_offset
        let (_, token) = ctx.scan_string_escape_token()
        ctx.offset += token.length()
        let (decoded, escape_errors) = ctx.decode_string_escape_token(
          token, backslash_offset,
        )
        for line in escape_errors {
          errors.push(line)
        }
        text.write_string(decoded)
        segment_start = backslash_offset
      }
    }
  }
  if errors.length() > 0 {
    raise Diagnostics(errors)
  }
  flush_text()
  if parts.length() == 0 {
    return Filter::literal(Value::string(""))
  }
  let mut out = parts[0]
  for i in 1..<parts.length() {
    out = Filter::add(out, parts[i])
  }
  out
}

///|
/// Parse jq string expression.
/// Supports interpolation `\\(... )` by lowering to string concatenation.
fn FilterCursor::parse_string_expr(
  ctx : FilterCursor,
) -> Filter raise FilterError {
  ctx.parse_string_parts(None)
}

///|
/// Parse jq format-string expression used by `@name "..."`.
/// Literal segments are kept raw; only interpolated `\\(... )` segments
/// are piped through the selected format filter.
fn FilterCursor::parse_format_string_expr(
  ctx : FilterCursor,
  format_filter_name : String,
) -> Filter raise FilterError {
  ctx.parse_string_parts(Some(format_filter_name))
}

///|
fn filter_string_literal_value(filter : Filter) -> String? {
  match filter {
    Literal(String(s)) => Some(s)
    _ => None
  }
}

///|
fn normalize_jq_number_literal(raw : String) -> String {
  let mut exp_index = -1
  for i in 0..<raw.length() {
    let c = raw.unsafe_get(i).to_int().unsafe_to_char()
    if c == 'e' || c == 'E' {
      exp_index = i
      break
    }
  }
  let mantissa = if exp_index >= 0 {
    raw.exact_view(end=exp_index).to_owned()
  } else {
    raw
  }
  let exp_part = if exp_index >= 0 {
    raw.exact_view(start=exp_index).to_owned()
  } else {
    ""
  }
  let mut pos = 0
  let mut negative = false
  if mantissa.length() > 0 &&
    mantissa.unsafe_get(0).to_int().unsafe_to_char() == '-' {
    negative = true
    pos = 1
  }
  let mut dot = -1
  for i in pos..<mantissa.length() {
    if mantissa.unsafe_get(i).to_int().unsafe_to_char() == '.' {
      dot = i
      break
    }
  }
  let int_part = if dot >= 0 {
    mantissa.exact_view(start=pos, end=dot).to_owned()
  } else {
    mantissa.exact_view(start=pos).to_owned()
  }
  let frac_part = if dot >= 0 {
    mantissa.exact_view(start=dot + 1).to_owned()
  } else {
    ""
  }
  let mut int_start = 0
  while int_start < int_part.length() &&
        int_part.unsafe_get(int_start).to_int().unsafe_to_char() == '0' {
    int_start += 1
  }
  let int_digits = if int_start < int_part.length() {
    int_part.exact_view(start=int_start).to_owned()
  } else {
    "0"
  }
  let buf = StringBuilder()
  if negative {
    buf.write_char('-')
  }
  buf.write_string(int_digits)
  if dot >= 0 {
    buf.write_char('.')
    if frac_part.length() == 0 {
      buf.write_char('0')
    } else {
      buf.write_string(frac_part)
    }
  }
  buf.write_string(exp_part)
  buf.to_string()
}

///|
fn FilterCursor::parse_number_literal(
  ctx : FilterCursor,
) -> Value raise FilterError {
  ctx.skip_ws()
  let start = ctx.offset
  match ctx.peek_char() {
    Some('-') => ignore(ctx.read_char())
    _ => ()
  }
  let mut has_digits = false
  while true {
    match ctx.peek_char() {
      Some(c) if c is ('0'..<='9') => {
        ignore(ctx.read_char())
        has_digits = true
      }
      _ => break
    }
  }
  if ctx.peek_char() is Some('.') {
    ignore(ctx.read_char())
    while true {
      match ctx.peek_char() {
        Some(c) if c is ('0'..<='9') => {
          ignore(ctx.read_char())
          has_digits = true
        }
        _ => break
      }
    }
  }
  if !has_digits {
    let raw = ctx.input.exact_view(start~, end=ctx.offset).to_owned()
    raise InvalidNumber(filter_offset_to_position(ctx.input, start), raw)
  }
  if ctx.peek_char() is Some('e' | 'E') {
    let saved = ctx.offset
    ignore(ctx.read_char())
    match ctx.peek_char() {
      Some('+' | '-') => ignore(ctx.read_char())
      _ => ()
    }
    let mut exponent_has_digits = false
    while true {
      match ctx.peek_char() {
        Some(c) if c is ('0'..<='9') => {
          ignore(ctx.read_char())
          exponent_has_digits = true
        }
        _ => break
      }
    }
    if !exponent_has_digits {
      ctx.offset = saved
    }
  }
  let raw = ctx.input.exact_view(start~, end=ctx.offset).to_owned()
  let normalized = normalize_jq_number_literal(raw)
  try parse(normalized.exact_view()) catch {
    _ => raise InvalidNumber(filter_offset_to_position(ctx.input, start), raw)
  } noraise {
    Number(n, repr) =>
      if number_literal_should_preserve_repr(raw.exact_view()) {
        Value::number(n, repr=raw)
      } else {
        Value::number(n, repr?)
      }
    _ => raise InvalidNumber(filter_offset_to_position(ctx.input, start), raw)
  }
}

///|
