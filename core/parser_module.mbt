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
}

///|
pub fn ModuleSource::new(source~ : String, directory? : String) -> ModuleSource {
  { source, directory, }
}

///|
/// Host callback that resolves `import` / `include` module names against the
/// search directories. The default host does not read the filesystem.
pub struct CompileHost {
  module_loader : ((String, Array[String]) -> ModuleSource?)?
}

///|
pub fn CompileHost::default() -> CompileHost {
  { module_loader: None, }
}

///|
pub fn CompileHost::with_module_loader(
  self : CompileHost,
  module_loader : (String, Array[String]) -> ModuleSource?,
) -> CompileHost {
  ignore(self)
  { module_loader: Some(module_loader), }
}

///|
priv struct CompileContext {
  module_sources : Map[String, String]
  module_search_paths : Array[String]
  module_loader : ((String, Array[String]) -> ModuleSource?)?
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
  }
}

///|
priv enum ModuleLoadResult {
  Loaded(Array[(String, Array[String], Filter)])
  Missing(String)
}

///|
fn filter_constant_json_for_diagnostics(filter : Filter) -> Value? {
  match filter {
    Literal(v) => Some(v)
    Add(left, right) =>
      match
        (
          filter_constant_json_for_diagnostics(left),
          filter_constant_json_for_diagnostics(right),
        ) {
        (Some(String(a)), Some(String(b))) => Some(Value::string(a + b))
        _ => None
      }
    Array(items) =>
      if items.length() == 0 {
        Some(Value::array([]))
      } else {
        None
      }
    Object(items) => {
      let out = Map([])
      for kv in items {
        match filter_constant_json_for_diagnostics(kv.1) {
          Some(value) => out[kv.0] = value
          None => return None
        }
      }
      Some(Value::object(out))
    }
    _ => None
  }
}

///|
fn FilterCursor::require_constant_object_metadata(
  ctx : FilterCursor,
  metadata : Filter,
  metadata_offset : Int32,
) -> Unit raise FilterError {
  match filter_constant_json_for_diagnostics(metadata) {
    Some(Object(_)) => ()
    Some(_) =>
      ctx.raise_diagnostic_at(
        metadata_offset, "Module metadata must be an object",
      )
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
  let path_offset = ctx.offset
  if !(ctx.peek_char() is Some('\"')) {
    ctx.invalid_char()
  }
  let path_expr = ctx.parse_string_expr()
  match filter_constant_json_for_diagnostics(path_expr) {
    Some(String(path)) => path
    _ => ctx.raise_diagnostic_at(path_offset, "Import path must be constant")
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
fn module_search_dirs_with_front(
  front : String,
  search_dirs : Array[String],
) -> Array[String] {
  let out = []
  if front.length() > 0 && !out.contains(front) {
    out.push(front)
  }
  for dir in search_dirs {
    if dir.length() > 0 && !out.contains(dir) {
      out.push(dir)
    }
  }
  out
}

///|
fn lookup_module_source(
  compile_context : CompileContext,
  module_name : String,
  search_dirs : Array[String],
) -> (String, String?)? {
  match lookup_module_source_in_registry(compile_context, module_name) {
    Some(source) => Some((source, None))
    None =>
      match compile_context.module_loader {
        Some(module_loader) =>
          match module_loader(module_name, search_dirs) {
            Some(module_source) =>
              Some((module_source.source, module_source.directory))
            None => None
          }
        None => None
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
fn FilterCursor::parse_optional_module_declaration(
  ctx : FilterCursor,
) -> Unit raise FilterError {
  ctx.skip_ws()
  if !ctx.try_keyword("module") {
    return
  }
  ctx.skip_ws()
  let metadata_offset = ctx.offset
  let metadata = ctx.parse_comma(allow_as=false)
  ctx.require_constant_object_metadata(metadata, metadata_offset)
  ctx.skip_ws()
  ctx.expect_char(';')
}

///|
fn FilterCursor::load_module_definitions(
  ctx : FilterCursor,
  module_name : String,
  loading_stack : Array[String],
  search_dirs : Array[String],
) -> ModuleLoadResult raise FilterError {
  if loading_stack.contains(module_name) {
    return Missing(module_name)
  }
  match lookup_module_source(ctx.compile_context, module_name, search_dirs) {
    None => Missing(module_name)
    Some((source, source_dir)) => {
      let nested_stack = loading_stack.copy()
      nested_stack.push(module_name)
      let nested_search_dirs = match source_dir {
        Some(dir) => module_search_dirs_with_front(dir, search_dirs)
        None => search_dirs
      }
      let module_ctx = FilterCursor::make_with_compile_context(
        source.exact_view(),
        ctx.compile_context,
      )
      module_ctx.parse_optional_module_declaration()
      let (imported_defs, missing_module) = module_ctx.parse_module_prefix_with_stack(
        nested_stack, nested_search_dirs,
      )
      match missing_module {
        Some(missing_name) => Missing(missing_name)
        None => {
          let defs = module_ctx.parse_definition_prefix()
          module_ctx.skip_ws()
          if module_ctx.offset < module_ctx.end_offset {
            module_ctx.invalid_char()
          }
          let out = imported_defs.copy()
          append_defs(out, defs)
          Loaded(out)
        }
      }
    }
  }
}

///|
fn FilterCursor::parse_module_prefix(
  ctx : FilterCursor,
) -> (Array[(String, Array[String], Filter)], String?) raise FilterError {
  ctx.parse_module_prefix_with_stack(
    [],
    ctx.compile_context.module_search_paths.copy(),
  )
}

///|
fn FilterCursor::parse_module_prefix_with_stack(
  ctx : FilterCursor,
  loading_stack : Array[String],
  search_dirs : Array[String],
) -> (Array[(String, Array[String], Filter)], String?) raise FilterError {
  let imported_defs = []
  let mut missing_module : String? = None
  let mut parsing = true
  while parsing {
    ctx.skip_ws()
    if ctx.try_keyword("import") {
      ctx.skip_ws()
      let module_name = ctx.parse_module_path_string()
      ctx.skip_ws()
      if !ctx.try_keyword("as") {
        ctx.invalid_char()
      }
      ctx.skip_ws()
      if ctx.peek_char() is Some('$') {
        ctx.read_char() |> ignore
      }
      let module_alias = ctx.parse_identifier()
      ctx.skip_ws()
      if !(ctx.peek_char() is Some(';')) {
        let metadata_offset = ctx.offset
        let metadata = ctx.parse_comma(allow_as=false)
        ctx.require_constant_object_metadata(metadata, metadata_offset)
      }
      ctx.skip_ws()
      ctx.expect_char(';')
      match
        ctx.load_module_definitions(module_name, loading_stack, search_dirs) {
        Loaded(defs) =>
          append_defs(imported_defs, prefix_module_defs(module_alias, defs))
        Missing(missing_name) => missing_module = Some(missing_name)
      }
      continue
    }
    if ctx.try_keyword("include") {
      ctx.skip_ws()
      let module_name = ctx.parse_module_path_string()
      ctx.skip_ws()
      if !(ctx.peek_char() is Some(';')) {
        let metadata_offset = ctx.offset
        let metadata = ctx.parse_comma(allow_as=false)
        ctx.require_constant_object_metadata(metadata, metadata_offset)
      }
      ctx.skip_ws()
      ctx.expect_char(';')
      match
        ctx.load_module_definitions(module_name, loading_stack, search_dirs) {
        Loaded(defs) => append_defs(imported_defs, defs)
        Missing(missing_name) => missing_module = Some(missing_name)
      }
      continue
    }
    parsing = false
  }
  (imported_defs, missing_module)
}
