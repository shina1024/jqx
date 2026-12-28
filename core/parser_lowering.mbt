///|
fn FilterCursor::fresh_as_tmp(ctx : FilterCursor) -> String {
  let n = ctx.gensym
  ctx.gensym += 1
  "__jqx_as_" + n.to_string()
}

///|
fn object_key_diagnostic_prefix_from_filter(filter : Filter) -> String? {
  match filter {
    Literal(Number(n, repr)) =>
      Some(
        "Cannot use number (" +
        Value::number(n, repr?).to_json_string() +
        ") as object key",
      )
    Literal(JTrue) => Some("Cannot use boolean (true) as object key")
    Literal(JFalse) => Some("Cannot use boolean (false) as object key")
    Literal(JNull) => Some("Cannot use null (null) as object key")
    _ => None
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
