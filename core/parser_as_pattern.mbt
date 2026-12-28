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
fn FilterCursor::try_recover_as_object_pattern_entry(
  ctx : FilterCursor,
  start_offset : Int32,
) -> Int32? {
  let mut search = start_offset
  while true {
    let token = match ctx.next_significant_token_at(search) {
      Some(token) => token
      None => return None
    }
    if token.name == "':'" {
      let probe = FilterCursor::make_with_range(
        ctx.input,
        ctx.compile_context,
        token.end,
        ctx.end_offset,
      )
      let result : Result[AsPattern, FilterError] = try
        probe.parse_as_pattern()
      catch {
        _ => Err(Diagnostics([]))
      } noraise {
        value => Ok(value)
      }
      match result {
        Ok(_) =>
          if probe.pending_diagnostics.length() == 0 {
            return Some(probe.offset)
          }
        Err(_) => ()
      }
    }
    search = token.end
  }
  None
}

///|
fn FilterCursor::parse_as_pattern(
  ctx : FilterCursor,
) -> AsPattern raise FilterError {
  fn recover_after_key_error(
    primary : Diagnostic,
    key_start : Int32,
    search_start : Int32,
  ) -> Bool raise FilterError {
    match ctx.try_recover_as_object_pattern_entry(search_start) {
      Some(end_offset) => {
        let hint = diagnostic_at_offset_with_caret(
          ctx.input,
          key_start,
          "May need parentheses around object key expression",
          filter_utf8_byte_len_between(ctx.input, key_start, end_offset),
        )
        ctx.pending_diagnostics.push(primary)
        ctx.pending_diagnostics.push(hint)
        ctx.offset = end_offset
        true
      }
      None => ctx.raise_diagnostic([primary])
    }
  }

  fn expect_pattern_colon(key_start : Int32) -> Bool raise FilterError {
    ctx.skip_ws()
    match ctx.next_significant_token_at(ctx.offset) {
      Some(token) if token.name == "':'" => {
        ctx.offset = token.end
        false
      }
      Some(token) => {
        let primary = diagnostic_at_jq_token(
          ctx.input,
          token,
          "syntax error, unexpected " + token.name + ", expecting ':'",
        )
        recover_after_key_error(primary, key_start, token.start)
      }
      None => ctx.raise_eof_expecting(expecting="':'")
    }
  }

  ctx.skip_ws()
  match ctx.next_significant_token_at(ctx.offset) {
    None => ctx.raise_eof_expecting(expecting="BINDING or '[' or '{'")
    Some(token) if token.name == "BINDING" => {
      ctx.offset = token.end
      Var(ctx.input.exact_view(start=token.start + 1, end=token.end).to_owned())
    }
    Some(token) if token.name == "'['" => {
      ctx.offset = token.end
      ctx.skip_ws()
      match ctx.next_significant_token_at(ctx.offset) {
        None => ctx.raise_eof_expecting(expecting="BINDING or '[' or '{'")
        Some(tok) if tok.name == "']'" =>
          ctx.raise_expected_token_or_eof(Some(tok), "BINDING or '[' or '{'")
        _ => ()
      }
      let items = []
      let mut closed = false
      while !closed {
        items.push(ctx.parse_as_pattern())
        ctx.skip_ws()
        match ctx.next_significant_token_at(ctx.offset) {
          Some(tok) if tok.name == "','" => ctx.offset = tok.end
          Some(tok) if tok.name == "']'" => {
            ctx.offset = tok.end
            closed = true
          }
          Some(tok) => ctx.raise_expected_token_or_eof(Some(tok), "',' or ']'")
          None => ctx.raise_eof_expecting(expecting="',' or ']'")
        }
      }
      Array(items)
    }
    Some(token) if token.name == "'{'" => {
      ctx.offset = token.end
      let entries = []
      let mut closed = false
      let mut first_entry_start = -1
      let mut recovered_any = false
      while !closed {
        ctx.skip_ws()
        let entry_token = ctx.next_significant_token_at(ctx.offset)
        if first_entry_start < 0 {
          match entry_token {
            Some(tok) => first_entry_start = tok.start
            None => ()
          }
        }
        let mut key = Filter::identity()
        let bindings = []
        let mut entry_recovered = false
        match entry_token {
          None => ctx.raise_eof_expecting()
          Some(tok) if tok.name == "'}'" =>
            ctx.raise_syntax_error_at(tok.start, tok.name)
          Some(tok) if tok.name == "BINDING" => {
            ctx.offset = tok.end
            let name = ctx.input
              .exact_view(start=tok.start + 1, end=tok.end)
              .to_owned()
            key = Filter::literal(Value::string(name))
            bindings.push(AsPattern::Var(name))
            ctx.skip_ws()
            match ctx.next_significant_token_at(ctx.offset) {
              Some(next) if next.name == "':'" => {
                ctx.offset = next.end
                bindings.push(ctx.parse_as_pattern())
              }
              _ => ()
            }
          }
          Some(tok) if tok.name == "QQSTRING_START" => {
            key = ctx.parse_string_expr()
            if expect_pattern_colon(tok.start) {
              recovered_any = true
              entry_recovered = true
            } else {
              bindings.push(ctx.parse_as_pattern())
            }
          }
          Some(tok) if tok.name == "FORMAT" => {
            let format_name = ctx.input
              .exact_view(start=tok.start, end=tok.end)
              .to_owned()
            ctx.offset = tok.end
            ctx.skip_ws()
            let mut quote_ok = false
            match ctx.next_significant_token_at(ctx.offset) {
              Some(quote) if quote.name == "QQSTRING_START" => {
                ctx.offset = quote.start
                key = ctx.parse_format_string_expr(format_name)
                quote_ok = true
              }
              Some(quote) => {
                let primary = diagnostic_at_jq_token(
                  ctx.input,
                  quote,
                  "syntax error, unexpected " +
                  quote.name +
                  ", expecting QQSTRING_START",
                )
                if recover_after_key_error(primary, tok.start, quote.start) {
                  recovered_any = true
                  entry_recovered = true
                }
              }
              None => ctx.raise_eof_expecting(expecting="QQSTRING_START")
            }
            if quote_ok {
              if expect_pattern_colon(tok.start) {
                recovered_any = true
                entry_recovered = true
              } else {
                bindings.push(ctx.parse_as_pattern())
              }
            }
          }
          Some(tok) if tok.name == "'('" => {
            ctx.offset = tok.end
            ctx.skip_ws()
            let key_offset = ctx.offset
            let key_expr = ctx.parse_comma()
            ctx.skip_ws()
            let key_end = filter_trim_trailing_ws_between(
              ctx.input,
              key_offset,
              ctx.offset,
            )
            ctx.expect_char(')')
            let key_span = filter_utf8_byte_len_between(
              ctx.input,
              key_offset,
              key_end,
            )
            match filter_constant_value(key_expr) {
              Some(value) =>
                match value {
                  String(name) => key = Filter::literal(Value::string(name))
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
                        key = key_expr
                      }
                      None => key = key_expr
                    }
                }
              None => key = key_expr
            }
            if expect_pattern_colon(tok.start) {
              recovered_any = true
              entry_recovered = true
            } else {
              bindings.push(ctx.parse_as_pattern())
            }
          }
          Some(tok) if tok.name == "IDENT" || jq_token_is_keyword(tok.name) => {
            ctx.offset = tok.end
            let name = ctx.input
              .exact_view(start=tok.start, end=tok.end)
              .to_owned()
            key = Filter::literal(Value::string(name))
            if expect_pattern_colon(tok.start) {
              recovered_any = true
              entry_recovered = true
            } else {
              bindings.push(ctx.parse_as_pattern())
            }
          }
          Some(tok) => {
            let primary = diagnostic_at_jq_token(
              ctx.input,
              tok,
              "syntax error, unexpected " + tok.name,
            )
            match ctx.try_recover_as_object_pattern_entry(tok.start) {
              Some(end_offset) => {
                let hint = diagnostic_at_offset_with_caret(
                  ctx.input,
                  tok.start,
                  "May need parentheses around object key expression",
                  filter_utf8_byte_len_between(ctx.input, tok.start, end_offset),
                )
                ctx.pending_diagnostics.push(primary)
                ctx.pending_diagnostics.push(hint)
                ctx.offset = end_offset
                recovered_any = true
                entry_recovered = true
              }
              None => ctx.raise_diagnostic([primary])
            }
          }
        }
        if !entry_recovered {
          recovered_any = false
        }
        entries.push({ key, bindings, })
        let mut separator_handled = false
        while !separator_handled {
          ctx.skip_ws()
          match ctx.next_significant_token_at(ctx.offset) {
            Some(tok) if tok.name == "','" => {
              ctx.offset = tok.end
              separator_handled = true
            }
            Some(tok) if tok.name == "'}'" => {
              ctx.offset = tok.end
              closed = true
              separator_handled = true
            }
            Some(tok) => {
              let primary = diagnostic_at_jq_token(
                ctx.input,
                tok,
                "syntax error, unexpected " +
                tok.name +
                ", expecting ',' or '}'",
              )
              match ctx.try_recover_as_object_pattern_entry(tok.start) {
                Some(end_offset) => {
                  let hint_start = if first_entry_start >= 0 {
                    first_entry_start
                  } else {
                    tok.start
                  }
                  let hint = diagnostic_at_offset_with_caret(
                    ctx.input,
                    hint_start,
                    "May need parentheses around object key expression",
                    filter_utf8_byte_len_between(
                      ctx.input,
                      hint_start,
                      end_offset,
                    ),
                  )
                  if !recovered_any {
                    ctx.pending_diagnostics.push(primary)
                    recovered_any = true
                  }
                  ctx.pending_diagnostics.push(hint)
                  ctx.offset = end_offset
                }
                None =>
                  if recovered_any {
                    raise Diagnostics(ctx.pending_diagnostics.copy())
                  } else {
                    ctx.raise_diagnostic([primary])
                  }
              }
            }
            None => ctx.raise_eof_expecting(expecting="',' or '}'")
          }
        }
      }
      Object(entries)
    }
    Some(token) =>
      ctx.raise_expected_token_or_eof(Some(token), "BINDING or '[' or '{'")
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
