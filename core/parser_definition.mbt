///|
fn find_filter_definition_arity(
  defs : Array[(String, Array[String], Filter)],
  name : String,
  arity : Int32,
) -> (Array[String], Filter)? {
  for i in 0..<defs.length() {
    let idx = defs.length() - 1 - i
    let kv = defs[idx]
    if kv.0 == name && kv.1.length() == arity {
      return Some((kv.1, kv.2))
    }
  }
  None
}

///|
fn lower_filter_with_defs(
  filter : Filter,
  defs : Array[(String, Array[String], Filter)],
) -> Filter {
  match filter {
    Identity
    | Iter
    | IterOpt
    | Recurse
    | Empty
    | Var(_)
    | Builtin("@uri")
    | Builtin("@urid")
    | Builtin("@base64")
    | Builtin("@base64d") =>
      match filter {
        Builtin(name) =>
          match find_filter_definition_arity(defs, name, 0) {
            Some((params, replaced)) =>
              if params.length() == 0 {
                lower_filter_with_defs(replaced, defs)
              } else {
                filter
              }
            None => filter
          }
        _ => filter
      }
    Literal(_)
    | Field(_)
    | FieldOpt(_)
    | Index(_)
    | IndexOpt(_)
    | Slice(_, _)
    | SliceOpt(_, _) => filter
    Scope(local_defs, body) => {
      let lowered_locals = []
      let available = defs.copy()
      for def_ in local_defs {
        let lowered_body = lower_filter_with_defs(def_.2, available)
        let lowered_def = (def_.0, def_.1, lowered_body)
        lowered_locals.push(lowered_def)
        available.push(lowered_def)
      }
      Filter::scope(lowered_locals, body)
    }
    Pipe(left, right) =>
      Filter::pipe(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Comma(left, right) =>
      Filter::comma(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Array(items) => Array(items.map(f => lower_filter_with_defs(f, defs)))
    Object(items) =>
      Object(items.map(kv => (kv.0, lower_filter_with_defs(kv.1, defs))))
    Builtin(name) =>
      match find_filter_definition_arity(defs, name, 0) {
        Some((params, replaced)) =>
          if params.length() == 0 {
            lower_filter_with_defs(replaced, defs)
          } else {
            filter
          }
        None => filter
      }
    Call(name, args) => {
      let lowered_args = args.map(f => lower_filter_with_defs(f, defs))
      if lowered_args.length() == 0 {
        match find_filter_definition_arity(defs, name, 0) {
          Some((params, replaced)) =>
            if params.length() == 0 {
              lower_filter_with_defs(replaced, defs)
            } else {
              Filter::call(name, lowered_args)
            }
          None => Filter::call(name, lowered_args)
        }
      } else {
        Filter::call(name, lowered_args)
      }
    }
    As(value, name, body) =>
      Filter::as_(
        lower_filter_with_defs(value, defs),
        name,
        lower_filter_with_defs(body, defs),
      )
    Label(name, body) => Filter::label(name, lower_filter_with_defs(body, defs))
    Break(_) => filter
    Try(inner) => Filter::try_(lower_filter_with_defs(inner, defs))
    TryCatch(inner, handler) =>
      Filter::try_catch(
        lower_filter_with_defs(inner, defs),
        lower_filter_with_defs(handler, defs),
      )
    Reduce(source, name, init, update) =>
      Filter::reduce(
        lower_filter_with_defs(source, defs),
        name,
        lower_filter_with_defs(init, defs),
        lower_filter_with_defs(update, defs),
      )
    Foreach(source, name, init, update, extract) =>
      Filter::foreach(
        lower_filter_with_defs(source, defs),
        name,
        lower_filter_with_defs(init, defs),
        lower_filter_with_defs(update, defs),
        lower_filter_with_defs(extract, defs),
      )
    Eq(left, right) =>
      Filter::eq(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Neq(left, right) =>
      Filter::neq(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Lt(left, right) =>
      Filter::lt(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Lte(left, right) =>
      Filter::lte(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Gt(left, right) =>
      Filter::gt(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Gte(left, right) =>
      Filter::gte(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    And(left, right) =>
      Filter::and_(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Or(left, right) =>
      Filter::or_(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Not(inner) => Filter::not(lower_filter_with_defs(inner, defs))
    Add(left, right) =>
      Filter::add(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Sub(left, right) =>
      Filter::sub(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Mul(left, right) =>
      Filter::mul(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Div(left, right) =>
      Filter::div(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    Mod(left, right) =>
      Filter::mod_(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
    IfElse(cond, then_branch, else_branch) =>
      Filter::if_else(
        lower_filter_with_defs(cond, defs),
        lower_filter_with_defs(then_branch, defs),
        lower_filter_with_defs(else_branch, defs),
      )
    Fallback(left, right) =>
      Filter::fallback(
        lower_filter_with_defs(left, defs),
        lower_filter_with_defs(right, defs),
      )
  }
}

///|
fn def_param_is_value(param : String) -> Bool {
  param.length() > 0 && param.unsafe_get(0).to_int().unsafe_to_char() == '$'
}

///|
fn def_param_name(param : String) -> String {
  if def_param_is_value(param) {
    param.exact_view(start=1).to_owned()
  } else {
    param
  }
}

///|
fn find_filter_param_arg(
  params : Array[String],
  args : Array[Filter],
  name : String,
) -> Filter? {
  for i in 0..<params.length() {
    if !def_param_is_value(params[i]) && def_param_name(params[i]) == name {
      return Some(args[i])
    }
  }
  None
}

///|
fn lower_filter_param_refs(
  filter : Filter,
  params : Array[String],
  args : Array[Filter],
) -> Filter {
  match filter {
    Scope(local_defs, body) =>
      Filter::scope(
        local_defs.map(def_ => {
          (def_.0, def_.1, lower_filter_param_refs(def_.2, params, args))
        }),
        lower_filter_param_refs(body, params, args),
      )
    Builtin(name) =>
      match find_filter_param_arg(params, args, name) {
        Some(arg) => arg
        None => filter
      }
    Call(name, call_args) => {
      let lowered_args = call_args.map(arg => {
        lower_filter_param_refs(arg, params, args)
      })
      match find_filter_param_arg(params, args, name) {
        Some(arg) if call_args.length() == 0 => arg
        _ => Filter::call(name, lowered_args)
      }
    }
    Pipe(left, right) =>
      Filter::pipe(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Comma(left, right) =>
      Filter::comma(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Array(items) =>
      Array(items.map(item => lower_filter_param_refs(item, params, args)))
    Object(items) =>
      Object(
        items.map(kv => (kv.0, lower_filter_param_refs(kv.1, params, args))),
      )
    As(value, name, body) =>
      Filter::as_(
        lower_filter_param_refs(value, params, args),
        name,
        lower_filter_param_refs(body, params, args),
      )
    Label(name, body) =>
      Filter::label(name, lower_filter_param_refs(body, params, args))
    Break(_) => filter
    Try(inner) => Filter::try_(lower_filter_param_refs(inner, params, args))
    TryCatch(inner, handler) =>
      Filter::try_catch(
        lower_filter_param_refs(inner, params, args),
        lower_filter_param_refs(handler, params, args),
      )
    Reduce(source, name, init, update) =>
      Filter::reduce(
        lower_filter_param_refs(source, params, args),
        name,
        lower_filter_param_refs(init, params, args),
        lower_filter_param_refs(update, params, args),
      )
    Foreach(source, name, init, update, extract) =>
      Filter::foreach(
        lower_filter_param_refs(source, params, args),
        name,
        lower_filter_param_refs(init, params, args),
        lower_filter_param_refs(update, params, args),
        lower_filter_param_refs(extract, params, args),
      )
    Eq(left, right) =>
      Filter::eq(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Neq(left, right) =>
      Filter::neq(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Lt(left, right) =>
      Filter::lt(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Lte(left, right) =>
      Filter::lte(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Gt(left, right) =>
      Filter::gt(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Gte(left, right) =>
      Filter::gte(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    And(left, right) =>
      Filter::and_(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Or(left, right) =>
      Filter::or_(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Not(inner) => Filter::not(lower_filter_param_refs(inner, params, args))
    Add(left, right) =>
      Filter::add(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Sub(left, right) =>
      Filter::sub(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Mul(left, right) =>
      Filter::mul(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Div(left, right) =>
      Filter::div(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    Mod(left, right) =>
      Filter::mod_(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    IfElse(cond, then_branch, else_branch) =>
      Filter::if_else(
        lower_filter_param_refs(cond, params, args),
        lower_filter_param_refs(then_branch, params, args),
        lower_filter_param_refs(else_branch, params, args),
      )
    Fallback(left, right) =>
      Filter::fallback(
        lower_filter_param_refs(left, params, args),
        lower_filter_param_refs(right, params, args),
      )
    _ => filter
  }
}

///|
fn lower_filter_def_call(
  body : Filter,
  params : Array[String],
  args : Array[Filter],
  captured_env : Map[String, Value],
) -> Filter {
  let mut out = lower_filter_param_refs(body, params, args)
  let value_param_names = []
  for param in params {
    if def_param_is_value(param) {
      value_param_names.push(def_param_name(param))
    }
  }
  for binding in captured_env {
    let name = binding.0
    if !name.has_prefix("__jqx_as_") && !value_param_names.contains(name) {
      out = Filter::as_(Filter::literal(binding.1), name, out)
    }
  }
  for i in 0..<params.length() {
    let idx = params.length() - 1 - i
    let param = params[idx]
    if def_param_is_value(param) {
      out = Filter::as_(args[idx], def_param_name(param), out)
    }
  }
  out
}

///|
fn lower_definition_sequence(
  defs : Array[(String, Array[String], Filter)],
) -> Array[(String, Array[String], Filter)] {
  let lowered = []
  for kv in defs {
    let body = lower_filter_with_defs(kv.2, lowered)
    lowered.push((kv.0, kv.1, body))
  }
  lowered
}

///|
fn FilterCursor::read_until_top_level_semicolon(ctx : FilterCursor) -> Int32? {
  ctx.skip_ws()
  let start = ctx.offset
  let mut paren_depth = 0
  let mut bracket_depth = 0
  let mut brace_depth = 0
  let mut nested_def_depth = 0
  let mut in_string = false
  let mut escaped = false

  fn char_at_offset(offset : Int32) -> Char? {
    if offset < ctx.end_offset {
      Some(ctx.input.unsafe_get(offset).to_int().unsafe_to_char())
    } else {
      None
    }
  }

  fn is_def_keyword_start(offset : Int32) -> Bool {
    if offset + 2 >= ctx.end_offset {
      return false
    }
    match
      (
        char_at_offset(offset),
        char_at_offset(offset + 1),
        char_at_offset(offset + 2),
      ) {
      (Some('d'), Some('e'), Some('f')) => ()
      _ => return false
    }
    let prev_is_ident = if offset > start {
      match char_at_offset(offset - 1) {
        Some(prev) => is_ident_continue(prev)
        None => false
      }
    } else {
      false
    }
    if prev_is_ident {
      return false
    }
    let next_is_ident = match char_at_offset(offset + 3) {
      Some(next) => is_ident_continue(next)
      None => false
    }
    !next_is_ident
  }

  while ctx.offset < ctx.end_offset {
    match ctx.read_char() {
      Some(c) =>
        if in_string {
          if escaped {
            escaped = false
          } else if c == '\\' {
            escaped = true
          } else if c == '"' {
            in_string = false
          }
          continue
        } else {
          match c {
            '"' => in_string = true
            '(' => paren_depth += 1
            ')' => if paren_depth > 0 { paren_depth -= 1 }
            '[' => bracket_depth += 1
            ']' => if bracket_depth > 0 { bracket_depth -= 1 }
            '{' => brace_depth += 1
            '}' => if brace_depth > 0 { brace_depth -= 1 }
            'd' =>
              if paren_depth == 0 && bracket_depth == 0 && brace_depth == 0 {
                let keyword_start = ctx.offset - 1
                if is_def_keyword_start(keyword_start) {
                  ctx.read_char() |> ignore
                  ctx.read_char() |> ignore
                  nested_def_depth += 1
                }
              }
            ';' =>
              if paren_depth == 0 && bracket_depth == 0 && brace_depth == 0 {
                if nested_def_depth > 0 {
                  nested_def_depth -= 1
                } else {
                  let end = ctx.offset - 1
                  return Some(end)
                }
              }
            _ => ()
          }
          continue
        }
      None => return None
    }
  }
  None
}

///|
fn FilterCursor::parse_definition_prefix(
  ctx : FilterCursor,
) -> Array[(String, Array[String], Filter)] raise FilterError {
  fn parse_params() -> Array[String] raise FilterError {
    ctx.skip_ws()
    if ctx.peek_char() is Some('(') {
      ctx.read_char() |> ignore
      ctx.skip_ws()
      if ctx.peek_char() is Some(')') {
        ctx.read_char() |> ignore
        return []
      }
      let params = []
      let mut closed = false
      while !closed {
        ctx.skip_ws()
        let (name, is_value_param) = if ctx.peek_char() is Some('$') {
          ctx.read_char() |> ignore
          (ctx.parse_identifier(), true)
        } else {
          (ctx.parse_identifier(), false)
        }
        if is_value_param {
          params.push("$" + name)
        } else {
          params.push(name)
        }
        ctx.skip_ws()
        match ctx.peek_char() {
          Some(';') => ctx.read_char() |> ignore
          Some(')') => {
            ctx.read_char() |> ignore
            closed = true
          }
          Some(_) => ctx.invalid_char()
          None => raise InvalidEof(filter_eof_position(ctx.input))
        }
      }
      params
    } else {
      []
    }
  }

  let defs = []
  ctx.skip_ws()
  while ctx.try_keyword("def") {
    let name = ctx.parse_identifier()
    let params = parse_params()
    ctx.expect_char(':')
    ctx.skip_ws()
    let body_start = ctx.offset
    let body_end_opt = ctx.read_until_top_level_semicolon()
    let body_end = match body_end_opt {
      Some(end) => end
      None => ctx.end_offset
    }
    let probe = FilterCursor::make_with_range(
      ctx.input,
      ctx.compile_context,
      body_start,
      if body_end_opt is Some(_) {
        body_end + 1
      } else {
        ctx.end_offset
      },
    )
    let body_result : Result[Filter, FilterError] = try
      probe.parse_scoped()
    catch {
      err => Err(err)
    } noraise {
      value => Ok(value)
    }
    let body_filter = match body_result {
      Ok(value) => value
      Err(InvalidChar(pos, ch)) if ch == ';' =>
        probe.raise_syntax_error_at(
          filter_position_to_offset(probe.input, pos),
          "';'",
        )
      Err(other) => raise other
    }
    probe.skip_ws()
    match body_end_opt {
      Some(end) => {
        if probe.offset < end {
          probe.raise_unexpected_at(probe.offset, expecting="'|' or ',' or ';'")
        }
        if probe.offset > end {
          probe.raise_syntax_error_at(end, "';'")
        }
        ctx.offset = end + 1
      }
      None => {
        if probe.offset < probe.end_offset {
          probe.raise_unexpected_at(probe.offset, expecting="'|' or ',' or ';'")
        }
        ctx.raise_eof_expecting(expecting="'|' or ',' or ';'")
      }
    }
    defs.push((name, params, body_filter))
    ctx.skip_ws()
  }
  defs
}

///|
fn append_defs(
  out : Array[(String, Array[String], Filter)],
  defs : Array[(String, Array[String], Filter)],
) -> Unit {
  for def_ in defs {
    out.push(def_)
  }
}
