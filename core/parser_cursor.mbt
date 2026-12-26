///|
priv struct FilterCursor {
  mut offset : Int32
  input : StringView
  end_offset : Int32
  mut gensym : Int32
  compile_context : CompileContext
  mut nesting_depth : Int32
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
  let offset = if trimmed < len { trimmed } else { len - 1 }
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
fn FilterCursor::parse_string_literal(
  ctx : FilterCursor,
) -> String raise FilterError {
  ctx.skip_ws()
  match ctx.read_char() {
    Some('\"') => ()
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
  }
  let buf = StringBuilder()
  let mut start = ctx.offset
  fn flush(end : Int32) {
    if start > 0 && end > start {
      buf.write_view(ctx.input.exact_view(start~, end~))
    }
  }

  let mut closed = false
  while !closed {
    match ctx.read_char() {
      Some('\"') => {
        flush(ctx.offset - 1)
        closed = true
      }
      Some('\n' | '\r') => ctx.invalid_char(shift=-1)
      Some('\\') => {
        flush(ctx.offset - 1)
        let escape_offset = ctx.offset - 1
        match ctx.read_char() {
          Some('b') => buf.write_char('\b')
          Some('f') => buf.write_char('\u{0C}')
          Some('n') => buf.write_char('\n')
          Some('r') => buf.write_char('\r')
          Some('t') => buf.write_char('\t')
          Some('\"') => buf.write_char('\"')
          Some('\\') => buf.write_char('\\')
          Some('/') => buf.write_char('/')
          Some('u') => {
            let c = ctx.parse_hex_digits(4)
            buf.write_char(c.unsafe_to_char())
          }
          Some(ch) => ctx.raise_invalid_escape_at(escape_offset, ch)
          None =>
            raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
        }
        start = ctx.offset
      }
      Some(ch) =>
        if ch.to_int() < 32 {
          ctx.invalid_char(shift=-1)
        } else {
          continue
        }
      None => raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
    }
  }
  buf.to_string()
}

///|
/// Parse jq string expression.
/// Supports interpolation `\(... )` by lowering to string concatenation.
fn FilterCursor::parse_string_expr(
  ctx : FilterCursor,
) -> Filter raise FilterError {
  ctx.skip_ws()
  match ctx.read_char() {
    Some('\"') => ()
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
  }

  let mut text = StringBuilder()
  let parts = []
  fn flush_text() {
    let s = text.to_string()
    if s.length() > 0 {
      parts.push(Filter::literal(Value::string(s)))
      text = StringBuilder()
    }
  }

  let mut closed = false
  while !closed {
    match ctx.read_char() {
      Some('\"') => {
        flush_text()
        closed = true
      }
      Some('\n' | '\r') => ctx.invalid_char(shift=-1)
      Some('\\') => {
        let escape_offset = ctx.offset - 1
        match ctx.read_char() {
          Some('(') => {
            flush_text()
            let inner = ctx.parse_comma()
            ctx.skip_ws()
            match ctx.read_char() {
              Some(')') => ()
              Some(_) => ctx.invalid_char(shift=-1)
              None =>
                raise InvalidEof(
                  filter_offset_to_position(ctx.input, ctx.offset),
                )
            }
            parts.push(Filter::pipe(inner, Filter::builtin("tostring")))
          }
          Some('b') => text.write_char('\b')
          Some('f') => text.write_char('\u{0C}')
          Some('n') => text.write_char('\n')
          Some('r') => text.write_char('\r')
          Some('t') => text.write_char('\t')
          Some('\"') => text.write_char('\"')
          Some('\\') => text.write_char('\\')
          Some('/') => text.write_char('/')
          Some('u') => {
            let c = ctx.parse_hex_digits(4)
            text.write_char(c.unsafe_to_char())
          }
          Some(ch) => ctx.raise_invalid_escape_at(escape_offset, ch)
          None =>
            raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
        }
      }
      Some(ch) =>
        if ch.to_int() < 32 {
          ctx.invalid_char(shift=-1)
        } else {
          text.write_char(ch)
        }
      None => raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
    }
  }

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
/// Parse jq format-string expression used by `@name "..."`.
/// Literal segments are kept raw; only interpolated `\(... )` segments
/// are piped through the selected format filter.
fn FilterCursor::parse_format_string_expr(
  ctx : FilterCursor,
  format_filter_name : String,
) -> Filter raise FilterError {
  ctx.skip_ws()
  match ctx.read_char() {
    Some('\"') => ()
    Some(_) => ctx.invalid_char(shift=-1)
    None => raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
  }

  let mut text = StringBuilder()
  let parts = []
  fn flush_text() {
    let s = text.to_string()
    if s.length() > 0 {
      parts.push(Filter::literal(Value::string(s)))
      text = StringBuilder()
    }
  }

  let mut closed = false
  while !closed {
    match ctx.read_char() {
      Some('\"') => {
        flush_text()
        closed = true
      }
      Some('\n' | '\r') => ctx.invalid_char(shift=-1)
      Some('\\') =>
        match ctx.read_char() {
          Some('(') => {
            flush_text()
            let inner = ctx.parse_comma()
            ctx.skip_ws()
            match ctx.read_char() {
              Some(')') => ()
              Some(_) => ctx.invalid_char(shift=-1)
              None =>
                raise InvalidEof(
                  filter_offset_to_position(ctx.input, ctx.offset),
                )
            }
            parts.push(Filter::pipe(inner, Filter::builtin(format_filter_name)))
          }
          Some('b') => text.write_char('\b')
          Some('f') => text.write_char('\u{0C}')
          Some('n') => text.write_char('\n')
          Some('r') => text.write_char('\r')
          Some('t') => text.write_char('\t')
          Some('\"') => text.write_char('\"')
          Some('\\') => text.write_char('\\')
          Some('/') => text.write_char('/')
          Some('u') => {
            let c = ctx.parse_hex_digits(4)
            text.write_char(c.unsafe_to_char())
          }
          Some(_) => ctx.invalid_char(shift=-1)
          None =>
            raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
        }
      Some(ch) =>
        if ch.to_int() < 32 {
          ctx.invalid_char(shift=-1)
        } else {
          text.write_char(ch)
        }
      None => raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
    }
  }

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
fn filter_string_literal_value(filter : Filter) -> String? {
  match filter {
    Literal(String(s)) => Some(s)
    _ => None
  }
}

///|
fn FilterCursor::parse_hex_digits(
  ctx : FilterCursor,
  n : Int32,
) -> Int32 raise FilterError {
  let mut r = 0
  let mut digits_read = 0
  while digits_read < n {
    match ctx.read_char() {
      Some(c) =>
        if c >= 'A' {
          let d = (c.to_int() & (32).lnot()) - 'A'.to_int() + 10
          if d > 15 {
            ctx.invalid_char(shift=-1)
          }
          r = (r << 4) | d
        } else if c >= '0' {
          let d = c.to_int() - '0'.to_int()
          if d > 9 {
            ctx.invalid_char(shift=-1)
          }
          r = (r << 4) | d
        } else {
          ctx.invalid_char(shift=-1)
        }
      None => raise InvalidEof(filter_offset_to_position(ctx.input, ctx.offset))
    }
    digits_read += 1
  }
  r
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
