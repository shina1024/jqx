///|
fn FilterCursor::fresh_as_tmp(ctx : FilterCursor) -> String {
  let n = ctx.gensym
  ctx.gensym += 1
  "__jqx_as_" + n.to_string()
}

///|
priv enum ConstEvalBlock {
  ConstNoop
  ConstValue(Value)
  ConstInvalid
}

///|
fn const_value_is_negative_number_literal(value : Value) -> Bool {
  match value {
    Number(n, _) => n < 0.0 || (n == 0.0 && 1.0 / n < 0.0)
    _ => false
  }
}

///|
fn const_eval_binop(
  op : String,
  left : Filter,
  right : Filter,
) -> ConstEvalBlock {
  match (const_eval_block(left), const_eval_block(right)) {
    (ConstValue(a), ConstValue(b)) => {
      let runtime = RuntimeContext::with_host(RuntimeHost::default())
      let result : Value? = try {
        if op == "+" {
          json_add_pair(a, b)
        } else {
          json_arith_pair(runtime, op, a, b)
        }
      } catch {
        _ => None
      } noraise {
        value => Some(value)
      }
      match result {
        Some(value) => ConstValue(value)
        None => ConstInvalid
      }
    }
    _ => ConstInvalid
  }
}

///|
fn const_eval_compare(
  op : String,
  left : Filter,
  right : Filter,
) -> ConstEvalBlock {
  match (const_eval_block(left), const_eval_block(right)) {
    (ConstValue(a), ConstValue(b)) => {
      let result : Value? = try {
        match op {
          "==" => Value::boolean(json_equal_checked(a, b))
          "!=" => Value::boolean(!json_equal_checked(a, b))
          _ => json_compare_pair(op, a, b, MAX_VALUE_DEPTH)
        }
      } catch {
        _ => None
      } noraise {
        value => Some(value)
      }
      match result {
        Some(value) => ConstValue(value)
        None => ConstInvalid
      }
    }
    _ => ConstInvalid
  }
}

///|
fn const_eval_stream(filter : Filter) -> Array[Value]? {
  match filter {
    Pipe(left, right) =>
      match (left, right) {
        (Identity, _) => const_eval_stream(right)
        (_, Identity) => const_eval_stream(left)
        _ => None
      }
    Comma(left, right) =>
      match (const_eval_stream(left), const_eval_block(right)) {
        (Some(left_values), ConstValue(value)) => {
          let out = left_values.copy()
          out.push(value)
          Some(out)
        }
        _ => None
      }
    _ =>
      match const_eval_block(filter) {
        ConstValue(value) => Some([value])
        _ => None
      }
  }
}

///|
fn const_eval_block(filter : Filter) -> ConstEvalBlock {
  match filter {
    Identity => ConstNoop
    Literal(value) =>
      if const_value_is_negative_number_literal(value) {
        ConstInvalid
      } else {
        ConstValue(value)
      }
    Pipe(left, right) => {
      let left_value = const_eval_block(left)
      let right_value = const_eval_block(right)
      match (left_value, right_value) {
        (ConstNoop, other) => other
        (other, ConstNoop) => other
        _ => ConstInvalid
      }
    }
    Add(left, right) => const_eval_binop("+", left, right)
    Sub(left, right) => const_eval_binop("-", left, right)
    Mul(left, right) => const_eval_binop("*", left, right)
    Div(left, right) => const_eval_binop("/", left, right)
    Mod(left, right) => const_eval_binop("%", left, right)
    Eq(left, right) => const_eval_compare("==", left, right)
    Neq(left, right) => const_eval_compare("!=", left, right)
    Lt(left, right) => const_eval_compare("<", left, right)
    Lte(left, right) => const_eval_compare("<=", left, right)
    Gt(left, right) => const_eval_compare(">", left, right)
    Gte(left, right) => const_eval_compare(">=", left, right)
    Array(items) =>
      if items.length() == 0 {
        ConstValue(Value::array([]))
      } else if items.length() == 1 {
        match const_eval_stream(items[0]) {
          Some(values) => ConstValue(Value::array(values))
          None => ConstInvalid
        }
      } else {
        ConstInvalid
      }
    Object(items) => {
      let builder = JsonObjectBuilder::new()
      for kv in items {
        match const_eval_block(kv.1) {
          ConstValue(value) => builder.set(kv.0, value)
          _ => return ConstInvalid
        }
      }
      ConstValue(builder.build_value())
    }
    _ => ConstInvalid
  }
}

///|
fn filter_constant_value(filter : Filter) -> Value? {
  match const_eval_block(filter) {
    ConstValue(value) => Some(value)
    _ => None
  }
}

///|
fn object_key_diagnostic_prefix_from_value(value : Value) -> String? {
  match value {
    String(_) => None
    _ =>
      Some(
        "Cannot use " +
        json_type_with_value_dump_trunc(value) +
        " as object key",
      )
  }
}

///|
fn FilterCursor::parse_scoped(
  ctx : FilterCursor,
  allow_as~ : Bool = true,
) -> Filter raise FilterError {
  ignore(ctx.parse_optional_module_declaration())
  let prefix = ctx.parse_module_prefix()
  match prefix.missing_module {
    Some(module_name) =>
      raise Diagnostics([diagnostic_raw("module not found: " + module_name)])
    None => ()
  }
  let all_defs = prefix.defs.copy()
  append_defs(all_defs, ctx.parse_definition_prefix())
  let raw_filter = ctx.parse_comma(allow_as~)
  let filter = if all_defs.length() == 0 {
    raw_filter
  } else {
    Filter::scope(all_defs, raw_filter)
  }
  wrap_data_bindings_in_filter(filter, prefix.data_bindings)
}

///|
fn FilterCursor::parse_top_level(
  ctx : FilterCursor,
) -> Filter raise FilterError {
  ignore(ctx.parse_optional_module_declaration())
  let prefix = ctx.parse_module_prefix()
  match prefix.missing_module {
    Some(module_name) =>
      raise Diagnostics([diagnostic_raw("module not found: " + module_name)])
    None => ()
  }
  let explicit_defs = prefix.defs.copy()
  append_defs(explicit_defs, ctx.parse_definition_prefix())
  ctx.skip_ws()
  match ctx.next_significant_token_at(ctx.offset) {
    None =>
      raise Diagnostics([
        diagnostic_raw("Top-level program not given (try \".\")"),
      ])
    Some(token) =>
      if !jq_token_can_start_query(token.name) {
        ctx.raise_syntax_error_at(
          token.start,
          token.name,
          expecting="end of file",
        )
      }
  }
  let raw_filter = ctx.parse_comma()
  let all_defs = ctx.load_implicit_home_module()
  append_defs(all_defs, explicit_defs)
  let filter = if all_defs.length() == 0 {
    raw_filter
  } else {
    Filter::scope(all_defs, raw_filter)
  }
  wrap_data_bindings_in_filter(filter, prefix.data_bindings)
}
