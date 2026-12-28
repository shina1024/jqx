///|

///|
priv enum BracketItem {
  BracketKey(Filter)
  BracketSlice(Filter?, Filter?)
}

///|
/// Static index/slice folding must preserve jq path components, so only
/// canonical integer literals are folded. Other numeric literals go through the
/// dynamic lowering so their original value and numeric repr reach `path`.
fn static_integer_literal_index(n : Double, repr : String?) -> Int32? {
  if n != n || n == @double.infinity || n == @double.neg_infinity {
    return None
  }
  if n.floor() != n {
    return None
  }
  if n == 0.0 && 1.0 / n < 0.0 {
    return None
  }
  if n < int32_min_double || n > int32_max_double {
    return None
  }
  let index = n.to_int()
  match repr {
    None => Some(index)
    Some(text) => if text == index.to_string() { Some(index) } else { None }
  }
}

///|
fn bracket_static_selector_from_filter(filter : Filter) -> Filter? {
  match filter {
    Literal(String(name)) => Some(Filter::field(name))
    Literal(Number(n, repr)) =>
      match static_integer_literal_index(n, repr) {
        Some(index) => Some(Filter::index(index))
        None => None
      }
    _ => None
  }
}

///|
fn apply_optional_suffix(base : Filter, optional : Bool) -> Filter {
  if !optional {
    return base
  }
  match base {
    Field(name) => Filter::field_opt(name)
    Index(i) => Filter::index_opt(i)
    Slice(start, end) => Filter::slice_opt(start, end)
    Iter => Filter::iter_opt()
    _ => Filter::try_(base)
  }
}

///|
fn FilterCursor::lower_bracket_dynamic_on_bound(
  ctx : FilterCursor,
  bound : Filter,
  key : Filter,
  optional : Bool,
) -> Filter {
  let key_tmp = ctx.fresh_as_tmp()
  let key_var = Filter::var_(key_tmp)
  let access = Filter::pipe(bound, Filter::call("getpath", [Array([key_var])]))
  let access = if optional { Filter::try_(access) } else { access }
  Filter::as_(key, key_tmp, access)
}

///|
fn FilterCursor::lower_bracket_keys_on_base(
  ctx : FilterCursor,
  base : Filter,
  keys : Array[Filter],
  optional : Bool,
) -> Filter {
  let static_selectors : Array[Filter]? = {
    let out = []
    let mut ok = true
    for key in keys {
      match bracket_static_selector_from_filter(key) {
        Some(selector) => out.push(apply_optional_suffix(selector, optional))
        None => {
          ok = false
          break
        }
      }
    }
    if ok {
      Some(out)
    } else {
      None
    }
  }
  match static_selectors {
    Some(selectors) => {
      let mut combined = selectors[0]
      for i in 1..<selectors.length() {
        combined = Filter::comma(combined, selectors[i])
      }
      Filter::pipe(base, combined)
    }
    None =>
      if keys.length() == 1 {
        let base_tmp = ctx.fresh_as_tmp()
        let base_var = Filter::var_(base_tmp)
        Filter::as_(
          base,
          base_tmp,
          ctx.lower_bracket_dynamic_on_bound(base_var, keys[0], optional),
        )
      } else {
        let base_tmp = ctx.fresh_as_tmp()
        let base_var = Filter::var_(base_tmp)
        let mut body : Filter? = None
        for key in keys {
          let current = match bracket_static_selector_from_filter(key) {
            Some(selector) =>
              Filter::pipe(base_var, apply_optional_suffix(selector, optional))
            None => ctx.lower_bracket_dynamic_on_bound(base_var, key, optional)
          }
          body = match body {
            Some(prev) => Some(Filter::comma(prev, current))
            None => Some(current)
          }
        }
        match body {
          Some(compiled) => Filter::as_(base, base_tmp, compiled)
          None => abort("unreachable")
        }
      }
  }
}

///|
fn slice_static_index_from_filter(filter : Filter) -> Int32? {
  match filter {
    Literal(Number(n, repr)) => static_integer_literal_index(n, repr)
    _ => None
  }
}

///|
fn slice_endpoint_filter(expr : Filter?) -> Filter {
  match expr {
    Some(v) => v
    None => Filter::literal(Value::null())
  }
}

///|
fn FilterCursor::lower_bracket_slice_on_base(
  ctx : FilterCursor,
  base : Filter,
  start_expr : Filter?,
  end_expr : Filter?,
  optional : Bool,
) -> Filter raise FilterError {
  if start_expr is None && end_expr is None {
    ctx.invalid_char()
  }

  let start_static = match start_expr {
    Some(v) => slice_static_index_from_filter(v)
    None => None
  }
  let end_static = match end_expr {
    Some(v) => slice_static_index_from_filter(v)
    None => None
  }
  let start_is_static = match start_expr {
    Some(_) => start_static is Some(_)
    None => true
  }
  let end_is_static = match end_expr {
    Some(_) => end_static is Some(_)
    None => true
  }
  let can_lower_static = start_is_static && end_is_static
  if can_lower_static {
    return Filter::pipe(
      base,
      apply_optional_suffix(Filter::slice(start_static, end_static), optional),
    )
  }

  let base_tmp = ctx.fresh_as_tmp()
  let start_tmp = ctx.fresh_as_tmp()
  let end_tmp = ctx.fresh_as_tmp()
  let base_var = Filter::var_(base_tmp)
  let start_var = Filter::var_(start_tmp)
  let end_var = Filter::var_(end_tmp)
  let access0 = Filter::pipe(
    base_var,
    Filter::call("_slice", [start_var, end_var]),
  )
  let access = if optional { Filter::try_(access0) } else { access0 }
  Filter::as_(
    base,
    base_tmp,
    Filter::as_(
      slice_endpoint_filter(start_expr),
      start_tmp,
      Filter::as_(slice_endpoint_filter(end_expr), end_tmp, access),
    ),
  )
}

///|
fn FilterCursor::lower_bracket_items_on_base(
  ctx : FilterCursor,
  base : Filter,
  items : Array[BracketItem],
  optional : Bool,
) -> Filter raise FilterError {
  let mut has_slice = false
  for item in items {
    if item is BracketSlice(_, _) {
      has_slice = true
    }
  }
  if !has_slice {
    let keys = []
    for item in items {
      match item {
        BracketKey(key) => keys.push(key)
        BracketSlice(_, _) => ()
      }
    }
    return ctx.lower_bracket_keys_on_base(base, keys, optional)
  }
  if items.length() == 1 {
    match items[0] {
      BracketSlice(start, end) =>
        return ctx.lower_bracket_slice_on_base(base, start, end, optional)
      BracketKey(key) =>
        return ctx.lower_bracket_keys_on_base(base, [key], optional)
    }
  }
  let base_tmp = ctx.fresh_as_tmp()
  let base_var = Filter::var_(base_tmp)
  let mut combined : Filter? = None
  for item in items {
    let current = match item {
      BracketKey(key) =>
        match bracket_static_selector_from_filter(key) {
          Some(selector) =>
            Filter::pipe(base_var, apply_optional_suffix(selector, optional))
          None => ctx.lower_bracket_dynamic_on_bound(base_var, key, optional)
        }
      BracketSlice(start, end) =>
        ctx.lower_bracket_slice_on_base(base_var, start, end, optional)
    }
    combined = match combined {
      Some(prev) => Some(Filter::comma(prev, current))
      None => Some(current)
    }
  }
  match combined {
    Some(body) => Filter::as_(base, base_tmp, body)
    None => abort("unreachable")
  }
}

///|
fn FilterCursor::parse_bracket_postfix(
  ctx : FilterCursor,
  base : Filter,
) -> Filter raise FilterError {
  let result : Result[Filter, FilterError] = try
    ctx.parse_bracket_postfix_inner(base)
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  match result {
    Ok(value) => value
    Err(err) => {
      ctx.error_consumed = true
      raise err
    }
  }
}

///|
fn FilterCursor::parse_bracket_postfix_inner(
  ctx : FilterCursor,
  base : Filter,
) -> Filter raise FilterError {
  ctx.expect_char('[')
  ctx.skip_ws()
  if ctx.peek_char() is Some(']') {
    ctx.read_char() |> ignore
    ctx.skip_ws()
    let optional = if ctx.peek_char() is Some('?') {
      ctx.read_char() |> ignore
      true
    } else {
      false
    }
    return Filter::pipe(base, apply_optional_suffix(Filter::iter(), optional))
  }
  let leading_defs = if ctx.peek_keyword("def") {
    ctx.parse_definition_prefix()
  } else {
    []
  }
  fn with_leading_defs(filter : Filter) -> Filter {
    if leading_defs.length() == 0 {
      filter
    } else {
      Filter::scope(leading_defs, filter)
    }
  }
  let items : Array[BracketItem] = []
  let mut closed = false
  while !closed {
    ctx.skip_ws()
    match ctx.peek_char() {
      None => ctx.raise_eof_expecting()
      Some(']') => ctx.raise_unexpected_at(ctx.offset)
      Some(',') => ctx.raise_unexpected_at(ctx.offset)
      _ => ()
    }
    let item_start = if ctx.peek_char() is Some(':') {
      if leading_defs.length() > 0 {
        ctx.raise_unexpected_at(ctx.offset)
      }
      None
    } else {
      let expr_result : Result[Filter, FilterError] = try
        ctx.parse_pipe_no_comma(allow_as=false)
      catch {
        err => Err(err)
      } noraise {
        value => Ok(value)
      }
      let expr = match expr_result {
        Ok(value) => value
        Err(InvalidChar(pos, ch)) if ch == ']' =>
          ctx.raise_syntax_error_at(
            filter_position_to_offset(ctx.input, pos),
            "']'",
          )
        Err(other) => raise other
      }
      Some(expr)
    }
    ctx.skip_ws()
    if ctx.peek_char() is Some(':') {
      ctx.read_char() |> ignore
      ctx.skip_ws()
      if ctx.peek_char() is None {
        ctx.raise_eof_expecting()
      }
      let end_expr = if ctx.peek_char() is Some(']') {
        None
      } else {
        let expr_result : Result[Filter, FilterError] = try
          ctx.parse_comma(allow_as=false)
        catch {
          err => Err(err)
        } noraise {
          value => Ok(value)
        }
        let expr = match expr_result {
          Ok(value) => value
          Err(InvalidChar(pos, ch)) if ch == ']' =>
            ctx.raise_syntax_error_at(
              filter_position_to_offset(ctx.input, pos),
              "']'",
            )
          Err(other) => raise other
        }
        Some(expr)
      }
      if item_start is None && end_expr is None {
        ctx.raise_unexpected_at(ctx.offset)
      }
      let scoped_start = match item_start {
        Some(expr) => Some(with_leading_defs(expr))
        None => None
      }
      items.push(BracketSlice(scoped_start, end_expr))
      ctx.skip_ws()
      if ctx.peek_char() is None {
        ctx.raise_eof_expecting(expecting="'|' or ',' or ']'")
      }
      if ctx.peek_char() is Some(']') {
        ctx.read_char() |> ignore
        closed = true
      } else {
        ctx.raise_unexpected_at(ctx.offset, expecting="'|' or ',' or ']'")
      }
    } else {
      match item_start {
        Some(expr) => {
          items.push(BracketKey(with_leading_defs(expr)))
          ctx.skip_ws()
          match ctx.peek_char() {
            Some(',') => ctx.read_char() |> ignore
            Some(']') => {
              ctx.read_char() |> ignore
              closed = true
            }
            Some(_) =>
              ctx.raise_unexpected_at(
                ctx.offset,
                expecting="'|' or ',' or ':' or ']'",
              )
            None =>
              ctx.raise_eof_expecting(expecting="'|' or ',' or ':' or ']'")
          }
        }
        None => ctx.raise_unexpected_at(ctx.offset)
      }
    }
  }
  ctx.skip_ws()
  let optional = if ctx.peek_char() is Some('?') {
    ctx.read_char() |> ignore
    true
  } else {
    false
  }
  ctx.lower_bracket_items_on_base(base, items, optional)
}

///|
fn FilterCursor::parse_dot_suffix(
  ctx : FilterCursor,
) -> Filter raise FilterError {
  ctx.skip_ws()
  let mut dynamic_string_key : Filter? = None
  fn parse_index_or_field_item() -> Filter raise FilterError {
    ctx.skip_ws()
    match ctx.peek_char() {
      Some('\"') => Filter::field(ctx.parse_string_literal())
      Some(']') => ctx.raise_syntax_error_at(ctx.offset, "']'")
      None => ctx.raise_eof_expecting()
      _ =>
        match ctx.parse_optional_int() {
          Some(idx) => Filter::index(idx)
          None => ctx.invalid_char()
        }
    }
  }

  let base = match ctx.peek_char() {
    Some('[') => {
      ctx.read_char() |> ignore
      ctx.skip_ws()
      match ctx.peek_char() {
        Some(']') => {
          ctx.read_char() |> ignore
          Filter::iter()
        }
        _ => {
          let first_opt = if ctx.peek_char() is Some(':') {
            None
          } else {
            Some(parse_index_or_field_item())
          }
          ctx.skip_ws()
          if ctx.peek_char() is Some(':') {
            ctx.read_char() |> ignore
            ctx.skip_ws()
            let end = ctx.parse_optional_int()
            let start = match first_opt {
              Some(Index(start_i)) => Some(start_i)
              Some(_) => ctx.invalid_char()
              None => None
            }
            if start is None && end is None {
              ctx.invalid_char()
            }
            ctx.skip_ws()
            ctx.expect_char(']')
            Filter::slice(start, end)
          } else {
            match first_opt {
              Some(first) => {
                let mut combined = first
                let mut closed = false
                while !closed {
                  ctx.skip_ws()
                  match ctx.peek_char() {
                    Some(',') => {
                      ctx.read_char() |> ignore
                      let next = parse_index_or_field_item()
                      combined = Filter::comma(combined, next)
                    }
                    Some(']') => {
                      ctx.read_char() |> ignore
                      closed = true
                    }
                    Some(_) =>
                      ctx.raise_unexpected_at(
                        ctx.offset,
                        expecting="'|' or ',' or ']'",
                      )
                    None =>
                      ctx.raise_eof_expecting(expecting="'|' or ',' or ']'")
                  }
                }
                combined
              }
              None => ctx.raise_eof_expecting(expecting="'|' or ',' or ']'")
            }
          }
        }
      }
    }
    Some('\"') => {
      let expr = ctx.parse_string_expr()
      match expr {
        Literal(String(name)) => Filter::field(name)
        _ => {
          dynamic_string_key = Some(expr)
          Filter::identity()
        }
      }
    }
    Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_') =>
      Filter::field(ctx.parse_identifier())
    Some('.') => {
      ctx.read_char() |> ignore
      Filter::identity()
    }
    _ => Filter::identity()
  }
  ctx.skip_ws()
  let optional = if ctx.peek_char() is Some('?') {
    ctx.read_char() |> ignore
    true
  } else {
    false
  }
  match dynamic_string_key {
    Some(key) =>
      ctx.lower_bracket_keys_on_base(Filter::identity(), [key], optional)
    None =>
      if optional {
        match base {
          Field(name) => Filter::field_opt(name)
          Index(i) => Filter::index_opt(i)
          Slice(start, end) => Filter::slice_opt(start, end)
          Iter => Filter::iter_opt()
          _ => base
        }
      } else {
        base
      }
  }
}

///|
fn FilterCursor::parse_dot_expr(ctx : FilterCursor) -> Filter raise FilterError {
  ctx.expect_char('.')
  if ctx.peek_char() is Some('.') {
    ctx.read_char() |> ignore
    return Filter::recurse()
  }
  let dot_offset = ctx.offset - 1
  let saved_after_dot = ctx.offset
  ctx.skip_ws()
  if ctx.peek_char() is Some('.') &&
    ctx.offset + 1 < ctx.end_offset &&
    ctx.input.unsafe_get(ctx.offset + 1).to_int().unsafe_to_char() == '.' {
    let token_offset = ctx.offset
    let first = diagnostic_at(
      ctx.input,
      token_offset,
      "syntax error, unexpected ..",
    )
    let second = diagnostic_at(
      ctx.input,
      dot_offset,
      "try .[\"field\"] instead of .field for unusually named fields",
      prev=filter_offset_to_position(ctx.input, token_offset),
    )
    ctx.raise_diagnostic([first, second])
  }
  ctx.offset = saved_after_dot
  let mut current = Filter::identity()
  match ctx.peek_char() {
    Some('[') => current = ctx.parse_bracket_postfix(current)
    Some('\"' | '.') => {
      let first = ctx.parse_dot_suffix()
      if first is Identity {
        ()
      } else {
        current = Filter::pipe(current, first)
      }
    }
    Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_') => {
      let first = ctx.parse_dot_suffix()
      if first is Identity {
        ()
      } else {
        current = Filter::pipe(current, first)
      }
    }
    _ => ()
  }
  let mut parsing = true
  while parsing {
    ctx.skip_ws()
    match ctx.peek_char() {
      Some('.') =>
        match ctx.parse_postfix_dot_suffix() {
          Some(suffix) =>
            if suffix is Identity {
              ()
            } else {
              current = Filter::pipe(current, suffix)
            }
          None => parsing = false
        }
      Some('[') => current = ctx.parse_bracket_postfix(current)
      _ => parsing = false
    }
  }
  current
}

///|
fn FilterCursor::parse_postfix_dot_suffix(
  ctx : FilterCursor,
) -> Filter? raise FilterError {
  let dot_offset = ctx.offset
  let saved = ctx.offset
  ctx.read_char() |> ignore
  match ctx.peek_char() {
    Some(c) if c is ('0'..<='9') => {
      ctx.offset = saved
      None
    }
    Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_' | '[' | '"') =>
      Some(ctx.parse_dot_suffix())
    _ => {
      ctx.skip_ws()
      let had_ws = ctx.offset > dot_offset + 1
      match ctx.peek_char() {
        Some('[' | '"') => Some(ctx.parse_dot_suffix())
        Some('.') if !had_ws =>
          ctx.raise_syntax_error_at(dot_offset, "..", expecting="end of file")
        None =>
          ctx.raise_diagnostic([
            diagnostic_at(
              ctx.input,
              dot_offset,
              "syntax error, unexpected end of file, expecting FORMAT or QQSTRING_START or '['",
            ),
          ])
        Some(_) =>
          ctx.raise_unexpected_at(
            ctx.offset,
            expecting="FORMAT or QQSTRING_START or '['",
          )
      }
    }
  }
}

///|
fn FilterCursor::parse_primary(ctx : FilterCursor) -> Filter raise FilterError {
  ctx.skip_ws()
  let primary_offset = ctx.offset
  fn parse_postfix(base0 : Filter) -> Filter raise FilterError {
    let mut base = base0
    let mut parsing = true
    while parsing {
      ctx.skip_ws()
      match ctx.peek_char() {
        Some('[') => base = ctx.parse_bracket_postfix(base)
        Some('.') =>
          match ctx.parse_postfix_dot_suffix() {
            Some(suffix) =>
              if suffix is Identity {
                ()
              } else {
                base = Filter::pipe(base, suffix)
              }
            None => parsing = false
          }
        _ => parsing = false
      }
    }
    base
  }

  fn parse_reduce_like(is_foreach : Bool) -> Filter raise FilterError {
    let source = ctx.parse_comma(allow_as=false, allow_def=false)
    ctx.skip_ws()
    guard ctx.try_keyword("as") else { ctx.invalid_char() }
    let pattern = ctx.parse_as_pattern()
    ctx.skip_ws()
    ctx.expect_char('(')
    let init = ctx.parse_comma()
    ctx.skip_ws()
    match ctx.peek_char() {
      Some(';') => ctx.read_char() |> ignore
      Some(_) =>
        ctx.raise_unexpected_at(ctx.offset, expecting="'|' or ',' or ';'")
      None => ctx.raise_eof_expecting(expecting="'|' or ',' or ';'")
    }
    let update = ctx.parse_comma()
    if is_foreach {
      ctx.skip_ws()
      let extract = match ctx.peek_char() {
        Some(';') => {
          ctx.read_char() |> ignore
          ctx.parse_comma()
        }
        Some(')') => Filter::identity()
        Some(_) =>
          ctx.raise_unexpected_at(
            ctx.offset,
            expecting="'|' or ',' or ';' or ')'",
          )
        None => ctx.raise_eof_expecting(expecting="'|' or ',' or ';' or ')'")
      }
      ctx.skip_ws()
      match ctx.peek_char() {
        Some(')') => ctx.read_char() |> ignore
        Some(_) =>
          ctx.raise_unexpected_at(ctx.offset, expecting="'|' or ',' or ')'")
        None => ctx.raise_eof_expecting(expecting="'|' or ',' or ')'")
      }
      match pattern {
        Var(name) => Filter::foreach(source, name, init, update, extract)
        _ => {
          let tmp = ctx.fresh_as_tmp()
          let source_var = Filter::var_(tmp)
          Filter::foreach(
            source,
            tmp,
            init,
            ctx.lower_as_pattern_with_source(source_var, pattern, update),
            ctx.lower_as_pattern_with_source(source_var, pattern, extract),
          )
        }
      }
    } else {
      ctx.skip_ws()
      match ctx.peek_char() {
        Some(')') => ctx.read_char() |> ignore
        Some(_) =>
          ctx.raise_unexpected_at(ctx.offset, expecting="'|' or ',' or ')'")
        None => ctx.raise_eof_expecting(expecting="'|' or ',' or ')'")
      }
      match pattern {
        Var(name) => Filter::reduce(source, name, init, update)
        _ => {
          let tmp = ctx.fresh_as_tmp()
          let source_var = Filter::var_(tmp)
          Filter::reduce(
            source,
            tmp,
            init,
            ctx.lower_as_pattern_with_source(source_var, pattern, update),
          )
        }
      }
    }
  }

  fn parse_label_expr() -> Filter raise FilterError {
    ctx.skip_ws()
    ctx.expect_char('$')
    let name = ctx.parse_identifier()
    ctx.skip_ws()
    ctx.expect_as_pipe()
    let body = ctx.parse_comma()
    Filter::label(name, body)
  }

  fn parse_break_expr() -> Filter raise FilterError {
    ctx.skip_ws()
    ctx.expect_char('$')
    Filter::break_(ctx.parse_identifier())
  }

  let base = match ctx.peek_char() {
    Some('.') => {
      let saved = ctx.offset
      ctx.read_char() |> ignore
      let next = ctx.peek_char()
      ctx.offset = saved
      match next {
        Some(c) if c is ('0'..<='9') =>
          Filter::literal(ctx.parse_number_literal())
        _ => ctx.parse_dot_expr()
      }
    }
    Some('[') => ctx.parse_array_literal()
    Some('{') => ctx.parse_object_literal()
    Some('(') => ctx.parse_paren_expr()
    Some('$') => {
      ctx.read_char() |> ignore
      Filter::var_(ctx.parse_qualified_identifier())
    }
    Some('@') => {
      ctx.read_char() |> ignore
      match ctx.peek_char() {
        Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_') => {
          let name = "@" + ctx.parse_identifier()
          ctx.skip_ws()
          if ctx.peek_char() is Some('\"') {
            ctx.parse_format_string_expr(name)
          } else {
            Filter::builtin(name)
          }
        }
        _ => ctx.invalid_char(shift=-1)
      }
    }
    Some('\"') => ctx.parse_string_expr()
    Some('t') =>
      if ctx.try_keyword("true") {
        Filter::literal(Value::boolean(true))
      } else if ctx.try_keyword("try") {
        // jq's `try` binds only to the next unary expression unless grouped.
        let inner = ctx.parse_unary()
        ctx.skip_ws()
        if ctx.try_keyword("catch") {
          let handler_result : Result[Filter, FilterError] = try
            ctx.parse_unary()
          catch {
            err => Err(err)
          } noraise {
            value => Ok(value)
          }
          let handler = match handler_result {
            Ok(value) => value
            Err(InvalidEof(pos)) => {
              let eof_offset = filter_position_to_offset(ctx.input, pos)
              ctx.raise_diagnostic([
                diagnostic_at(
                  ctx.input,
                  eof_offset,
                  "syntax error, unexpected end of file",
                ),
                diagnostic_at(
                  ctx.input,
                  primary_offset,
                  "Possibly unterminated 'try' statement",
                  prev=pos,
                ),
              ])
            }
            Err(other) => raise other
          }
          Filter::try_catch(inner, handler)
        } else {
          Filter::try_catch(inner, Filter::empty())
        }
      } else {
        ctx.parse_identifier_or_call()
      }
    Some('f') =>
      if ctx.try_keyword("false") {
        Filter::literal(Value::boolean(false))
      } else if ctx.try_keyword("foreach") {
        parse_reduce_like(true)
      } else {
        ctx.parse_identifier_or_call()
      }
    Some('n') =>
      if ctx.try_keyword("null") {
        Filter::literal(Value::null())
      } else {
        ctx.parse_identifier_or_call()
      }
    Some('r') =>
      if ctx.try_keyword("reduce") {
        parse_reduce_like(false)
      } else {
        ctx.parse_identifier_or_call()
      }
    Some('l') =>
      if ctx.try_keyword("label") {
        parse_label_expr()
      } else {
        ctx.parse_identifier_or_call()
      }
    Some('b') =>
      if ctx.try_keyword("break") {
        parse_break_expr()
      } else {
        ctx.parse_identifier_or_call()
      }
    Some('i') =>
      if ctx.try_keyword("if") {
        ctx.skip_ws()
        let cond0 = ctx.parse_comma()
        ctx.skip_ws()
        guard ctx.try_keyword("then") else { ctx.invalid_char() }
        let then0 = ctx.parse_comma()
        let branches = [(cond0, then0)]
        ctx.skip_ws()
        while ctx.try_keyword("elif") {
          let elif_cond = ctx.parse_comma()
          ctx.skip_ws()
          guard ctx.try_keyword("then") else { ctx.invalid_char() }
          let elif_then = ctx.parse_comma()
          branches.push((elif_cond, elif_then))
          ctx.skip_ws()
        }
        let mut has_else = false
        let else_branch = if ctx.try_keyword("else") {
          has_else = true
          ctx.parse_comma()
        } else {
          Filter::identity()
        }
        ctx.skip_ws()
        if ctx.peek_char() is None {
          let eof = filter_eof_position(ctx.input)
          let eof_offset = filter_position_to_offset(ctx.input, eof)
          let prefix = if has_else {
            "syntax error, unexpected end of file, expecting end or '|' or ','"
          } else {
            "syntax error, unexpected end of file"
          }
          ctx.raise_diagnostic([
            diagnostic_at(ctx.input, eof_offset, prefix),
            diagnostic_at(
              ctx.input,
              primary_offset,
              "Possibly unterminated 'if' statement",
              prev=eof,
            ),
          ])
        }
        guard ctx.try_keyword("end") else { ctx.invalid_char() }
        let mut out = else_branch
        for i in 0..<branches.length() {
          let idx = branches.length() - 1 - i
          let (c, t) = branches[idx]
          out = Filter::if_else(c, t, out)
        }
        out
      } else {
        ctx.parse_identifier_or_call()
      }
    Some('-') | Some('0'..<='9') => Filter::literal(ctx.parse_number_literal())
    Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_') =>
      ctx.parse_identifier_or_call()
    Some(c) if c
      is ('*'
      | '/'
      | '%'
      | '+'
      | '='
      | '!'
      | '<'
      | '>'
      | '?'
      | '|'
      | ','
      | ';'
      | ':') => ctx.raise_unexpected_at(ctx.offset)
    Some(_) => ctx.invalid_char()
    None => raise InvalidEof(filter_eof_position(ctx.input))
  }
  let base = parse_postfix(base)
  ctx.skip_ws()
  match ctx.peek_char() {
    Some('?') => {
      ctx.read_char() |> ignore
      Filter::try_(base)
    }
    _ => base
  }
}

///|
fn FilterCursor::parse_identifier_or_call(
  ctx : FilterCursor,
) -> Filter raise FilterError {
  let name = ctx.parse_qualified_identifier()
  ctx.skip_ws()
  match ctx.peek_char() {
    Some('(') => {
      ctx.read_char() |> ignore
      ctx.skip_ws()
      if ctx.peek_char() is Some(')') {
        ctx.raise_syntax_error_at(ctx.offset, "')'")
      }
      let args = []
      let mut closed = false
      while !closed {
        let arg_result : Result[Filter, FilterError] = try
          ctx.parse_comma()
        catch {
          err => Err(err)
        } noraise {
          value => Ok(value)
        }
        let arg = match arg_result {
          Ok(value) => value
          Err(InvalidChar(pos, ch)) if ch == ')' =>
            ctx.raise_syntax_error_at(
              filter_position_to_offset(ctx.input, pos),
              "')'",
            )
          Err(other) => raise other
        }
        args.push(arg)
        ctx.skip_ws()
        match ctx.peek_char() {
          Some(';') => {
            ctx.read_char() |> ignore
            ctx.skip_ws()
            if ctx.peek_char() is None {
              ctx.raise_eof_expecting()
            }
          }
          Some(')') => {
            ctx.read_char() |> ignore
            closed = true
          }
          Some(_) => ctx.raise_unexpected_at(ctx.offset, expecting="';' or ')'")
          None => ctx.raise_eof_expecting(expecting="';' or ')'")
        }
      }
      Filter::call(name, args)
    }
    _ => Filter::builtin(name)
  }
}

///|
fn filter_max_nesting_depth() -> Int32 {
  MAX_FILTER_DEPTH
}

///|
fn FilterCursor::parse_paren_expr(
  ctx : FilterCursor,
) -> Filter raise FilterError {
  let result : Result[Filter, FilterError] = try
    ctx.parse_paren_expr_inner()
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  match result {
    Ok(value) => value
    Err(err) => {
      ctx.error_consumed = true
      raise err
    }
  }
}

///|
fn FilterCursor::parse_paren_expr_inner(
  ctx : FilterCursor,
) -> Filter raise FilterError {
  ctx.nesting_depth += 1
  if ctx.nesting_depth > filter_max_nesting_depth() {
    ctx.raise_diagnostic_at(ctx.offset, "Filter nesting too deep")
  }
  ctx.expect_char('(')
  let inner_result : Result[Filter, FilterError] = try
    ctx.parse_scoped()
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  let inner = match inner_result {
    Ok(value) => value
    Err(InvalidChar(pos, ch)) if ch == ')' =>
      ctx.raise_syntax_error_at(
        filter_position_to_offset(ctx.input, pos),
        "')'",
      )
    Err(other) => raise other
  }
  ctx.skip_ws()
  match ctx.peek_char() {
    Some(')') => ctx.read_char() |> ignore
    Some(_) =>
      ctx.raise_unexpected_at(ctx.offset, expecting="'|' or ',' or ')'")
    None => ctx.raise_eof_expecting(expecting="'|' or ',' or ')'")
  }
  ctx.nesting_depth -= 1
  inner
}

///|
fn FilterCursor::parse_array_literal(
  ctx : FilterCursor,
) -> Filter raise FilterError {
  let result : Result[Filter, FilterError] = try
    ctx.parse_array_literal_inner()
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  match result {
    Ok(value) => value
    Err(err) => {
      ctx.error_consumed = true
      raise err
    }
  }
}

///|
fn FilterCursor::parse_array_literal_inner(
  ctx : FilterCursor,
) -> Filter raise FilterError {
  ctx.expect_char('[')
  ctx.skip_ws()
  if ctx.peek_char() is Some(']') {
    ctx.read_char() |> ignore
    return Array([])
  }
  let expr_result : Result[Filter, FilterError] = try ctx.parse_comma() catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  let expr = match expr_result {
    Ok(value) => value
    Err(InvalidChar(pos, ch)) if ch == ']' =>
      ctx.raise_syntax_error_at(
        filter_position_to_offset(ctx.input, pos),
        "']'",
      )
    Err(other) => raise other
  }
  ctx.skip_ws()
  if ctx.peek_char() is None {
    ctx.raise_eof_expecting(expecting="'|' or ',' or ']'")
  }
  if ctx.peek_char() is Some(']') {
    ctx.read_char() |> ignore
  } else {
    ctx.raise_unexpected_at(ctx.offset, expecting="'|' or ',' or ']'")
  }
  Array([expr])
}

///|
fn FilterCursor::lower_object_item_filter(
  ctx : FilterCursor,
  key_filter : Filter,
  value_filter : Filter,
  shorthand_dynamic : Bool,
) -> Filter {
  let input_tmp = ctx.fresh_as_tmp()
  let input_var = Filter::var_(input_tmp)
  let key_tmp = ctx.fresh_as_tmp()
  let key_var = Filter::var_(key_tmp)
  let key_on_input = Filter::pipe(input_var, key_filter)
  let value_on_input = if shorthand_dynamic {
    Filter::pipe(input_var, Filter::call("getpath", [Array([key_var])]))
  } else {
    Filter::pipe(input_var, value_filter)
  }
  let path = Filter::Array([key_var])
  let set_expr = Filter::pipe(
    Filter::literal(Value::object(Map([]))),
    Filter::call("setpath", [path, value_on_input]),
  )
  Filter::as_(
    Filter::identity(),
    input_tmp,
    Filter::as_(key_on_input, key_tmp, set_expr),
  )
}

///|
priv struct ObjectKeyRecoveryState {
  mut first_key_offset : Int32
  mut current_key_offset : Int32
  mut phase : Int32
}

///|
fn filter_object_key_hint_offset(
  ctx : FilterCursor,
  err : FilterError,
  state : ObjectKeyRecoveryState,
) -> Int32? {
  if ctx.error_consumed || filter_error_should_skip_object_hint(err) {
    return None
  }
  let hint_offset = if state.phase == 2 {
    state.first_key_offset
  } else {
    state.current_key_offset
  }
  if hint_offset < 0 {
    return None
  }
  let error_offset = match filter_error_first_offset(ctx.input, err) {
    Some(offset) => offset
    None => ctx.offset
  }
  match
    filter_find_object_recovery_colon(ctx.input, error_offset, ctx.end_offset) {
    Some(_) => Some(hint_offset)
    None => None
  }
}

///|
fn FilterCursor::parse_object_literal(
  ctx : FilterCursor,
) -> Filter raise FilterError {
  let state : ObjectKeyRecoveryState = {
    first_key_offset: -1,
    current_key_offset: -1,
    phase: 0,
  }
  let result : Result[Filter, FilterError] = try
    ctx.parse_object_literal_body(state)
  catch {
    err => Err(err)
  } noraise {
    value => Ok(value)
  }
  match result {
    Ok(value) => value
    Err(err) => {
      match filter_object_key_hint_offset(ctx, err, state) {
        Some(hint_offset) =>
          match filter_error_to_diagnostics(ctx.input, err) {
            Some(lines) => {
              let out = lines.copy()
              let prev : Position? = if lines.length() > 0 &&
                lines[lines.length() - 1].has_location() {
                let last = lines[lines.length() - 1]
                Some({ line: last.line, column: last.column, })
              } else {
                None
              }
              let hint = match prev {
                Some(pos) =>
                  diagnostic_at(
                    ctx.input,
                    hint_offset,
                    "May need parentheses around object key expression",
                    prev=pos,
                  )
                None =>
                  diagnostic_at(
                    ctx.input,
                    hint_offset,
                    "May need parentheses around object key expression",
                  )
              }
              out.push(hint)
              ctx.error_consumed = true
              raise Diagnostics(out)
            }
            None => ()
          }
        None => ()
      }
      ctx.error_consumed = true
      raise err
    }
  }
}

///|
fn FilterCursor::parse_object_literal_body(
  ctx : FilterCursor,
  state : ObjectKeyRecoveryState,
) -> Filter raise FilterError {
  ctx.expect_char('{')
  let object_start_offset = ctx.offset - 1
  ctx.skip_ws()
  if ctx.peek_char() is None {
    ctx.raise_syntax_error_at(object_start_offset, "end of file")
  }
  if ctx.peek_char() is Some('}') {
    ctx.read_char() |> ignore
    return Object([])
  }
  let static_items = []
  let dynamic_items = []
  let mut use_dynamic_lowering = false
  let mut closed = false
  while !closed {
    ctx.skip_ws()
    let entry_start_offset = ctx.offset
    state.current_key_offset = entry_start_offset
    if state.first_key_offset < 0 {
      state.first_key_offset = entry_start_offset
    }
    state.phase = 0
    let (key_filter0, var_key_name) = match ctx.peek_char() {
      Some('\"') => {
        let key_result : Result[Filter, FilterError] = try
          ctx.parse_string_expr()
        catch {
          err => Err(err)
        } noraise {
          value => Ok(value)
        }
        match key_result {
          Ok(value) => (value, None)
          Err(err) => {
            ctx.error_consumed = true
            raise err
          }
        }
      }
      Some('(') => {
        ctx.read_char() |> ignore
        ctx.skip_ws()
        let key_offset = ctx.offset
        let key_expr = ctx.parse_scoped()
        ctx.skip_ws()
        match ctx.peek_char() {
          Some(')') => ctx.read_char() |> ignore
          Some(_) =>
            ctx.raise_unexpected_at(ctx.offset, expecting="'|' or ',' or ')'")
          None => ctx.raise_eof_expecting(expecting="'|' or ',' or ')'")
        }
        let key_diag = object_key_diagnostic_prefix_from_filter(key_expr)
        match key_diag {
          Some(prefix) => ctx.raise_diagnostic_at(key_offset, prefix)
          None => ()
        }
        (key_expr, None)
      }
      Some('$') => {
        ctx.read_char() |> ignore
        let name = ctx.parse_identifier()
        (Filter::literal(Value::string(name)), Some(name))
      }
      Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_') =>
        (Filter::literal(Value::string(ctx.parse_identifier())), None)
      Some(_) => ctx.raise_unexpected_at(ctx.offset)
      None => ctx.raise_eof_expecting()
    }
    let mut key_filter = key_filter0
    let mut static_key = filter_string_literal_value(key_filter)
    ctx.skip_ws()
    let mut shorthand_dynamic = false
    let value = if ctx.peek_char() is Some(':') {
      ctx.read_char() |> ignore
      state.phase = 1
      match var_key_name {
        Some(name) => {
          key_filter = Filter::var_(name)
          static_key = None
        }
        None => ()
      }
      let value_result : Result[Filter, FilterError] = try
        ctx.parse_pipe_scoped()
      catch {
        err => Err(err)
      } noraise {
        value => Ok(value)
      }
      match value_result {
        Ok(value) => value
        Err(InvalidChar(pos, ch)) if ch == '}' =>
          ctx.raise_syntax_error_at(
            filter_position_to_offset(ctx.input, pos),
            "'}'",
          )
        Err(other) => raise other
      }
    } else {
      match var_key_name {
        Some(name) => Filter::var_(name)
        None =>
          match static_key {
            Some(name) => Filter::pipe(Filter::identity(), Filter::field(name))
            None => {
              shorthand_dynamic = true
              Filter::identity()
            }
          }
      }
    }
    state.phase = 2

    if use_dynamic_lowering {
      dynamic_items.push(
        ctx.lower_object_item_filter(key_filter, value, shorthand_dynamic),
      )
    } else {
      match static_key {
        Some(name) if !shorthand_dynamic => static_items.push((name, value))
        _ => {
          use_dynamic_lowering = true
          for kv in static_items {
            dynamic_items.push(
              ctx.lower_object_item_filter(
                Filter::literal(Value::string(kv.0)),
                kv.1,
                false,
              ),
            )
          }
          dynamic_items.push(
            ctx.lower_object_item_filter(key_filter, value, shorthand_dynamic),
          )
        }
      }
    }
    ctx.skip_ws()
    match ctx.peek_char() {
      Some(',') => {
        ctx.read_char() |> ignore
        ctx.skip_ws()
        if ctx.peek_char() is Some('}') {
          ctx.read_char() |> ignore
          closed = true
        }
      }
      Some('}') => {
        ctx.read_char() |> ignore
        closed = true
      }
      Some(_) => ctx.raise_unexpected_at(ctx.offset, expecting="'}'")
      None => ctx.raise_eof_expecting(expecting="'}'")
    }
  }
  if !use_dynamic_lowering {
    return Object(static_items)
  }
  if dynamic_items.length() == 0 {
    return Object([])
  }
  let mut out = dynamic_items[0]
  for i in 1..<dynamic_items.length() {
    out = Filter::add(out, dynamic_items[i])
  }
  out
}
