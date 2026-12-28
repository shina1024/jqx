///|
/// Minimal jq filter parser (dot/field/index/iter, pipe, comma)
///
/// This intentionally supports a small core and can be extended later.

///|

///|
#derive(Eq, Debug)
pub suberror FilterError {
  InvalidChar(Position, Char)
  InvalidEof(Position)
  InvalidNumber(Position, String)
  Diagnostics(Array[Diagnostic])
}

///|
pub impl Show for FilterError with fn output(self, logger) {
  match self {
    InvalidChar({ line, column, }, _) =>
      logger
      ..write_string(
        "syntax error, unexpected INVALID_CHARACTER at <top-level>, line ",
      )
      ..write_object(line)
      ..write_string(", column ")
      ..write_object(column)
      .write_string(":")
    InvalidEof({ line, column, }) =>
      logger
      ..write_string(
        "syntax error, unexpected end of file at <top-level>, line ",
      )
      ..write_object(line)
      ..write_string(", column ")
      ..write_object(column)
      .write_string(":")
    InvalidNumber({ line, column, }, s) =>
      logger
      ..write_string("Invalid number ")
      ..write_string(s)
      ..write_string(" at line ")
      ..write_object(line)
      ..write_string(", column ")
      .write_object(column)
    Diagnostics(lines) =>
      for i in 0..<lines.length() {
        if i > 0 {
          logger.write_char('\n')
        }
        logger.write_string(lines[i].text())
      }
  }
}

///|

///|
fn parse_filter_ast_with_compile_context(
  input : StringView,
  compile_context : CompileContext,
) -> Filter raise FilterError {
  let ctx = FilterCursor::make_with_compile_context(input, compile_context)
  let filter = ctx.parse_top_level()
  ctx.skip_ws()
  if ctx.offset >= ctx.end_offset {
    if ctx.pending_diagnostics.length() > 0 {
      raise Diagnostics(ctx.pending_diagnostics)
    }
    filter
  } else {
    match ctx.next_significant_token_at(ctx.offset) {
      Some(token) =>
        ctx.raise_syntax_error_at(
          token.start,
          token.name,
          expecting="end of file",
        )
      None =>
        ctx.raise_syntax_error_at(
          ctx.offset,
          "end of file",
          expecting="end of file",
        )
    }
  }
}

///|
fn is_blank_filter_input(input : StringView) -> Bool {
  let len = input.length()
  let mut i = 0
  while i < len {
    match input.unsafe_get(i).to_int().unsafe_to_char() {
      ' ' | '\t' | '\r' | '\n' => i += 1
      '#' => {
        i += 1
        while i < len && input.unsafe_get(i).to_int().unsafe_to_char() != '\n' {
          i += 1
        }
      }
      _ => return false
    }
  }
  true
}

///|
fn parse_filter_ast(
  input : StringView,
  host~ : CompileHost = CompileHost::default(),
) -> Filter raise FilterError {
  parse_filter_ast_with_compile_context(input, default_compile_context(host~))
}

///|
pub fn compile(input : StringView) -> CompiledFilter raise FilterError {
  compile_with_host(input, CompileHost::default())
}

///|
/// Compiles a filter with a compile host. Hosts use this to supply module
/// sources without relying on the process filesystem.
pub fn compile_with_host(
  input : StringView,
  host : CompileHost,
) -> CompiledFilter raise FilterError {
  if is_blank_filter_input(input) {
    raise Diagnostics([
      diagnostic_raw("Top-level program not given (try \".\")"),
    ])
  }
  let filter = parse_filter_ast(input, host~)
  validate_filter_compile_diagnostics(filter, input)
  CompiledFilter::make(filter)
}

///|
/// Compiles a filter with initial `$name` bindings visible to the diagnostic
/// pass. Hosts use this for `--arg`, `--argjson`, `--slurpfile`, and
/// `--rawfile` bindings.
pub fn compile_with_initial_vars(
  input : StringView,
  vars : Array[String],
) -> CompiledFilter raise FilterError {
  compile_with_initial_vars_and_host(input, vars, CompileHost::default())
}

///|
/// Compiles a filter with initial `$name` bindings and a compile host.
pub fn compile_with_initial_vars_and_host(
  input : StringView,
  vars : Array[String],
  host : CompileHost,
) -> CompiledFilter raise FilterError {
  if is_blank_filter_input(input) {
    raise Diagnostics([
      diagnostic_raw("Top-level program not given (try \".\")"),
    ])
  }
  let filter = parse_filter_ast(input, host~)
  validate_filter_compile_diagnostics_with_vars(filter, input, vars)
  CompiledFilter::make(filter)
}
