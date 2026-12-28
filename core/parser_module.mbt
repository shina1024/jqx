///|
priv struct ModuleSourceState {
  mut sources : Map[String, String]
}

///|
priv struct ModuleSearchPathState {
  mut search_paths : Array[String]
}

///|
/// Module source resolved by a compile host.
pub struct ModuleSource {
  source : String
  directory : String?
  path : String?
}

///|
pub fn ModuleSource::new(
  source~ : String,
  directory? : String,
  path? : String,
) -> ModuleSource {
  { source, directory, path, }
}

///|
/// Host callback that resolves `import` / `include` module names against the
/// search directories. The default host does not read the filesystem.
pub struct CompileHost {
  module_loader : ((String, Array[String]) -> ModuleSource?)?
  data_loader : ((String, Array[String]) -> ModuleSource?)?
  home_dir : String?
}

///|
pub fn CompileHost::default() -> CompileHost {
  { module_loader: None, data_loader: None, home_dir: None, }
}

///|
pub fn CompileHost::with_module_loader(
  self : CompileHost,
  module_loader : (String, Array[String]) -> ModuleSource?,
) -> CompileHost {
  {
    module_loader: Some(module_loader),
    data_loader: self.data_loader,
    home_dir: self.home_dir,
  }
}

///|
pub fn CompileHost::with_data_loader(
  self : CompileHost,
  data_loader : (String, Array[String]) -> ModuleSource?,
) -> CompileHost {
  {
    module_loader: self.module_loader,
    data_loader: Some(data_loader),
    home_dir: self.home_dir,
  }
}

///|
pub fn CompileHost::with_home_dir(
  self : CompileHost,
  home_dir : String,
) -> CompileHost {
  {
    module_loader: self.module_loader,
    data_loader: self.data_loader,
    home_dir: Some(home_dir),
  }
}

///|
priv struct CompileContext {
  module_sources : Map[String, String]
  module_search_paths : Array[String]
  module_loader : ((String, Array[String]) -> ModuleSource?)?
  data_loader : ((String, Array[String]) -> ModuleSource?)?
  home_dir : String?
}

///|
let module_source_state : ModuleSourceState = { sources: Map([]), }

///|
let module_search_path_state : ModuleSearchPathState = { search_paths: [], }

///|
pub fn clear_module_sources() -> Unit {
  module_source_state.sources = Map([])
}

///|
pub fn register_module_source(name : String, source : String) -> Unit {
  module_source_state.sources.set(name, source)
}

///|
fn normalize_module_search_paths(paths : Array[String]) -> Array[String] {
  let out = []
  for path in paths {
    if path.length() > 0 && !out.contains(path) {
      out.push(path)
    }
  }
  out
}

///|
pub fn clear_module_search_paths() -> Unit {
  module_search_path_state.search_paths = []
}

///|
pub fn set_module_search_paths(paths : Array[String]) -> Unit {
  module_search_path_state.search_paths = normalize_module_search_paths(paths)
}

///|
fn clone_module_search_paths() -> Array[String] {
  module_search_path_state.search_paths.copy()
}

///|
fn clone_module_sources() -> Map[String, String] {
  let out = Map([])
  for kv in module_source_state.sources {
    out[kv.0] = kv.1
  }
  out
}

///|
fn default_compile_context(
  host~ : CompileHost = CompileHost::default(),
) -> CompileContext {
  {
    module_sources: clone_module_sources(),
    module_search_paths: clone_module_search_paths(),
    module_loader: host.module_loader,
    data_loader: host.data_loader,
    home_dir: host.home_dir,
  }
}

///|
priv enum ModuleLoadResult {
  Loaded(Array[(String, Array[String], Filter)])
  Missing(String)
}

///|
fn FilterCursor::parse_constant_object_metadata(
  ctx : FilterCursor,
  metadata : Filter,
  metadata_offset : Int32,
) -> Value raise FilterError {
  match filter_constant_value(metadata) {
    Some(value) =>
      match value {
        Object(_) => value
        _ =>
          ctx.raise_diagnostic_at(
            metadata_offset, "Module metadata must be an object",
          )
      }
    None =>
      ctx.raise_diagnostic_at(
        metadata_offset, "Module metadata must be constant",
      )
  }
}

///|
fn FilterCursor::parse_module_path_string(
  ctx : FilterCursor,
) -> String raise FilterError {
  ctx.skip_ws()
  let token = match ctx.next_significant_token_at(ctx.offset) {
    Some(token) => token
    None => ctx.raise_eof_expecting(expecting="FORMAT or QQSTRING_START")
  }
  let path_offset = token.start
  let path_expr = match token.name {
    "QQSTRING_START" => {
      ctx.offset = token.start
      ctx.parse_string_expr()
    }
    "FORMAT" => {
      let format_name = ctx.input
        .exact_view(start=token.start, end=token.end)
        .to_owned()
      ctx.offset = token.end
      ctx.skip_ws()
      match ctx.next_significant_token_at(ctx.offset) {
        Some(quote) if quote.name == "QQSTRING_START" => {
          ctx.offset = quote.start
          ctx.parse_format_string_expr(format_name)
        }
        Some(quote) =>
          ctx.raise_expected_token_or_eof(Some(quote), "QQSTRING_START")
        None => ctx.raise_eof_expecting(expecting="QQSTRING_START")
      }
    }
    _ =>
      ctx.raise_expected_token_or_eof(Some(token), "FORMAT or QQSTRING_START")
  }
  match filter_constant_value(path_expr) {
    Some(String(path)) => path
    _ => ctx.raise_diagnostic_at(path_offset, "Import path must be constant")
  }
}

///|
fn module_relpath_error(module_name : String) -> String? {
  if module_name.contains("\u{0000}") {
    return Some("Module path contains a NUL byte")
  }
  if module_name.contains("\\") {
    return Some(
      "Modules must be named by relative paths using '/', not '\\' (" +
      module_name +
      ")",
    )
  }
  let mut previous = ""
  let mut has_previous = false
  let mut start = 0
  let mut i = 0
  while i <= module_name.length() {
    let at_end = i == module_name.length()
    let is_separator = !at_end &&
      module_name.unsafe_get(i).to_int().unsafe_to_char() == '/'
    if at_end || is_separator {
      let component = module_name.exact_view(start~, end=i).to_owned()
      if component == ".." {
        return Some(
          "Relative paths to modules may not traverse to parent directories (" +
          module_name +
          ")",
        )
      }
      if has_previous && component == previous {
        return Some(
          "module names must not have equal consecutive components: " +
          module_name,
        )
      }
      previous = component
      has_previous = true
      start = i + 1
    }
    i += 1
  }
  None
}

///|
fn validate_module_relpath(module_name : String) -> Unit raise FilterError {
  match module_relpath_error(module_name) {
    Some(message) => raise Diagnostics([diagnostic_raw(message)])
    None => ()
  }
}

///|
fn lookup_module_source_in_registry(
  compile_context : CompileContext,
  module_name : String,
) -> String? {
  match compile_context.module_sources.get(module_name) {
    Some(source) => Some(source)
    None => compile_context.module_sources.get(module_name + ".jq")
  }
}

///|
priv struct ResolvedModuleSource {
  source : String
  directory : String?
  path : String?
}

///|
fn lookup_module_source(
  compile_context : CompileContext,
  module_name : String,
  search_dirs : Array[String],
) -> ResolvedModuleSource? {
  match lookup_module_source_in_registry(compile_context, module_name) {
    Some(source) => Some({ source, directory: None, path: None, })
    None =>
      match compile_context.module_loader {
        Some(module_loader) =>
          match module_loader(module_name, search_dirs) {
            Some(module_source) =>
              Some({
                source: module_source.source,
                directory: module_source.directory,
                path: module_source.path,
              })
            None => None
          }
        None => None
      }
  }
}

///|
fn lookup_data_module_source(
  compile_context : CompileContext,
  module_name : String,
  search_dirs : Array[String],
) -> ResolvedModuleSource? {
  match compile_context.module_sources.get(module_name) {
    Some(source) => Some({ source, directory: None, path: None, })
    None =>
      match compile_context.module_sources.get(module_name + ".json") {
        Some(source) => Some({ source, directory: None, path: None, })
        None =>
          match compile_context.data_loader {
            Some(data_loader) =>
              match data_loader(module_name, search_dirs) {
                Some(module_source) =>
                  Some({
                    source: module_source.source,
                    directory: module_source.directory,
                    path: module_source.path,
                  })
                None => None
              }
            None => None
          }
      }
  }
}

///|
fn module_signature_is_shadowed(
  shadowed : Array[(String, Int32)],
  name : String,
  arity : Int32,
) -> Bool {
  for kv in shadowed {
    if kv.0 == name && kv.1 == arity {
      return true
    }
  }
  false
}

///|
fn maybe_prefix_module_name(
  name : String,
  arity : Int32,
  module_defs : Array[(String, Array[String], Filter)],
  module_alias : String,
  shadowed : Array[(String, Int32)],
) -> String {
  if module_signature_is_shadowed(shadowed, name, arity) {
    return name
  }
  match find_filter_definition_arity(module_defs, name, arity) {
    Some(_) => module_alias + "::" + name
    None => name
  }
}

///|
fn prefix_module_filter_refs(
  filter : Filter,
  module_defs : Array[(String, Array[String], Filter)],
  module_alias : String,
  shadowed : Array[(String, Int32)],
) -> Filter {
  match filter {
    Identity
    | Iter
    | IterOpt
    | Recurse
    | Empty
    | Var(_)
    | Literal(_)
    | Field(_)
    | FieldOpt(_)
    | Index(_)
    | IndexOpt(_)
    | Slice(_, _)
    | SliceOpt(_, _)
    | Break(_) => filter
    Scope(local_defs, body) => {
      let next_shadowed = shadowed.copy()
      for def_ in local_defs {
        next_shadowed.push((def_.0, def_.1.length()))
      }
      Filter::scope(
        local_defs.map(def_ => {
          (
            def_.0,
            def_.1,
            prefix_module_filter_refs(
              def_.2,
              module_defs,
              module_alias,
              next_shadowed,
            ),
          )
        }),
        prefix_module_filter_refs(
          body, module_defs, module_alias, next_shadowed,
        ),
      )
    }
    Pipe(left, right) =>
      Filter::pipe(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Comma(left, right) =>
      Filter::comma(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Array(items) =>
      Array(
        items.map(item => {
          prefix_module_filter_refs(item, module_defs, module_alias, shadowed)
        }),
      )
    Object(items) =>
      Object(
        items.map(kv => {
          (
            kv.0,
            prefix_module_filter_refs(kv.1, module_defs, module_alias, shadowed),
          )
        }),
      )
    Builtin(name) => {
      let next_name = maybe_prefix_module_name(
        name, 0, module_defs, module_alias, shadowed,
      )
      Filter::builtin(next_name)
    }
    Call(name, args) => {
      let lowered_args = args.map(arg => {
        prefix_module_filter_refs(arg, module_defs, module_alias, shadowed)
      })
      let next_name = maybe_prefix_module_name(
        name,
        lowered_args.length(),
        module_defs,
        module_alias,
        shadowed,
      )
      Filter::call(next_name, lowered_args)
    }
    As(value, name, body) =>
      Filter::as_(
        prefix_module_filter_refs(value, module_defs, module_alias, shadowed),
        name,
        prefix_module_filter_refs(body, module_defs, module_alias, shadowed),
      )
    Label(name, body) =>
      Filter::label(
        name,
        prefix_module_filter_refs(body, module_defs, module_alias, shadowed),
      )
    Try(inner) =>
      Filter::try_(
        prefix_module_filter_refs(inner, module_defs, module_alias, shadowed),
      )
    TryCatch(inner, handler) =>
      Filter::try_catch(
        prefix_module_filter_refs(inner, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(handler, module_defs, module_alias, shadowed),
      )
    TryCatchNoBreak(inner, handler) =>
      Filter::try_catch_no_break(
        prefix_module_filter_refs(inner, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(handler, module_defs, module_alias, shadowed),
      )
    Reduce(source, name, init, update) =>
      Filter::reduce(
        prefix_module_filter_refs(source, module_defs, module_alias, shadowed),
        name,
        prefix_module_filter_refs(init, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(update, module_defs, module_alias, shadowed),
      )
    Foreach(source, name, init, update, extract) =>
      Filter::foreach(
        prefix_module_filter_refs(source, module_defs, module_alias, shadowed),
        name,
        prefix_module_filter_refs(init, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(update, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(extract, module_defs, module_alias, shadowed),
      )
    Eq(left, right) =>
      Filter::eq(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Neq(left, right) =>
      Filter::neq(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Lt(left, right) =>
      Filter::lt(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Lte(left, right) =>
      Filter::lte(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Gt(left, right) =>
      Filter::gt(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Gte(left, right) =>
      Filter::gte(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    And(left, right) =>
      Filter::and_(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Or(left, right) =>
      Filter::or_(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Not(inner) =>
      Filter::not(
        prefix_module_filter_refs(inner, module_defs, module_alias, shadowed),
      )
    Add(left, right) =>
      Filter::add(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Sub(left, right) =>
      Filter::sub(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Mul(left, right) =>
      Filter::mul(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Div(left, right) =>
      Filter::div(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    Mod(left, right) =>
      Filter::mod_(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
    IfElse(cond, then_branch, else_branch) =>
      Filter::if_else(
        prefix_module_filter_refs(cond, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(
          then_branch, module_defs, module_alias, shadowed,
        ),
        prefix_module_filter_refs(
          else_branch, module_defs, module_alias, shadowed,
        ),
      )
    Fallback(left, right) =>
      Filter::fallback(
        prefix_module_filter_refs(left, module_defs, module_alias, shadowed),
        prefix_module_filter_refs(right, module_defs, module_alias, shadowed),
      )
  }
}

///|
fn prefix_module_defs(
  module_alias : String,
  defs : Array[(String, Array[String], Filter)],
) -> Array[(String, Array[String], Filter)] {
  let out = []
  for def_ in defs {
    out.push(
      (
        module_alias + "::" + def_.0,
        def_.1,
        prefix_module_filter_refs(def_.2, defs, module_alias, []),
      ),
    )
  }
  out
}

///|
priv struct ParsedImportDecl {
  module_name : String
  module_alias : String?
  is_data : Bool
  search : Value?
  optional : Bool
  raw : Bool
  dep : Value
}

///|
priv struct ModulePrefixResult {
  defs : Array[(String, Array[String], Filter)]
  data_bindings : Array[(String, Value)]
  missing_module : String?
}

///|
fn module_metadata_get(metadata : Value?, key : String) -> Value? {
  match metadata {
    Some(Object(obj)) => obj.get(key)
    _ => None
  }
}

///|
fn module_metadata_bool(metadata : Value?, key : String) -> Bool {
  match module_metadata_get(metadata, key) {
    Some(JTrue) => true
    _ => false
  }
}

///|
fn resolve_compile_search_paths(
  search : Value?,
  current_dir : String?,
  default_dirs : Array[String],
) -> Array[String] {
  match search {
    None => default_dirs.copy()
    Some(value) => {
      let raw_paths : Array[String] = []
      match value {
        String(path) => raw_paths.push(path)
        Array(items) =>
          for item in items {
            match item {
              String(path) => raw_paths.push(path)
              _ => ()
            }
          }
        _ => ()
      }
      let out = []
      for raw in raw_paths {
        let resolved = if raw == "." {
          "."
        } else if raw.has_prefix("$ORIGIN/") {
          raw
        } else if module_path_is_absolute(raw) {
          raw
        } else {
          match current_dir {
            Some(dir) => module_join_path(dir, raw)
            None => raw
          }
        }
        if resolved.length() > 0 && !out.contains(resolved) {
          out.push(resolved)
        }
      }
      out
    }
  }
}

///|
fn parse_json_data_values(source : String) -> Array[Value] raise FilterError {
  let reader = JsonReader::new(mode=Values)
  reader.feed(source)
  reader.finish()
  let values = []
  while true {
    match reader.next() {
      Some(JsonReadItem::Value(value)) => values.push(value)
      Some(JsonReadItem::Fatal(message)) =>
        raise Diagnostics([diagnostic_raw(message)])
      Some(JsonReadItem::Warning(_)) => ()
      None => break
    }
  }
  values
}

///|
fn load_data_module_value(
  compile_context : CompileContext,
  module_name : String,
  search_dirs : Array[String],
  raw : Bool,
) -> Value? raise FilterError {
  match lookup_data_module_source(compile_context, module_name, search_dirs) {
    None => None
    Some(resolved) =>
      Some(
        if raw {
          Value::string(resolved.source)
        } else {
          let values = try parse_json_data_values(resolved.source) catch {
            Diagnostics(lines) => {
              let detail = if lines.length() > 0 {
                lines[0].message
              } else {
                ""
              }
              let label = match resolved.path {
                Some(path) => path
                None => module_name
              }
              raise Diagnostics([
                diagnostic_raw(
                  "error loading data file " + label + ": " + detail,
                ),
              ])
            }
            other => raise other
          } noraise {
            values => values
          }
          Value::array(values)
        },
      )
  }
}

///|
fn wrap_data_bindings_in_filter(
  filter : Filter,
  bindings : Array[(String, Value)],
) -> Filter {
  let mut out = filter
  for i = bindings.length() - 1; i >= 0; i = i - 1 {
    let binding_alias = bindings[i].0
    let value = bindings[i].1
    out = Filter::as_(
      Filter::literal(value),
      binding_alias + "::" + binding_alias,
      out,
    )
    out = Filter::as_(Filter::literal(value), binding_alias, out)
  }
  out
}

///|
fn wrap_data_bindings_in_defs(
  defs : Array[(String, Array[String], Filter)],
  bindings : Array[(String, Value)],
) -> Array[(String, Array[String], Filter)] {
  let out = []
  for def_ in defs {
    out.push((def_.0, def_.1, wrap_data_bindings_in_filter(def_.2, bindings)))
  }
  out
}

///|
fn FilterCursor::parse_optional_module_declaration(
  ctx : FilterCursor,
) -> Value? raise FilterError {
  ctx.skip_ws()
  if !ctx.try_keyword("module") {
    return None
  }
  ctx.skip_ws()
  let metadata_offset = ctx.offset
  let metadata = ctx.parse_comma()
  ctx.skip_ws()
  match ctx.next_significant_token_at(ctx.offset) {
    Some(token) if token.name == "';'" => ctx.offset = token.end
    Some(token) =>
      ctx.raise_expected_token_or_eof(Some(token), "'|' or ',' or ';'")
    None => ctx.raise_eof_expecting(expecting="'|' or ',' or ';'")
  }
  let value = ctx.parse_constant_object_metadata(metadata, metadata_offset)
  Some(value)
}

///|
fn FilterCursor::parse_import_decl(
  ctx : FilterCursor,
  is_import~ : Bool,
) -> ParsedImportDecl raise FilterError {
  ctx.skip_ws()
  let module_name = ctx.parse_module_path_string()
  let mut binding_alias : String? = None
  let mut is_data = false
  if is_import {
    ctx.skip_ws()
    match ctx.next_significant_token_at(ctx.offset) {
      Some(token) if token.name == "as" => ctx.offset = token.end
      Some(token) => ctx.raise_expected_token_or_eof(Some(token), "as")
      None => ctx.raise_eof_expecting(expecting="as")
    }
    ctx.skip_ws()
    match ctx.next_significant_token_at(ctx.offset) {
      Some(token) if token.name == "BINDING" => {
        ctx.offset = token.end
        is_data = true
        binding_alias = Some(
          ctx.input.exact_view(start=token.start + 1, end=token.end).to_owned(),
        )
      }
      Some(token) if token.name == "IDENT" => {
        ctx.offset = token.end
        binding_alias = Some(
          ctx.input.exact_view(start=token.start, end=token.end).to_owned(),
        )
      }
      Some(token) =>
        ctx.raise_expected_token_or_eof(Some(token), "IDENT or BINDING")
      None => ctx.raise_eof_expecting(expecting="IDENT or BINDING")
    }
  }
  ctx.skip_ws()
  let mut metadata : Value? = None
  let metadata_offset = ctx.offset
  let mut metadata_filter : Filter? = None
  if !(ctx.peek_char() is Some(';')) {
    metadata_filter = Some(ctx.parse_comma())
    ctx.skip_ws()
    match ctx.next_significant_token_at(ctx.offset) {
      Some(token) if token.name == "';'" => ctx.offset = token.end
      Some(token) =>
        ctx.raise_expected_token_or_eof(Some(token), "'|' or ',' or ';'")
      None => ctx.raise_eof_expecting(expecting="'|' or ',' or ';'")
    }
  } else {
    ctx.expect_char(';')
  }
  match metadata_filter {
    Some(filter) =>
      metadata = Some(
        ctx.parse_constant_object_metadata(filter, metadata_offset),
      )
    None => ()
  }
  let builder = JsonObjectBuilder::new()
  match metadata {
    Some(Object(obj)) =>
      for kv in obj.iter() {
        builder.set(kv.0, kv.1)
      }
    _ => ()
  }
  match binding_alias {
    Some(name) => builder.set("as", Value::string(name))
    None => ()
  }
  builder.set("is_data", Value::boolean(is_data))
  builder.set("relpath", Value::string(module_name))
  let dep = builder.build_value()
  {
    module_name,
    module_alias: binding_alias,
    is_data,
    search: module_metadata_get(metadata, "search"),
    optional: module_metadata_bool(metadata, "optional"),
    raw: module_metadata_bool(metadata, "raw"),
    dep,
  }
}

///|
fn annotate_module_diagnostic(
  diag : Diagnostic,
  source : String,
  source_path : String?,
) -> Diagnostic {
  let needs_annotation = diag.line > 0 &&
    (match (diag.source_name, diag.source_line) {
      (None, None) => true
      _ => false
    })
  if needs_annotation {
    {
      ..diag,
      source_name: source_path,
      source_line: Some(
        diagnostic_source_line_at(source.exact_view(), diag.line),
      ),
    }
  } else {
    diag
  }
}

///|
fn annotate_module_error(
  err : FilterError,
  source : String,
  source_path : String?,
) -> FilterError {
  let annotate_lines = fn(lines : Array[Diagnostic]) {
    lines.map(fn(diag) { annotate_module_diagnostic(diag, source, source_path) })
  }
  match err {
    Diagnostics(lines) => Diagnostics(annotate_lines(lines))
    InvalidChar(pos, _) =>
      match filter_error_to_diagnostics(source.exact_view(), err) {
        Some(lines) => Diagnostics(annotate_lines(lines))
        None =>
          Diagnostics([
            annotate_module_diagnostic(
              {
                message: "syntax error, unexpected INVALID_CHARACTER",
                line: pos.line,
                column: pos.column,
                caret_length: 1,
                source_name: None,
                source_line: None,
              },
              source,
              source_path,
            ),
          ])
      }
    InvalidEof(pos) =>
      match filter_error_to_diagnostics(source.exact_view(), err) {
        Some(lines) => Diagnostics(annotate_lines(lines))
        None =>
          Diagnostics([
            annotate_module_diagnostic(
              {
                message: "syntax error, unexpected end of file",
                line: pos.line,
                column: pos.column,
                caret_length: 1,
                source_name: None,
                source_line: None,
              },
              source,
              source_path,
            ),
          ])
      }
    InvalidNumber(pos, text) =>
      Diagnostics([
        annotate_module_diagnostic(
          {
            message: "Invalid number " + text,
            line: pos.line,
            column: pos.column,
            caret_length: text.length(),
            source_name: None,
            source_line: None,
          },
          source,
          source_path,
        ),
      ])
  }
}

///|
fn FilterCursor::parse_module_trailing_program(
  ctx : FilterCursor,
) -> Unit raise FilterError {
  ctx.skip_ws()
  if ctx.offset >= ctx.end_offset {
    return
  }
  ignore(ctx.parse_comma())
  ctx.skip_ws()
  if ctx.offset < ctx.end_offset {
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
  raise Diagnostics([
    diagnostic_raw(
      "jq: error: library should only have function definitions, not a main expression",
    ),
  ])
}

///|
fn FilterCursor::load_module_definitions_from_source(
  ctx : FilterCursor,
  module_name : String,
  source : String,
  source_dir : String?,
  source_path : String?,
  loading_stack : Array[(String, String?)],
  search_dirs : Array[String],
) -> ModuleLoadResult raise FilterError {
  let nested_stack = loading_stack.copy()
  nested_stack.push((module_name, source_path))
  try {
    let module_ctx = FilterCursor::make_with_compile_context(
      source.exact_view(),
      ctx.compile_context,
    )
    ignore(module_ctx.parse_optional_module_declaration())
    let prefix = module_ctx.parse_module_prefix_with_stack(
      nested_stack, search_dirs, source_dir,
    )
    match prefix.missing_module {
      Some(missing_name) => Missing(missing_name)
      None => {
        let defs = module_ctx.parse_definition_prefix()
        module_ctx.skip_ws()
        if module_ctx.offset < module_ctx.end_offset {
          module_ctx.parse_module_trailing_program()
        }
        let out = prefix.defs.copy()
        append_defs(out, wrap_data_bindings_in_defs(defs, prefix.data_bindings))
        Loaded(out)
      }
    }
  } catch {
    err => raise annotate_module_error(err, source, source_path)
  } noraise {
    value => value
  }
}

///|
fn FilterCursor::load_module_definitions(
  ctx : FilterCursor,
  module_name : String,
  loading_stack : Array[(String, String?)],
  search_dirs : Array[String],
) -> ModuleLoadResult raise FilterError {
  let mut circular = false
  let mut circular_path : String? = None
  for entry in loading_stack {
    if entry.0 == module_name {
      circular = true
      circular_path = entry.1
    }
  }
  if circular {
    let label = match circular_path {
      Some(path) => path
      None => module_name
    }
    raise Diagnostics([diagnostic_raw("circular import of " + label)])
  }
  match lookup_module_source(ctx.compile_context, module_name, search_dirs) {
    None => Missing(module_name)
    Some(resolved) =>
      ctx.load_module_definitions_from_source(
        module_name,
        resolved.source,
        resolved.directory,
        resolved.path,
        loading_stack,
        search_dirs,
      )
  }
}

///|
fn FilterCursor::load_implicit_home_module(
  ctx : FilterCursor,
) -> Array[(String, Array[String], Filter)] raise FilterError {
  let home = match ctx.compile_context.home_dir {
    Some(home) => home
    None => return []
  }
  let loader = match ctx.compile_context.module_loader {
    Some(loader) => loader
    None => return []
  }
  match loader("", [home]) {
    None => []
    Some(module_source) =>
      match
        ctx.load_module_definitions_from_source(
          "",
          module_source.source,
          module_source.directory,
          module_source.path,
          [],
          ctx.compile_context.module_search_paths.copy(),
        ) {
        Loaded(defs) => defs
        Missing(_) => []
      }
  }
}

///|
fn FilterCursor::parse_module_prefix(
  ctx : FilterCursor,
) -> ModulePrefixResult raise FilterError {
  ctx.parse_module_prefix_with_stack(
    [],
    ctx.compile_context.module_search_paths.copy(),
    None,
  )
}

///|
fn FilterCursor::parse_module_prefix_with_stack(
  ctx : FilterCursor,
  loading_stack : Array[(String, String?)],
  search_dirs : Array[String],
  current_dir : String?,
) -> ModulePrefixResult raise FilterError {
  let imported_defs = []
  let data_bindings = []
  let mut missing_module : String? = None
  let mut parsing = true
  while parsing {
    ctx.skip_ws()
    if ctx.try_keyword("import") {
      let decl = ctx.parse_import_decl(is_import=true)
      validate_module_relpath(decl.module_name)
      let decl_search_dirs = resolve_compile_search_paths(
        decl.search,
        current_dir,
        search_dirs,
      )
      if decl.is_data {
        match decl.module_alias {
          Some(binding_alias) => {
            let loaded = if decl.optional {
              try
                load_data_module_value(
                  ctx.compile_context,
                  decl.module_name,
                  decl_search_dirs,
                  decl.raw,
                )
              catch {
                _ => None
              } noraise {
                value => value
              }
            } else {
              load_data_module_value(
                ctx.compile_context,
                decl.module_name,
                decl_search_dirs,
                decl.raw,
              )
            }
            match loaded {
              Some(value) => data_bindings.push((binding_alias, value))
              None =>
                if !decl.optional {
                  missing_module = Some(decl.module_name)
                }
            }
          }
          None => ()
        }
      } else {
        match
          ctx.load_module_definitions(
            decl.module_name,
            loading_stack,
            decl_search_dirs,
          ) {
          Loaded(defs) =>
            match decl.module_alias {
              Some(binding_alias) =>
                append_defs(
                  imported_defs,
                  prefix_module_defs(binding_alias, defs),
                )
              None => ()
            }
          Missing(missing_name) =>
            if !decl.optional {
              missing_module = Some(missing_name)
            }
        }
      }
      continue
    }
    if ctx.try_keyword("include") {
      let decl = ctx.parse_import_decl(is_import=false)
      validate_module_relpath(decl.module_name)
      let decl_search_dirs = resolve_compile_search_paths(
        decl.search,
        current_dir,
        search_dirs,
      )
      match
        ctx.load_module_definitions(
          decl.module_name,
          loading_stack,
          decl_search_dirs,
        ) {
        Loaded(defs) => append_defs(imported_defs, defs)
        Missing(missing_name) =>
          if !decl.optional {
            missing_module = Some(missing_name)
          }
      }
      continue
    }
    parsing = false
  }
  { defs: imported_defs, data_bindings, missing_module, }
}

///|
fn FilterCursor::parse_module_prefix_metadata_only(
  ctx : FilterCursor,
) -> Array[Value] raise FilterError {
  let deps = []
  let mut parsing = true
  while parsing {
    ctx.skip_ws()
    if ctx.try_keyword("import") {
      let decl = ctx.parse_import_decl(is_import=true)
      deps.push(decl.dep)
      continue
    }
    if ctx.try_keyword("include") {
      let decl = ctx.parse_import_decl(is_import=false)
      deps.push(decl.dep)
      continue
    }
    parsing = false
  }
  deps
}

///|
fn module_meta_from_source(source : String) -> Value raise FilterError {
  let ctx = FilterCursor::make_with_compile_context(
    source.exact_view(),
    default_compile_context(),
  )
  let metadata = ctx.parse_optional_module_declaration()
  let deps = ctx.parse_module_prefix_metadata_only()
  let defs = ctx.parse_definition_prefix()
  ctx.skip_ws()
  if ctx.offset < ctx.end_offset {
    ctx.invalid_char()
  }
  let builder = JsonObjectBuilder::new()
  match metadata {
    Some(Object(obj)) =>
      for kv in obj.iter() {
        builder.set(kv.0, kv.1)
      }
    _ => ()
  }
  builder.set("deps", Value::array(deps))
  let signatures = []
  for def_ in defs {
    let signature = def_.0 + "/" + def_.1.length().to_string()
    if !signatures.contains(signature) {
      signatures.push(signature)
    }
  }
  let signature_values = []
  for signature in signatures {
    signature_values.push(Value::string(signature))
  }
  builder.set("defs", Value::array(signature_values))
  builder.build_value()
}
