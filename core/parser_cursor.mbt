///|
priv struct FilterCursor {
  mut offset : Int32
  input : StringView
  end_offset : Int32
  mut gensym : Int32
  compile_context : CompileContext
  mut nesting_depth : Int32
  mut error_consumed : Bool
  pending_diagnostics : Array[Diagnostic]
}

///|
priv enum JqLexState {
  Normal
  QQString
  Paren
  Bracket
  Brace
  QQInterp
}

///|
priv struct JqLexToken {
  name : String
  start : Int32
  end : Int32
  byte_len : Int32
}

///|
fn filter_utf8_byte_len_between(
  input : StringView,
  start : Int32,
  end : Int32,
) -> Int32 {
  let limit = input.length()
  let mut i = start
  let mut total = 0
  while i < end && i < limit {
    let (code, units) = utf16_codepoint_at(input, i)
    i += units
    total += utf8_codepoint_byte_length(code)
  }
  total
}

///|
fn filter_offset_advance_utf8_bytes(
  input : StringView,
  start : Int32,
  bytes : Int32,
) -> Int32 {
  let limit = input.length()
  let mut i = start
  let mut total = 0
  while i < limit && total < bytes {
    let (code, units) = utf16_codepoint_at(input, i)
    let width = utf8_codepoint_byte_length(code)
    if total + width > bytes {
      break
    }
    total += width
    i += units
  }
  i
}

///|
fn jq_lex_token(
  name : String,
  start : Int32,
  end : Int32,
  byte_len : Int32,
) -> JqLexToken {
  { name, start, end, byte_len: if byte_len > 0 { byte_len } else { 1 }, }
}

///|
fn jq_lex_char(input : StringView, offset : Int32) -> Char {
  input.unsafe_get(offset).to_int().unsafe_to_char()
}

///|
fn jq_lex_is_ident_start(c : Char) -> Bool {
  c is ('a'..<='z' | 'A'..<='Z' | '_')
}

///|
fn jq_lex_is_ident_continue(c : Char) -> Bool {
  c is ('a'..<='z' | 'A'..<='Z' | '_' | '0'..<='9')
}

///|
fn jq_lex_match_qualified_ident(
  input : StringView,
  start : Int32,
  end_limit : Int32,
) -> Int32 {
  if start >= end_limit || !jq_lex_is_ident_start(jq_lex_char(input, start)) {
    return -1
  }
  let mut i = start + 1
  while i < end_limit && jq_lex_is_ident_continue(jq_lex_char(input, i)) {
    i += 1
  }
  while i + 1 < end_limit &&
        jq_lex_char(input, i) == ':' &&
        jq_lex_char(input, i + 1) == ':' {
    let next = i + 2
    if next >= end_limit || !jq_lex_is_ident_start(jq_lex_char(input, next)) {
      break
    }
    i = next + 1
    while i < end_limit && jq_lex_is_ident_continue(jq_lex_char(input, i)) {
      i += 1
    }
  }
  i
}

///|
fn jq_lex_keyword_name(name : String) -> Bool {
  name == "as" ||
  name == "import" ||
  name == "include" ||
  name == "module" ||
  name == "def" ||
  name == "if" ||
  name == "then" ||
  name == "else" ||
  name == "elif" ||
  name == "and" ||
  name == "or" ||
  name == "end" ||
  name == "reduce" ||
  name == "foreach" ||
  name == "try" ||
  name == "catch" ||
  name == "label" ||
  name == "break"
}

///|
fn jq_lex_match_number(
  input : StringView,
  start : Int32,
  end_limit : Int32,
) -> Int32 {
  let mut i = start
  if i < end_limit && jq_lex_char(input, i) is ('0'..<='9') {
    while i < end_limit && jq_lex_char(input, i) is ('0'..<='9') {
      i += 1
    }
    if i < end_limit && jq_lex_char(input, i) == '.' {
      i += 1
      while i < end_limit && jq_lex_char(input, i) is ('0'..<='9') {
        i += 1
      }
    }
  } else if i + 1 < end_limit &&
    jq_lex_char(input, i) == '.' &&
    jq_lex_char(input, i + 1) is ('0'..<='9') {
    i += 1
    while i < end_limit && jq_lex_char(input, i) is ('0'..<='9') {
      i += 1
    }
  } else {
    return -1
  }
  if i < end_limit && jq_lex_char(input, i) is ('e' | 'E') {
    let mut j = i + 1
    if j < end_limit && jq_lex_char(input, j) is ('+' | '-') {
      j += 1
    }
    let digits_start = j
    while j < end_limit && jq_lex_char(input, j) is ('0'..<='9') {
      j += 1
    }
    if j > digits_start {
      i = j
    }
  }
  i
}

///|
fn jq_lex_consume_comment(
  input : StringView,
  start : Int32,
  end_limit : Int32,
) -> (Int32, JqLexToken) {
  let mut i = start
  let mut last = jq_lex_token("COMMENT", i, i + 1, 1)
  i += 1
  while i < end_limit {
    let ch = jq_lex_char(input, i)
    if ch == '\\' && i + 1 < end_limit {
      let next = jq_lex_char(input, i + 1)
      if next == '\\' {
        last = jq_lex_token("COMMENT", i, i + 2, 2)
        i += 2
        continue
      }
      if next == '\n' {
        last = jq_lex_token("COMMENT", i, i + 2, 2)
        i += 2
        continue
      }
      if next == '\r' && i + 2 < end_limit && jq_lex_char(input, i + 2) == '\n' {
        last = jq_lex_token("COMMENT", i, i + 3, 3)
        i += 3
        continue
      }
    }
    if ch == '\r' && i + 1 < end_limit && jq_lex_char(input, i + 1) == '\n' {
      last = jq_lex_token("COMMENT", i, i + 2, 2)
      i += 2
      break
    }
    if ch == '\n' {
      last = jq_lex_token("COMMENT", i, i + 1, 1)
      i += 1
      break
    }
    last = jq_lex_token("COMMENT", i, i + 1, 1)
    i += 1
  }
  (i, last)
}

///|
fn jq_lex_closer_name(states : Array[JqLexState], ch : Char) -> String? {
  if states.length() == 0 {
    return None
  }
  match (states[states.length() - 1], ch) {
    (Paren, ')') => Some("')'")
    (Bracket, ']') => Some("']'")
    (Brace, '}') => Some("'}'")
    (QQInterp, ')') => Some("QQSTRING_INTERP_END")
    _ => None
  }
}

///|
fn jq_lex_scan_one(
  input : StringView,
  start : Int32,
  end_limit : Int32,
  states : Array[JqLexState],
) -> (Int32, JqLexToken) {
  let top = if states.length() == 0 {
    Normal
  } else {
    states[states.length() - 1]
  }
  if top is QQString {
    let ch = jq_lex_char(input, start)
    if ch == '"' {
      ignore(states.pop())
      return (start + 1, jq_lex_token("QQSTRING_END", start, start + 1, 1))
    }
    if ch == '\\' {
      if start + 1 >= end_limit {
        return (
          start + 1,
          jq_lex_token("INVALID_CHARACTER", start, start + 1, 1),
        )
      }
      if jq_lex_char(input, start + 1) == '(' {
        states.push(QQInterp)
        return (
          start + 2,
          jq_lex_token("QQSTRING_INTERP_START", start, start + 2, 2),
        )
      }
      let mut end = start
      while end < end_limit {
        if jq_lex_char(input, end) != '\\' || end + 1 >= end_limit {
          break
        }
        let escaped = jq_lex_char(input, end + 1)
        if escaped == '(' {
          break
        }
        if escaped == 'u' {
          end += 2
          let mut count = 0
          while end < end_limit &&
                count < 4 &&
                jq_lex_char(input, end)
                is ('a'..<='z' | 'A'..<='Z' | '0'..<='9') {
            end += 1
            count += 1
          }
        } else {
          end += 2
        }
      }
      let byte_len = filter_utf8_byte_len_between(input, start, end)
      return (end, jq_lex_token("QQSTRING_TEXT", start, end, byte_len))
    }
    let mut end = start
    while end < end_limit {
      let c = jq_lex_char(input, end)
      if c == '\\' || c == '"' {
        break
      }
      end += 1
    }
    let byte_len = filter_utf8_byte_len_between(input, start, end)
    return (end, jq_lex_token("QQSTRING_TEXT", start, end, byte_len))
  }

  let ch = jq_lex_char(input, start)
  if ch is (' ' | '\t' | '\r' | '\n') {
    let mut end = start + 1
    while end < end_limit &&
          jq_lex_char(input, end) is (' ' | '\t' | '\r' | '\n') {
      end += 1
    }
    return (
      end,
      jq_lex_token(
        "WHITESPACE",
        start,
        end,
        filter_utf8_byte_len_between(input, start, end),
      ),
    )
  }
  if ch == '#' {
    return jq_lex_consume_comment(input, start, end_limit)
  }
  if ch == '"' {
    states.push(QQString)
    return (start + 1, jq_lex_token("QQSTRING_START", start, start + 1, 1))
  }

  for
    pair in [
      ("//=", "//="),
      ("?//", "?//"),
      ("!=", "!="),
      ("==", "=="),
      ("<=", "<="),
      (">=", ">="),
      ("|=", "|="),
      ("+=", "+="),
      ("-=", "-="),
      ("*=", "*="),
      ("/=", "/="),
      ("%=", "%="),
      ("..", ".."),
      ("//", "//"),
    ] {
    if filter_input_starts_with(input, start, pair.0) {
      let end = start + pair.0.length()
      return (end, jq_lex_token(pair.1, start, end, end - start))
    }
  }

  if jq_lex_is_ident_start(ch) {
    let end = jq_lex_match_qualified_ident(input, start, end_limit)
    let text = input.exact_view(start~, end~).to_owned()
    let name = if jq_lex_keyword_name(text) { text } else { "IDENT" }
    return (end, jq_lex_token(name, start, end, end - start))
  }

  if ch == '$' {
    if filter_input_starts_with(input, start, "$__loc__") {
      let after = start + 8
      let ident_continue = after < end_limit &&
        jq_lex_is_ident_continue(jq_lex_char(input, after))
      let qualified = after + 2 < end_limit &&
        jq_lex_char(input, after) == ':' &&
        jq_lex_char(input, after + 1) == ':' &&
        jq_lex_is_ident_start(jq_lex_char(input, after + 2))
      if !ident_continue && !qualified {
        return (start + 8, jq_lex_token("$__loc__", start, start + 8, 8))
      }
    }
    if start + 1 < end_limit &&
      jq_lex_is_ident_start(jq_lex_char(input, start + 1)) {
      let end = jq_lex_match_qualified_ident(input, start + 1, end_limit)
      return (end, jq_lex_token("BINDING", start, end, end - start))
    }
    return (start + 1, jq_lex_token("'$'", start, start + 1, 1))
  }

  if ch == '@' {
    let mut end = start + 1
    while end < end_limit &&
          jq_lex_char(input, end)
          is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_') {
      end += 1
    }
    if end > start + 1 {
      return (end, jq_lex_token("FORMAT", start, end, end - start))
    }
    return (start + 1, jq_lex_token("INVALID_CHARACTER", start, start + 1, 1))
  }

  let number_end = jq_lex_match_number(input, start, end_limit)
  if number_end > start {
    return (
      number_end,
      jq_lex_token("LITERAL", start, number_end, number_end - start),
    )
  }

  if ch == '.' {
    if start + 1 < end_limit &&
      jq_lex_is_ident_start(jq_lex_char(input, start + 1)) {
      let mut end = start + 2
      while end < end_limit && jq_lex_is_ident_continue(jq_lex_char(input, end)) {
        end += 1
      }
      return (end, jq_lex_token("FIELD", start, end, end - start))
    }
    if filter_input_starts_with(input, start, "..") {
      return (start + 2, jq_lex_token("..", start, start + 2, 2))
    }
    return (start + 1, jq_lex_token("'.'", start, start + 1, 1))
  }

  match ch {
    '?' => (start + 1, jq_lex_token("'?'", start, start + 1, 1))
    '=' => (start + 1, jq_lex_token("'='", start, start + 1, 1))
    ';' => (start + 1, jq_lex_token("';'", start, start + 1, 1))
    ',' => (start + 1, jq_lex_token("','", start, start + 1, 1))
    ':' => (start + 1, jq_lex_token("':'", start, start + 1, 1))
    '|' => (start + 1, jq_lex_token("'|'", start, start + 1, 1))
    '+' => (start + 1, jq_lex_token("'+'", start, start + 1, 1))
    '-' => (start + 1, jq_lex_token("'-'", start, start + 1, 1))
    '*' => (start + 1, jq_lex_token("'*'", start, start + 1, 1))
    '/' => (start + 1, jq_lex_token("'/'", start, start + 1, 1))
    '%' => (start + 1, jq_lex_token("'%'", start, start + 1, 1))
    '<' => (start + 1, jq_lex_token("'<'", start, start + 1, 1))
    '>' => (start + 1, jq_lex_token("'>'", start, start + 1, 1))
    '(' => {
      states.push(Paren)
      (start + 1, jq_lex_token("'('", start, start + 1, 1))
    }
    '[' => {
      states.push(Bracket)
      (start + 1, jq_lex_token("'['", start, start + 1, 1))
    }
    '{' => {
      states.push(Brace)
      (start + 1, jq_lex_token("'{'", start, start + 1, 1))
    }
    ')' | ']' | '}' =>
      match jq_lex_closer_name(states, ch) {
        Some(name) => {
          ignore(states.pop())
          (start + 1, jq_lex_token(name, start, start + 1, 1))
        }
        None =>
          (start + 1, jq_lex_token("INVALID_CHARACTER", start, start + 1, 1))
      }
    _ => (start + 1, jq_lex_token("INVALID_CHARACTER", start, start + 1, 1))
  }
}

///|
fn jq_lex_last_token(input : StringView, end_limit : Int32) -> JqLexToken? {
  let states : Array[JqLexState] = [Normal]
  let mut i = 0
  let mut last : JqLexToken? = None
  while i < end_limit {
    let (next, token) = jq_lex_scan_one(input, i, end_limit, states)
    last = Some(token)
    i = next
  }
  last
}

///|
fn jq_lex_next_significant(
  input : StringView,
  end_limit : Int32,
  offset : Int32,
) -> JqLexToken? {
  let states : Array[JqLexState] = [Normal]
  let mut i = 0
  while i < end_limit {
    let (next, token) = jq_lex_scan_one(input, i, end_limit, states)
    i = next
    if token.name != "WHITESPACE" &&
      token.name != "COMMENT" &&
      token.start >= offset {
      return Some(token)
    }
  }
  None
}

///|
fn jq_lex_error_token(
  input : StringView,
  end_limit : Int32,
  offset : Int32,
) -> JqLexToken? {
  let states : Array[JqLexState] = [Normal]
  let mut i = 0
  let mut last : JqLexToken? = None
  let mut next_significant : JqLexToken? = None
  while i < end_limit {
    let (next, token) = jq_lex_scan_one(input, i, end_limit, states)
    if token.name != "WHITESPACE" && token.name != "COMMENT" {
      if token.start <= offset && offset < token.end {
        return Some(token)
      }
      if next_significant is None && token.start >= offset {
        next_significant = Some(token)
      }
    }
    last = Some(token)
    i = next
  }
  match next_significant {
    Some(token) => Some(token)
    None => last
  }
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
    pending_diagnostics: [],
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
    pending_diagnostics: [],
  }
}

///|
fn utf8_codepoint_byte_length(code : Int32) -> Int32 {
  if code <= 0x7f {
    1
  } else if code <= 0x7ff {
    2
  } else if code <= 0xffff {
    3
  } else {
    4
  }
}

///|
fn utf16_codepoint_at(input : StringView, index : Int32) -> (Int32, Int32) {
  let len = input.length()
  let hi = input.unsafe_get(index).to_int()
  if hi >= 0xD800 && hi <= 0xDBFF && index + 1 < len {
    let lo = input.unsafe_get(index + 1).to_int()
    if lo >= 0xDC00 && lo <= 0xDFFF {
      return (0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00), 2)
    }
  }
  (hi, 1)
}

///|
fn filter_offset_to_position(input : StringView, offset : Int32) -> Position {
  let len = input.length()
  let limit = if offset < len { offset } else { len }
  let mut line = 1
  let mut column = 1
  let mut i = 0
  while i < limit {
    let (code, units) = utf16_codepoint_at(input, i)
    i += units
    if code == '\n'.to_int() {
      line += 1
      column = 1
    } else {
      column += utf8_codepoint_byte_length(code)
    }
  }
  return { line, column, }
}

///|
fn filter_position_to_offset(input : StringView, pos : Position) -> Int32 {
  let len = input.length()
  let mut offset = 0
  let mut line = 1
  let mut column = 1
  while offset < len {
    if line == pos.line && column == pos.column {
      return offset
    }
    let (code, units) = utf16_codepoint_at(input, offset)
    offset += units
    if code == '\n'.to_int() {
      line += 1
      column = 1
    } else {
      column += utf8_codepoint_byte_length(code)
    }
  }
  offset
}

///|
fn FilterCursor::eof_position(ctx : FilterCursor) -> Position {
  match jq_lex_last_token(ctx.input, ctx.end_offset) {
    Some(token) => filter_offset_to_position(ctx.input, token.start)
    None => { line: 1, column: 1, }
  }
}

///|
fn diagnostic_at_offset_with_caret(
  input : StringView,
  offset : Int32,
  message : String,
  caret_length : Int32,
) -> Diagnostic {
  let pos = filter_offset_to_position(input, offset)
  let line_text = diagnostic_source_line_at(input, pos.line)
  let line_bytes = builtin_utf8_byte_length(line_text)
  let available = line_bytes - (pos.column - 1)
  let line_limit = if available > 0 { available } else { 1 }
  let caret_length = if caret_length < line_limit {
    caret_length
  } else {
    line_limit
  }
  {
    message,
    line: pos.line,
    column: pos.column,
    caret_length: if caret_length > 0 {
      caret_length
    } else {
      1
    },
    source_name: None,
    source_line: None,
  }
}

///|
fn diagnostic_at_jq_token(
  input : StringView,
  token : JqLexToken,
  message : String,
) -> Diagnostic {
  diagnostic_at_offset_with_caret(input, token.start, message, token.byte_len)
}

///|
fn jq_token_span_caret(
  input : StringView,
  start_offset : Int32,
  token : JqLexToken,
) -> Int32 {
  filter_utf8_byte_len_between(input, start_offset, token.start) +
  token.byte_len
}

///|
fn FilterCursor::token_for_error_at(
  ctx : FilterCursor,
  offset : Int32,
) -> JqLexToken? {
  jq_lex_error_token(ctx.input, ctx.end_offset, offset)
}

///|
fn FilterCursor::next_significant_token_at(
  ctx : FilterCursor,
  offset : Int32,
) -> JqLexToken? {
  jq_lex_next_significant(ctx.input, ctx.end_offset, offset)
}

///|
fn FilterCursor::last_jq_token(ctx : FilterCursor) -> JqLexToken? {
  jq_lex_last_token(ctx.input, ctx.end_offset)
}

///|
fn filter_char_is_ws(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

///|
fn filter_trim_trailing_ws_between(
  input : StringView,
  start : Int32,
  end : Int32,
) -> Int32 {
  let mut i = end
  while i > start {
    let ch = input.unsafe_get(i - 1).to_int().unsafe_to_char()
    if filter_char_is_ws(ch) {
      i -= 1
    } else {
      break
    }
  }
  i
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
    let ch = input.unsafe_get(i).to_int().unsafe_to_char()
    if filter_char_is_ws(ch) {
      i += 1
    } else if ch == '#' {
      i += 1
      while i < end && input.unsafe_get(i).to_int().unsafe_to_char() != '\n' {
        i += 1
      }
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
fn filter_error_first_offset(input : StringView, err : FilterError) -> Int32? {
  match err {
    Diagnostics(lines) => {
      for line in lines {
        if line.has_location() {
          return Some(
            filter_position_to_offset(input, {
              line: line.line,
              column: line.column,
            }),
          )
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
) -> Array[Diagnostic]? {
  match err {
    Diagnostics(lines) => Some(lines)
    InvalidChar(pos, _) => {
      let offset = filter_position_to_offset(input, pos)
      let unexpected = match jq_lex_error_token(input, input.length(), offset) {
        Some(token) => token.name
        None => "INVALID_CHARACTER"
      }
      Some([
        match jq_lex_error_token(input, input.length(), offset) {
          Some(token) =>
            diagnostic_at_jq_token(
              input,
              token,
              "syntax error, unexpected " + unexpected,
            )
          None =>
            diagnostic_at(
              input, offset, "syntax error, unexpected INVALID_CHARACTER",
            )
        },
      ])
    }
    InvalidEof(pos) => {
      let offset = filter_position_to_offset(input, pos)
      Some([
        match jq_lex_error_token(input, input.length(), offset) {
          Some(token) =>
            diagnostic_at_jq_token(
              input, token, "syntax error, unexpected end of file",
            )
          None =>
            diagnostic_at(input, offset, "syntax error, unexpected end of file")
        },
      ])
    }
    InvalidNumber(_, _) => None
  }
}

///|
fn filter_error_to_diagnostic_and_end(
  input : StringView,
  err : FilterError,
) -> (Array[Diagnostic], Int32) {
  match err {
    Diagnostics(lines) => {
      let end_offset = if lines.length() == 0 {
        0
      } else {
        let first = lines[0]
        if first.has_location() {
          let start = filter_position_to_offset(input, {
            line: first.line,
            column: first.column,
          })
          filter_offset_advance_utf8_bytes(input, start, first.caret_length)
        } else {
          0
        }
      }
      (lines, end_offset)
    }
    InvalidChar(pos, _) => {
      let offset = filter_position_to_offset(input, pos)
      match jq_lex_error_token(input, input.length(), offset) {
        Some(token) =>
          (
            [
              diagnostic_at_jq_token(
                input,
                token,
                "syntax error, unexpected " + token.name,
              ),
            ],
            token.end,
          )
        None =>
          (
            [
              diagnostic_at(
                input, offset, "syntax error, unexpected INVALID_CHARACTER",
              ),
            ],
            offset + 1,
          )
      }
    }
    InvalidEof(pos) => {
      let offset = filter_position_to_offset(input, pos)
      match jq_lex_error_token(input, input.length(), offset) {
        Some(token) =>
          (
            [
              diagnostic_at_jq_token(
                input, token, "syntax error, unexpected end of file",
              ),
            ],
            token.end,
          )
        None =>
          (
            [
              diagnostic_at(
                input, offset, "syntax error, unexpected end of file",
              ),
            ],
            offset,
          )
      }
    }
    InvalidNumber(pos, text) => {
      let offset = filter_position_to_offset(input, pos)
      (
        [diagnostic_at(input, offset, "Invalid number " + text)],
        offset + text.length(),
      )
    }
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
        first.message.has_prefix("Cannot use ") ||
        first.message.has_prefix("Invalid ") ||
        first.message.contains("QQSTRING_TEXT") ||
        first.message.contains("QQSTRING_INTERP")
      }
    _ => false
  }
}

///|
fn[T] FilterCursor::raise_diagnostic(
  ctx : FilterCursor,
  lines : Array[Diagnostic],
) -> T raise FilterError {
  if ctx.pending_diagnostics.length() == 0 {
    raise Diagnostics(lines)
  } else {
    let out = ctx.pending_diagnostics.copy()
    for line in lines {
      out.push(line)
    }
    raise Diagnostics(out)
  }
}

///|
fn[T] FilterCursor::raise_diagnostic_at(
  ctx : FilterCursor,
  offset : Int32,
  prefix : String,
) -> T raise FilterError {
  ctx.raise_diagnostic([diagnostic_at(ctx.input, offset, prefix)])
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
  match ctx.token_for_error_at(offset) {
    Some(token) =>
      ctx.raise_diagnostic([diagnostic_at_jq_token(ctx.input, token, prefix)])
    None =>
      ctx.raise_diagnostic([
        diagnostic_at_offset_with_caret(ctx.input, offset, prefix, 1),
      ])
  }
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
fn[T] FilterCursor::raise_unexpected_at(
  ctx : FilterCursor,
  offset : Int32,
  expecting? : String,
) -> T raise FilterError {
  if offset >= ctx.end_offset {
    return ctx.raise_eof_expecting(expecting?)
  }
  let unexpected = match ctx.token_for_error_at(offset) {
    Some(token) =>
      if token.name == "WHITESPACE" || token.name == "COMMENT" {
        "INVALID_CHARACTER"
      } else {
        token.name
      }
    None => "INVALID_CHARACTER"
  }
  if unexpected == "INVALID_CHARACTER" && expecting is None {
    ctx.offset = offset
    return ctx.invalid_char()
  }
  ctx.raise_syntax_error_at(offset, unexpected, expecting?)
}

///|
fn[T] FilterCursor::raise_eof_expecting(
  ctx : FilterCursor,
  expecting? : String,
) -> T raise FilterError {
  match expecting {
    Some(exp) =>
      match ctx.last_jq_token() {
        Some(token) =>
          ctx.raise_diagnostic([
            diagnostic_at_jq_token(
              ctx.input,
              token,
              "syntax error, unexpected end of file, expecting " + exp,
            ),
          ])
        None =>
          ctx.raise_diagnostic([
            diagnostic_at_offset_with_caret(
              ctx.input,
              0,
              "syntax error, unexpected end of file, expecting " + exp,
              1,
            ),
          ])
      }
    None => ctx.raise_invalid_eof()
  }
}

///|
fn[T] FilterCursor::raise_invalid_eof(
  ctx : FilterCursor,
) -> T raise FilterError {
  ctx.raise_invalid_eof_at(
    filter_position_to_offset(ctx.input, ctx.eof_position()),
  )
}

///|
fn[T] FilterCursor::raise_invalid_eof_at(
  ctx : FilterCursor,
  offset : Int32,
) -> T raise FilterError {
  let err = InvalidEof(filter_offset_to_position(ctx.input, offset))
  if ctx.pending_diagnostics.length() == 0 {
    raise err
  } else {
    match filter_error_to_diagnostics(ctx.input, err) {
      Some(lines) => ctx.raise_diagnostic(lines)
      None => raise err
    }
  }
}

///|
fn[T] FilterCursor::raise_expected_token_or_eof(
  ctx : FilterCursor,
  token : JqLexToken?,
  expecting : String,
) -> T raise FilterError {
  match token {
    Some(tok) =>
      ctx.raise_diagnostic([
        diagnostic_at_jq_token(
          ctx.input,
          tok,
          "syntax error, unexpected " + tok.name + ", expecting " + expecting,
        ),
      ])
    None =>
      match ctx.last_jq_token() {
        Some(last) =>
          ctx.raise_diagnostic([
            diagnostic_at_jq_token(
              ctx.input,
              last,
              "syntax error, unexpected end of file, expecting " + expecting,
            ),
          ])
        None =>
          ctx.raise_diagnostic([
            diagnostic_at_offset_with_caret(
              ctx.input,
              0,
              "syntax error, unexpected end of file, expecting " + expecting,
              1,
            ),
          ])
      }
  }
}

///|
fn[T] FilterCursor::raise_diagnostic_with_span_hint(
  ctx : FilterCursor,
  start_offset : Int32,
  error_token : JqLexToken?,
  first_message : String,
  hint_message : String,
) -> T raise FilterError {
  match error_token {
    Some(token) => {
      let first = diagnostic_at_jq_token(ctx.input, token, first_message)
      let hint = diagnostic_at_offset_with_caret(
        ctx.input,
        start_offset,
        hint_message,
        jq_token_span_caret(ctx.input, start_offset, token),
      )
      ctx.raise_diagnostic([first, hint])
    }
    None => {
      let first = diagnostic_at_offset_with_caret(
        ctx.input,
        start_offset,
        first_message,
        1,
      )
      let hint = diagnostic_at_offset_with_caret(
        ctx.input,
        start_offset,
        hint_message,
        1,
      )
      ctx.raise_diagnostic([first, hint])
    }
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
fn[T] FilterCursor::invalid_char(
  ctx : FilterCursor,
  shift~ : Int32 = 0,
) -> T raise FilterError {
  let offset = ctx.offset + shift
  let replacement_char : Char = '\u{fffd}'
  let err = InvalidChar(
    filter_offset_to_position(ctx.input, offset),
    ctx.input.get_char(offset).unwrap_or(replacement_char),
  )
  if ctx.pending_diagnostics.length() == 0 {
    raise err
  } else {
    match filter_error_to_diagnostics(ctx.input, err) {
      Some(lines) => ctx.raise_diagnostic(lines)
      None => raise err
    }
  }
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
    Some(':') =>
      if ctx.offset + 2 < ctx.end_offset &&
        ctx.input.unsafe_get(ctx.offset + 1).to_int().unsafe_to_char() == ':' &&
        ctx.input.unsafe_get(ctx.offset + 2).to_int().unsafe_to_char()
        is ('a'..<='z' | 'A'..<='Z' | '_') {
        ctx.offset = saved
        false
      } else {
        true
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
  let mut offset = ctx.offset
  while offset < end {
    match ctx.input.unsafe_get(offset) {
      ' ' | '\t' | '\r' | '\n' => offset += 1
      '#' => {
        offset += 1
        while offset < end {
          let ch = ctx.input.unsafe_get(offset).to_int().unsafe_to_char()
          if ch == '\\' && offset + 1 < end {
            let next = ctx.input
              .unsafe_get(offset + 1)
              .to_int()
              .unsafe_to_char()
            if next == '\\' {
              offset += 2
              continue
            }
            if next == '\n' {
              offset += 2
              continue
            }
            if next == '\r' &&
              offset + 2 < end &&
              ctx.input.unsafe_get(offset + 2).to_int().unsafe_to_char() == '\n' {
              offset += 3
              continue
            }
          }
          if ch == '\r' &&
            offset + 1 < end &&
            ctx.input.unsafe_get(offset + 1).to_int().unsafe_to_char() == '\n' {
            offset += 2
            break
          }
          if ch == '\n' {
            offset += 1
            break
          }
          offset += 1
        }
      }
      _ => break
    }
  }
  ctx.offset = offset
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
    None => ctx.raise_invalid_eof()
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
    None => ctx.raise_invalid_eof()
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
    (Some(':'), Some(':')) =>
      match ctx.peek_char() {
        Some(c) if jq_lex_is_ident_start(c) => true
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
fn FilterCursor::string_escape_error(
  ctx : FilterCursor,
  backslash_offset : Int32,
  snippet : String,
  message : String,
) -> Diagnostic {
  let mut line = 1
  let mut column = 0
  for ch in snippet {
    if ch == '\n' {
      line += 1
      column = 0
    } else {
      column += utf8_codepoint_byte_length(ch.to_int())
    }
  }
  let prefix = message +
    " at line " +
    line.to_string() +
    ", column " +
    column.to_string() +
    " (while parsing '" +
    snippet +
    "')"
  diagnostic_at(ctx.input, backslash_offset, prefix)
}

///|
fn FilterCursor::decode_string_escape_token(
  ctx : FilterCursor,
  token : String,
  backslash_offset : Int32,
) -> (String, Array[Diagnostic]) {
  let snippet = "\"" + token + "\""
  let errors : Array[Diagnostic] = []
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
        ctx.string_escape_error(backslash_offset, snippet, "Invalid escape"),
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
            ctx.string_escape_error(
              backslash_offset, snippet, "Invalid \\uXXXX escape",
            ),
          )
          return (buf.to_string(), errors)
        }
        let code = match filter_parse_hex4(token, i + 2) {
          Some(value) => value
          None => {
            errors.push(
              ctx.string_escape_error(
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
              ctx.string_escape_error(
                backslash_offset, snippet, "Invalid \\uXXXX\\uXXXX surrogate pair escape",
              ),
            )
            return (buf.to_string(), errors)
          }
          let low = match filter_parse_hex4(token, i + 2) {
            Some(value) => value
            None => {
              errors.push(
                ctx.string_escape_error(
                  backslash_offset, snippet, "Invalid \\uXXXX\\uXXXX surrogate pair escape",
                ),
              )
              return (buf.to_string(), errors)
            }
          }
          if low < 0xDC00 || low > 0xDFFF {
            errors.push(
              ctx.string_escape_error(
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
          ctx.string_escape_error(backslash_offset, snippet, "Invalid escape"),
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
  errors : Array[Diagnostic],
) -> T raise FilterError {
  let line = diagnostic_at(
    ctx.input,
    segment_start,
    "syntax error, unexpected end of file, expecting QQSTRING_TEXT or QQSTRING_INTERP_START or QQSTRING_END",
  )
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
fn FilterCursor::parse_string_parts(
  ctx : FilterCursor,
  format_filter_name : String?,
) -> Filter raise FilterError {
  ctx.skip_ws()
  let quote_offset = ctx.offset
  match ctx.read_char() {
    Some('"') => ()
    Some(_) => ctx.invalid_char(shift=-1)
    None => ctx.raise_invalid_eof_at(ctx.offset)
  }
  let parts = []
  let mut text = StringBuilder()
  let errors : Array[Diagnostic] = []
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
            ctx.raise_unexpected_at(offset)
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
