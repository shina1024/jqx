///|
fn append_as_pattern_var_once(vars : Array[String], name : String) -> Unit {
  if !vars.contains(name) {
    vars.push(name)
  }
}

///|
fn collect_as_pattern_vars(pattern : AsPattern, vars : Array[String]) -> Unit {
  match pattern {
    Var(name) => append_as_pattern_var_once(vars, name)
    Array(items) =>
      for item in items {
        collect_as_pattern_vars(item, vars)
      }
    Object(entries) =>
      for entry in entries {
        for binding in entry.bindings {
          collect_as_pattern_vars(binding, vars)
        }
      }
  }
}

///|
fn lower_with_null_defaults_for_patterns(
  body : Filter,
  patterns : Array[AsPattern],
) -> Filter {
  let vars = []
  for pattern in patterns {
    collect_as_pattern_vars(pattern, vars)
  }
  let mut out = body
  for i in 0..<vars.length() {
    let idx = vars.length() - 1 - i
    out = Filter::as_(Filter::literal(Value::null()), vars[idx], out)
  }
  out
}

///|
fn FilterCursor::lower_as_alternatives(
  ctx : FilterCursor,
  source : Filter,
  patterns : Array[AsPattern],
  body : Filter,
) -> Filter {
  let input_tmp = ctx.fresh_as_tmp()
  let input_var = Filter::var_(input_tmp)
  let source_tmp = ctx.fresh_as_tmp()
  let source_var = Filter::var_(source_tmp)
  let mut branch = ctx.lower_as_pattern_with_source(
    source_var,
    patterns[patterns.length() - 1],
    body,
  )
  for i in 0..<(patterns.length() - 1) {
    let idx = patterns.length() - 2 - i
    let candidate = ctx.lower_as_pattern_with_source(
      source_var,
      patterns[idx],
      body,
    )
    branch = Filter::try_catch_no_break(
      candidate,
      Filter::pipe(input_var, branch),
    )
  }
  branch = lower_with_null_defaults_for_patterns(branch, patterns)
  Filter::as_(
    Filter::identity(),
    input_tmp,
    Filter::as_(source, source_tmp, branch),
  )
}

///|
fn as_pattern_key_access(base : Filter, key : Filter) -> Filter {
  Filter::pipe(base, Filter::call("getpath", [Array([key])]))
}

///|
fn FilterCursor::parse_as_pattern(
  ctx : FilterCursor,
) -> AsPattern raise FilterError {
  ctx.skip_ws()
  match ctx.peek_char() {
    Some('$') => {
      ctx.read_char() |> ignore
      Var(ctx.parse_identifier())
    }
    Some('[') => {
      ctx.expect_char('[')
      ctx.skip_ws()
      if ctx.peek_char() is Some(']') {
        ctx.raise_syntax_error_at(
          ctx.offset,
          "']'",
          expecting="BINDING or '[' or '{'",
        )
      } else {
        let items = []
        let mut closed = false
        while !closed {
          items.push(ctx.parse_as_pattern())
          ctx.skip_ws()
          match ctx.peek_char() {
            Some(',') => ctx.read_char() |> ignore
            Some(']') => {
              ctx.read_char() |> ignore
              closed = true
            }
            Some(_) => ctx.invalid_char()
            None => raise InvalidEof(filter_eof_position(ctx.input))
          }
        }
        Array(items)
      }
    }
    Some('{') => {
      ctx.expect_char('{')
      ctx.skip_ws()
      if ctx.peek_char() is Some('}') {
        ctx.raise_syntax_error_at(ctx.offset, "'}'")
      } else {
        let entries = []
        let mut closed = false
        while !closed {
          ctx.skip_ws()
          let mut key = Filter::identity()
          let bindings = []
          match ctx.peek_char() {
            Some('$') => {
              ctx.read_char() |> ignore
              let name = ctx.parse_identifier()
              key = Filter::literal(Value::string(name))
              bindings.push(AsPattern::Var(name))
              ctx.skip_ws()
              if ctx.peek_char() is Some(':') {
                ctx.read_char() |> ignore
                bindings.push(ctx.parse_as_pattern())
              }
            }
            Some('\"') => {
              let name = ctx.parse_string_literal()
              key = Filter::literal(Value::string(name))
              ctx.skip_ws()
              ctx.expect_char(':')
              bindings.push(ctx.parse_as_pattern())
            }
            Some('(') => {
              ctx.read_char() |> ignore
              ctx.skip_ws()
              let key_offset = ctx.offset
              let key_expr = ctx.parse_comma()
              ctx.skip_ws()
              ctx.expect_char(')')
              let key_diag = object_key_diagnostic_prefix_from_filter(key_expr)
              key = key_expr
              match key_diag {
                Some(prefix) => ctx.raise_diagnostic_at(key_offset, prefix)
                None => ()
              }
              ctx.skip_ws()
              ctx.expect_char(':')
              bindings.push(ctx.parse_as_pattern())
            }
            Some(c) if c is ('a'..<='z' | 'A'..<='Z' | '_') => {
              let name = ctx.parse_identifier()
              key = Filter::literal(Value::string(name))
              ctx.skip_ws()
              if ctx.peek_char() is Some(':') {
                ctx.read_char() |> ignore
                bindings.push(ctx.parse_as_pattern())
              } else {
                bindings.push(Var(name))
              }
            }
            Some(_) => ctx.invalid_char()
            None => raise InvalidEof(filter_eof_position(ctx.input))
          }
          entries.push({ key, bindings, })
          ctx.skip_ws()
          match ctx.peek_char() {
            Some(',') => ctx.read_char() |> ignore
            Some('}') => {
              ctx.read_char() |> ignore
              closed = true
            }
            Some(_) => ctx.invalid_char()
            None => raise InvalidEof(filter_eof_position(ctx.input))
          }
        }
        Object(entries)
      }
    }
    _ => ctx.invalid_char()
  }
}

///|
fn FilterCursor::lower_as_pattern_on_bound(
  ctx : FilterCursor,
  bound : Filter,
  pattern : AsPattern,
  body : Filter,
) -> Filter {
  match pattern {
    Var(name) => Filter::as_(bound, name, body)
    Array(items) => {
      let mut out = body
      for i in 0..<items.length() {
        let idx = items.length() - 1 - i
        let value_filter = Filter::pipe(bound, Filter::index(idx))
        out = ctx.lower_as_pattern_with_source(value_filter, items[idx], out)
      }
      out
    }
    Object(entries) => {
      let mut out = body
      for i in 0..<entries.length() {
        let idx = entries.length() - 1 - i
        let entry = entries[idx]
        let value_filter = as_pattern_key_access(bound, entry.key)
        for j in 0..<entry.bindings.length() {
          let bidx = entry.bindings.length() - 1 - j
          out = ctx.lower_as_pattern_with_source(
            value_filter,
            entry.bindings[bidx],
            out,
          )
        }
      }
      out
    }
  }
}

///|
fn FilterCursor::lower_as_pattern_with_source(
  ctx : FilterCursor,
  value_filter : Filter,
  pattern : AsPattern,
  body : Filter,
) -> Filter {
  match pattern {
    Var(name) => Filter::as_(value_filter, name, body)
    _ => {
      let tmp = ctx.fresh_as_tmp()
      let tmp_var = Filter::var_(tmp)
      Filter::as_(
        value_filter,
        tmp,
        ctx.lower_as_pattern_on_bound(tmp_var, pattern, body),
      )
    }
  }
}
