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
  allow_slice~ : Bool = true,
) -> Filter raise FilterError {
  let result : Result[Filter, FilterError] = try
    ctx.parse_bracket_postfix_inner(base, allow_slice~)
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
  allow_slice~ : Bool,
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
      if !allow_slice {
        ctx.raise_unexpected_at(ctx.offset)
      }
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
      if !allow_slice {
        ctx.raise_unexpected_at(ctx.offset, expecting="'|' or ',' or ']'")
      }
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
fn jq_token_is_term_reject_keyword(name : String) -> Bool {
  name == "then" ||
  name == "else" ||
  name == "elif" ||
  name == "end" ||
  name == "and" ||
  name == "or" ||
  name == "as" ||
  name == "catch" ||
  name == "def" ||
  name == "import" ||
  name == "include" ||
  name == "module" ||
  name == "label"
}

///|
fn jq_token_is_keyword(name : String) -> Bool {
  jq_token_is_term_reject_keyword(name) ||
  name == "if" ||
  name == "reduce" ||
  name == "foreach" ||
  name == "try" ||
  name == "break"
}

///|
fn jq_token_can_follow_term(name : String) -> Bool {
  name == "then" ||
  name == "else" ||
  name == "elif" ||
  name == "end" ||
  name == "and" ||
  name == "or" ||
  name == "as" ||
  name == "catch" ||
  name == "'+'" ||
  name == "'-'" ||
  name == "'*'" ||
  name == "'/'" ||
  name == "'%'" ||
  name == "'='" ||
  name == "==" ||
  name == "!=" ||
  name == "'<'" ||
  name == "'>'" ||
  name == "<=" ||
  name == ">=" ||
  name == "//" ||
  name == "|=" ||
  name == "+=" ||
  name == "-=" ||
  name == "*=" ||
  name == "/=" ||
  name == "%=" ||
  name == "//=" ||
  name == "'|'" ||
  name == "','" ||
  name == "';'" ||
  name == "':'" ||
  name == "')'" ||
  name == "']'" ||
  name == "'}'" ||
  name == "QQSTRING_INTERP_END"
}

///|
fn jq_token_can_start_query(name : String) -> Bool {
  name == "IDENT" ||
  name == "BINDING" ||
  name == "$__loc__" ||
  name == "'$'" ||
  name == "LITERAL" ||
  name == "QQSTRING_START" ||
  name == "FORMAT" ||
  name == "FIELD" ||
  name == ".." ||
  name == "'.'" ||
  name == "'['" ||
  name == "'{'" ||
  name == "'('" ||
  name == "'-'" ||
  name == "if" ||
  name == "try" ||
  name == "reduce" ||
  name == "foreach" ||
  name == "break" ||
  name == "label"
}

///|
fn jq_token_can_start_expr(name : String) -> Bool {
  name == "IDENT" ||
  name == "BINDING" ||
  name == "$__loc__" ||
  name == "'$'" ||
  name == "LITERAL" ||
  name == "QQSTRING_START" ||
  name == "FORMAT" ||
  name == "FIELD" ||
  name == ".." ||
  name == "'.'" ||
  name == "'['" ||
  name == "'{'" ||
  name == "'('" ||
  name == "'-'" ||
  name == "if" ||
  name == "try" ||
  name == "reduce" ||
  name == "foreach" ||
  name == "break"
}

///|
fn FilterCursor::parse_dot_suffix(
  ctx : FilterCursor,
  base_input~ : Filter = Filter::identity(),
  dot_hint_offset? : Int32,
) -> Filter raise FilterError {
  ctx.skip_ws()
  let mut dynamic_string_key : Filter? = None

  let base = match ctx.peek_char() {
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
    Some('@') => {
      let format_token = match ctx.next_significant_token_at(ctx.offset) {
        Some(token) if token.name == "FORMAT" => token
        Some(token) => ctx.raise_expected_token_or_eof(Some(token), "FORMAT")
        None => ctx.raise_eof_expecting(expecting="FORMAT")
      }
      let format_name = ctx.input
        .exact_view(start=format_token.start, end=format_token.end)
        .to_owned()
      ctx.offset = format_token.end
      ctx.skip_ws()
      let quote = ctx.next_significant_token_at(ctx.offset)
      let key_expr = match quote {
        Some(token) if token.name == "QQSTRING_START" => {
          ctx.offset = token.start
          ctx.parse_format_string_expr(format_name)
        }
        Some(token) => {
          let first_message = "syntax error, unexpected " +
            token.name +
            ", expecting QQSTRING_START"
          match dot_hint_offset {
            Some(dot_offset) =>
              ctx.raise_diagnostic_with_span_hint(
                dot_offset,
                Some(token),
                first_message,
                "try .[\"field\"] instead of .field for unusually named fields",
              )
            None =>
              ctx.raise_diagnostic([
                diagnostic_at_jq_token(ctx.input, token, first_message),
              ])
          }
        }
        None => {
          let first_message = "syntax error, unexpected end of file, expecting QQSTRING_START"
          match dot_hint_offset {
            Some(dot_offset) =>
              ctx.raise_diagnostic_with_span_hint(
                dot_offset,
                ctx.last_jq_token(),
                first_message,
                "try .[\"field\"] instead of .field for unusually named fields",
              )
            None =>
              match ctx.last_jq_token() {
                Some(token) =>
                  ctx.raise_diagnostic([
                    diagnostic_at_jq_token(ctx.input, token, first_message),
                  ])
                None =>
                  ctx.raise_diagnostic([
                    diagnostic_at_offset_with_caret(
                      ctx.input,
                      ctx.offset,
                      first_message,
                      1,
                    ),
                  ])
              }
          }
        }
      }
      match key_expr {
        Literal(String(name)) => Filter::field(name)
        _ => {
          dynamic_string_key = Some(key_expr)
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
    Some(key) => ctx.lower_bracket_keys_on_base(base_input, [key], optional)
    None =>
      if optional {
        match base {
          Field(name) => Filter::pipe(base_input, Filter::field_opt(name))
          Index(i) => Filter::pipe(base_input, Filter::index_opt(i))
          Slice(start, end) =>
            Filter::pipe(base_input, Filter::slice_opt(start, end))
          Iter => Filter::pipe(base_input, Filter::iter_opt())
          _ => Filter::pipe(base_input, base)
        }
      } else {
        Filter::pipe(base_input, base)
      }
  }
}

///|
fn FilterCursor::parse_dot_expr(ctx : FilterCursor) -> Filter raise FilterError {
  let dot_offset = ctx.offset
  ctx.expect_char('.')
  if ctx.peek_char() is Some('.') {
    ctx.read_char() |> ignore
    return Filter::recurse()
  }
  match ctx.peek_char() {
    Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_') =>
      return ctx.parse_dot_suffix()
    _ => ()
  }
  match ctx.next_significant_token_at(ctx.offset) {
    None => Filter::identity()
    Some(token) if token.name == "IDENT" => {
      let after = ctx.next_significant_token_at(token.end)
      let first_message = match after {
        Some(next) => "syntax error, unexpected " + next.name
        None => "syntax error, unexpected end of file"
      }
      let error_token = match after {
        Some(next) => Some(next)
        None => ctx.last_jq_token()
      }
      ctx.raise_diagnostic_with_span_hint(
        dot_offset, error_token, first_message, "try .[\"field\"] instead of .field for unusually named fields",
      )
    }
    Some(token) if token.name == "QQSTRING_START" || token.name == "FORMAT" =>
      ctx.parse_dot_suffix(dot_hint_offset=dot_offset)
    Some(token) if token.name == "'['" ||
      token.name == "'?'" ||
      token.name == "FIELD" ||
      jq_token_can_follow_term(token.name) => Filter::identity()
    Some(token) =>
      ctx.raise_diagnostic_with_span_hint(
        dot_offset,
        Some(token),
        "syntax error, unexpected " + token.name,
        "try .[\"field\"] instead of .field for unusually named fields",
      )
  }
}

///|
fn FilterCursor::parse_postfix_dot_suffix(
  ctx : FilterCursor,
  base : Filter,
) -> Filter? raise FilterError {
  match ctx.next_significant_token_at(ctx.offset) {
    Some(token) if token.name == ".." => return None
    _ => ()
  }
  ctx.read_char() |> ignore
  match ctx.next_significant_token_at(ctx.offset) {
    Some(token) if token.name == "'['" =>
      Some(ctx.parse_bracket_postfix(base, allow_slice=false))
    Some(token) if token.name == "QQSTRING_START" || token.name == "FORMAT" =>
      Some(ctx.parse_dot_suffix(base_input=base))
    Some(token) =>
      ctx.raise_syntax_error_at(
        token.start,
        token.name,
        expecting="FORMAT or QQSTRING_START or '['",
      )
    None => ctx.raise_eof_expecting(expecting="FORMAT or QQSTRING_START or '['")
  }
}

///|
fn FilterCursor::unterminated_lines(
  ctx : FilterCursor,
  primary_offset : Int32,
  message : String,
  first_lines : Array[Diagnostic],
  end_offset : Int32,
) -> Array[Diagnostic] {
  let span = filter_utf8_byte_len_between(ctx.input, primary_offset, end_offset)
  let out = first_lines.copy()
  out.push(
    diagnostic_at_offset_with_caret(ctx.input, primary_offset, message, span),
  )
  out
}

///|
fn FilterCursor::parse_primary(ctx : FilterCursor) -> Filter raise FilterError {
  ctx.skip_ws()
  let primary_offset = ctx.offset
  match ctx.next_significant_token_at(ctx.offset) {
    Some(token) if jq_token_is_term_reject_keyword(token.name) =>
      ctx.raise_syntax_error_at(token.start, token.name)
    _ => ()
  }
  fn parse_postfix(base0 : Filter) -> Filter raise FilterError {
    let mut base = base0
    let mut parsing = true
    while parsing {
      ctx.skip_ws()
      match ctx.peek_char() {
        Some('[') => base = ctx.parse_bracket_postfix(base)
        Some('?') => {
          ctx.read_char() |> ignore
          base = Filter::try_(base)
        }
        Some('.') =>
          match ctx.next_significant_token_at(ctx.offset) {
            Some(token) if token.name == "FIELD" => {
              let name = ctx.input
                .exact_view(start=token.start + 1, end=token.end)
                .to_owned()
              ctx.offset = token.end
              base = Filter::pipe(base, Filter::field(name))
            }
            Some(token) if token.name == ".." || token.name == "LITERAL" =>
              parsing = false
            _ =>
              match ctx.parse_postfix_dot_suffix(base) {
                Some(next) => base = next
                None => parsing = false
              }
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

  fn parse_break_expr() -> Filter raise FilterError {
    ctx.skip_ws()
    match ctx.next_significant_token_at(ctx.offset) {
      Some(token) if token.name == "BINDING" => {
        ctx.offset = token.end
        let name = ctx.input
          .exact_view(start=token.start + 1, end=token.end)
          .to_owned()
        Filter::break_(name)
      }
      Some(token) =>
        ctx.raise_diagnostic_with_span_hint(
          primary_offset,
          Some(token),
          "syntax error, unexpected " + token.name + ", expecting BINDING",
          "break requires a label to break to",
        )
      None =>
        ctx.raise_diagnostic_with_span_hint(
          primary_offset,
          ctx.last_jq_token(),
          "syntax error, unexpected end of file, expecting BINDING",
          "break requires a label to break to",
        )
    }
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
      let token = ctx.next_significant_token_at(ctx.offset)
      if token is Some(tok) && tok.name == "'$'" {
        ctx.read_char() |> ignore
        match ctx.next_significant_token_at(ctx.offset) {
          None => ctx.raise_eof_expecting(expecting="'$'")
          Some(next) => ctx.raise_expected_token_or_eof(Some(next), "'$'")
        }
      } else {
        ctx.read_char() |> ignore
        Filter::var_(ctx.parse_qualified_identifier())
      }
    }
    Some('@') => {
      let token = match ctx.next_significant_token_at(ctx.offset) {
        Some(tok) if tok.name == "FORMAT" => tok
        _ => ctx.invalid_char()
      }
      let name = ctx.input
        .exact_view(start=token.start, end=token.end)
        .to_owned()
      ctx.offset = token.end
      ctx.skip_ws()
      if ctx.peek_char() is Some('\"') {
        ctx.parse_format_string_expr(name)
      } else {
        Filter::builtin(name)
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
          let next_token = ctx.next_significant_token_at(ctx.offset)
          let can_start = match next_token {
            Some(token) => jq_token_can_start_expr(token.name)
            None => false
          }
          if !can_start {
            let (first_lines, end_offset) = match next_token {
              Some(token) =>
                (
                  [
                    diagnostic_at_jq_token(
                      ctx.input,
                      token,
                      "syntax error, unexpected " + token.name,
                    ),
                  ],
                  token.end,
                )
              None =>
                match ctx.last_jq_token() {
                  Some(token) =>
                    (
                      [
                        diagnostic_at_jq_token(
                          ctx.input,
                          token,
                          "syntax error, unexpected end of file",
                        ),
                      ],
                      token.end,
                    )
                  None =>
                    (
                      [
                        diagnostic_at_offset_with_caret(
                          ctx.input,
                          primary_offset,
                          "syntax error, unexpected end of file",
                          1,
                        ),
                      ],
                      primary_offset + 1,
                    )
                }
            }
            let lines = ctx.unterminated_lines(
              primary_offset, "Possibly unterminated 'try' statement", first_lines,
              end_offset,
            )
            ctx.raise_diagnostic(lines)
          }
          let handler = ctx.parse_unary()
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
        guard ctx.try_keyword("then") else {
          ctx.raise_unexpected_at(ctx.offset, expecting="then or '|' or ','")
        }
        let tail_result : Result[Filter, FilterError] = try {
          let then0 = ctx.parse_comma()
          let branches = [(cond0, then0)]
          ctx.skip_ws()
          while ctx.try_keyword("elif") {
            let elif_cond = ctx.parse_comma()
            ctx.skip_ws()
            guard ctx.try_keyword("then") else {
              ctx.raise_unexpected_at(
                ctx.offset,
                expecting="then or '|' or ','",
              )
            }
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
          let expectation = if has_else {
            ", expecting end or '|' or ','"
          } else {
            ""
          }
          if ctx.peek_char() is None {
            let first_lines = match ctx.last_jq_token() {
              Some(token) =>
                [
                  diagnostic_at_jq_token(
                    ctx.input,
                    token,
                    "syntax error, unexpected end of file" + expectation,
                  ),
                ]
              None =>
                [
                  diagnostic_at_offset_with_caret(
                    ctx.input,
                    primary_offset,
                    "syntax error, unexpected end of file" + expectation,
                    1,
                  ),
                ]
            }
            let end_offset = match ctx.last_jq_token() {
              Some(token) => token.end
              None => primary_offset + 1
            }
            let lines = ctx.unterminated_lines(
              primary_offset, "Possibly unterminated 'if' statement", first_lines,
              end_offset,
            )
            ctx.raise_diagnostic(lines)
          }
          let token = match ctx.next_significant_token_at(ctx.offset) {
            Some(token) => token
            None =>
              ctx.raise_diagnostic(
                ctx.unterminated_lines(
                  primary_offset,
                  "Possibly unterminated 'if' statement",
                  [
                    diagnostic_at_offset_with_caret(
                      ctx.input,
                      primary_offset,
                      "syntax error, unexpected end of file" + expectation,
                      1,
                    ),
                  ],
                  primary_offset + 1,
                ),
              )
          }
          let first = diagnostic_at_jq_token(
            ctx.input,
            token,
            "syntax error, unexpected " + token.name + expectation,
          )
          let lines = ctx.unterminated_lines(
            primary_offset,
            "Possibly unterminated 'if' statement",
            [first],
            token.end,
          )
          match token.name {
            "QQSTRING_INTERP_END" | "')'" | "']'" | "'}'" => {
              for line in lines {
                ctx.pending_diagnostics.push(line)
              }
              Filter::identity()
            }
            _ => {
              guard ctx.try_keyword("end") else { ctx.raise_diagnostic(lines) }
              let mut out = else_branch
              for i in 0..<branches.length() {
                let idx = branches.length() - 1 - i
                let (c, t) = branches[idx]
                out = Filter::if_else(c, t, out)
              }
              out
            }
          }
        } catch {
          err => Err(err)
        } noraise {
          value => Ok(value)
        }
        match tail_result {
          Ok(value) => value
          Err(err) =>
            match err {
              Diagnostics(lines) => {
                let mut already_unterminated = false
                for line in lines {
                  if line.message.has_prefix(
                      "Possibly unterminated 'if' statement",
                    ) {
                    already_unterminated = true
                  }
                }
                if already_unterminated {
                  ctx.raise_diagnostic(lines)
                } else {
                  let (first_lines, end_offset) = (
                    lines,
                    filter_error_to_diagnostic_and_end(ctx.input, err).1,
                  )
                  let lines = ctx.unterminated_lines(
                    primary_offset, "Possibly unterminated 'if' statement", first_lines,
                    end_offset,
                  )
                  ctx.raise_diagnostic(lines)
                }
              }
              _ => {
                let (first_lines, end_offset) = filter_error_to_diagnostic_and_end(
                  ctx.input,
                  err,
                )
                let lines = ctx.unterminated_lines(
                  primary_offset, "Possibly unterminated 'if' statement", first_lines,
                  end_offset,
                )
                ctx.raise_diagnostic(lines)
              }
            }
        }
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
    Some(_) => ctx.raise_unexpected_at(ctx.offset)
    None => ctx.raise_invalid_eof()
  }
  parse_postfix(base)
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
  let set_expr = Filter::pipe(
    Filter::literal(Value::object(Map([]))),
    Filter::call("__jqx_object_entry", [key_var, value_on_input]),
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
    let mut computed_key = false
    let (key_filter0, var_key_name, loc_key) = match ctx.peek_char() {
      Some('\"') => {
        let key_result : Result[Filter, FilterError] = try
          ctx.parse_string_expr()
        catch {
          err => Err(err)
        } noraise {
          value => Ok(value)
        }
        match key_result {
          Ok(value) => (value, None, false)
          Err(err) => {
            ctx.error_consumed = true
            raise err
          }
        }
      }
      Some('@') => {
        let token = match ctx.next_significant_token_at(ctx.offset) {
          Some(tok) if tok.name == "FORMAT" => tok
          _ => ctx.invalid_char()
        }
        let format_name = ctx.input
          .exact_view(start=token.start, end=token.end)
          .to_owned()
        ctx.offset = token.end
        ctx.skip_ws()
        match ctx.next_significant_token_at(ctx.offset) {
          Some(quote) if quote.name == "QQSTRING_START" => {
            ctx.offset = quote.start
            let key_result : Result[Filter, FilterError] = try
              ctx.parse_format_string_expr(format_name)
            catch {
              err => Err(err)
            } noraise {
              value => Ok(value)
            }
            match key_result {
              Ok(value) => (value, None, false)
              Err(err) => {
                ctx.error_consumed = true
                raise err
              }
            }
          }
          Some(quote) =>
            ctx.raise_expected_token_or_eof(Some(quote), "QQSTRING_START")
          None => ctx.raise_eof_expecting(expecting="QQSTRING_START")
        }
      }
      Some('(') => {
        computed_key = true
        ctx.read_char() |> ignore
        ctx.skip_ws()
        let key_offset = ctx.offset
        let key_expr = ctx.parse_scoped()
        ctx.skip_ws()
        let key_end = filter_trim_trailing_ws_between(
          ctx.input,
          key_offset,
          ctx.offset,
        )
        match ctx.peek_char() {
          Some(')') => ctx.read_char() |> ignore
          Some(_) =>
            ctx.raise_unexpected_at(ctx.offset, expecting="'|' or ',' or ')'")
          None => ctx.raise_eof_expecting(expecting="'|' or ',' or ')'")
        }
        let key_span = filter_utf8_byte_len_between(
          ctx.input,
          key_offset,
          key_end,
        )
        match filter_constant_value(key_expr) {
          Some(value) =>
            match value {
              String(name) =>
                (Filter::literal(Value::string(name)), None, false)
              _ =>
                match object_key_diagnostic_prefix_from_value(value) {
                  Some(prefix) => {
                    ctx.pending_diagnostics.push(
                      diagnostic_at_offset_with_caret(
                        ctx.input,
                        key_offset,
                        prefix,
                        key_span,
                      ),
                    )
                    (key_expr, None, false)
                  }
                  None => (key_expr, None, false)
                }
            }
          None => (key_expr, None, false)
        }
      }
      Some('$') =>
        match ctx.next_significant_token_at(ctx.offset) {
          Some(token) if token.name == "BINDING" => {
            ctx.offset = token.end
            let name = ctx.input
              .exact_view(start=token.start + 1, end=token.end)
              .to_owned()
            (Filter::literal(Value::string(name)), Some(name), false)
          }
          Some(token) if token.name == "$__loc__" => {
            ctx.offset = token.end
            (Filter::literal(Value::string("__loc__")), Some("__loc__"), true)
          }
          Some(token) => ctx.raise_syntax_error_at(token.start, token.name)
          None => ctx.raise_invalid_eof()
        }
      Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_') =>
        (Filter::literal(Value::string(ctx.parse_identifier())), None, false)
      Some(_) => ctx.raise_unexpected_at(ctx.offset)
      None => ctx.raise_eof_expecting()
    }
    let mut key_filter = key_filter0
    let mut static_key = filter_string_literal_value(key_filter)
    ctx.skip_ws()
    let mut shorthand_dynamic = false
    let value = if ctx.peek_char() is Some(':') {
      if loc_key {
        let colon_offset = ctx.offset
        ctx.error_consumed = true
        let primary = diagnostic_at_offset_with_caret(
          ctx.input,
          colon_offset,
          "syntax error, unexpected ':', expecting '}'",
          1,
        )
        let hint = diagnostic_at_offset_with_caret(
          ctx.input,
          state.current_key_offset,
          "May need parentheses around object key expression",
          filter_utf8_byte_len_between(
            ctx.input,
            state.current_key_offset,
            colon_offset + 1,
          ),
        )
        ctx.raise_diagnostic([primary, hint])
      }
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
        ctx.parse_dict_expr()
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
      if computed_key {
        ctx.raise_unexpected_at(ctx.offset, expecting="':'")
      }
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
