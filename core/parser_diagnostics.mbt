///|
priv enum CompileDiagnostic {
  UnknownVariable(String)
  UndefinedLabel(String)
  UnknownFunction(String, Int32)
}

///|
priv struct CompileDiagnosticFrame {
  filter : Filter
  vars : Array[String]
  labels : Array[String]
  visible_functions : Array[(String, Int32)]
}

///|
fn is_compile_special_variable(name : String) -> Bool {
  name == "ENV" || name == "ARGS" || name == "__loc__"
}

///|
fn normalize_compile_param_name(param : String) -> String {
  if param.has_prefix("$") {
    param.exact_view(start=1).to_owned()
  } else {
    param
  }
}

///|
fn compile_def_filter_param_signatures(
  params : Array[String],
) -> Array[(String, Int32)] {
  let out = []
  for param in params {
    if !param.has_prefix("$") {
      out.push((param, 0))
    }
  }
  out
}

///|
fn compile_first_diagnostic(
  filter : Filter,
  vars : Array[String],
  labels : Array[String],
) -> CompileDiagnostic? {
  let stack : Array[CompileDiagnosticFrame] = [
    { filter, vars, labels, visible_functions: [], },
  ]
  while stack.length() > 0 {
    match stack.pop() {
      None => ()
      Some(frame) =>
        match frame.filter {
          Identity
          | Iter
          | IterOpt
          | Recurse
          | Empty
          | Literal(_)
          | Field(_)
          | FieldOpt(_)
          | Index(_)
          | IndexOpt(_)
          | Slice(_, _)
          | SliceOpt(_, _) => ()
          Builtin(name) =>
            if !compile_has_signature(frame.visible_functions, name, 0) &&
              !builtin_signature_supported(name, 0) {
              return Some(UnknownFunction(name, 0))
            }
          Var(name) =>
            if frame.vars.contains(name) || is_compile_special_variable(name) {
              ()
            } else {
              return Some(UnknownVariable(name))
            }
          Break(name) =>
            if frame.labels.contains(name) {
              ()
            } else {
              return Some(UndefinedLabel(name))
            }
          Scope(defs, body) => {
            let local_signatures = compile_scope_signatures(defs)
            let body_functions = frame.visible_functions.copy()
            for sig in local_signatures {
              body_functions.push(sig)
            }
            stack.push({
              filter: body,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: body_functions,
            })
            let def_frames : Array[CompileDiagnosticFrame] = []
            for i in 0..<defs.length() {
              let def_ = defs[i]
              let def_vars = frame.vars.copy()
              for param in def_.1 {
                def_vars.push(normalize_compile_param_name(param))
              }
              let def_functions = frame.visible_functions.copy()
              for j in 0..<=i {
                def_functions.push(local_signatures[j])
              }
              for sig in compile_def_filter_param_signatures(def_.1) {
                def_functions.push(sig)
              }
              def_frames.push({
                filter: def_.2,
                vars: def_vars,
                labels: frame.labels,
                visible_functions: def_functions,
              })
            }
            for i = def_frames.length() - 1; i >= 0; i = i - 1 {
              stack.push(def_frames[i])
            }
          }
          Pipe(left, right)
          | Comma(left, right)
          | Eq(left, right)
          | Neq(left, right)
          | Lt(left, right)
          | Lte(left, right)
          | Gt(left, right)
          | Gte(left, right)
          | And(left, right)
          | Or(left, right)
          | Add(left, right)
          | Sub(left, right)
          | Mul(left, right)
          | Div(left, right)
          | Mod(left, right)
          | Fallback(left, right) => {
            stack.push({
              filter: right,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
            stack.push({
              filter: left,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
          }
          Array(items) =>
            for i = items.length() - 1; i >= 0; i = i - 1 {
              stack.push({
                filter: items[i],
                vars: frame.vars,
                labels: frame.labels,
                visible_functions: frame.visible_functions,
              })
            }
          Object(items) =>
            for i = items.length() - 1; i >= 0; i = i - 1 {
              stack.push({
                filter: items[i].1,
                vars: frame.vars,
                labels: frame.labels,
                visible_functions: frame.visible_functions,
              })
            }
          Call(name, args) => {
            let arity = args.length()
            if !compile_has_signature(frame.visible_functions, name, arity) &&
              !builtin_signature_supported(name, arity) {
              return Some(UnknownFunction(name, arity))
            }
            for i = args.length() - 1; i >= 0; i = i - 1 {
              stack.push({
                filter: args[i],
                vars: frame.vars,
                labels: frame.labels,
                visible_functions: frame.visible_functions,
              })
            }
          }
          As(value, name, body) => {
            let body_vars = frame.vars.copy()
            body_vars.push(name)
            stack.push({
              filter: body,
              vars: body_vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
            stack.push({
              filter: value,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
          }
          Label(name, body) => {
            let body_labels = frame.labels.copy()
            body_labels.push(name)
            stack.push({
              filter: body,
              vars: frame.vars,
              labels: body_labels,
              visible_functions: frame.visible_functions,
            })
          }
          Try(inner) =>
            stack.push({
              filter: inner,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
          TryCatch(inner, handler) => {
            stack.push({
              filter: handler,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
            stack.push({
              filter: inner,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
          }
          Reduce(source, name, init, update) => {
            let update_vars = frame.vars.copy()
            update_vars.push(name)
            stack.push({
              filter: update,
              vars: update_vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
            stack.push({
              filter: init,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
            stack.push({
              filter: source,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
          }
          Foreach(source, name, init, update, extract) => {
            let update_vars = frame.vars.copy()
            update_vars.push(name)
            stack.push({
              filter: extract,
              vars: update_vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
            stack.push({
              filter: update,
              vars: update_vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
            stack.push({
              filter: init,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
            stack.push({
              filter: source,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
          }
          Not(inner) =>
            stack.push({
              filter: inner,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
          IfElse(cond, then_branch, else_branch) => {
            stack.push({
              filter: else_branch,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
            stack.push({
              filter: then_branch,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
            stack.push({
              filter: cond,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
            })
          }
        }
    }
  }
  None
}

///|
fn compile_char_is_ident(c : Char) -> Bool {
  c is ('a'..<='z' | 'A'..<='Z' | '_' | '0'..<='9')
}

///|
fn compile_char_is_ident_or_colon(c : Char) -> Bool {
  compile_char_is_ident(c) || c == ':'
}

///|
fn compile_char_is_ws(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

///|
fn compile_char_at(input : StringView, offset : Int32) -> Char? {
  if offset >= 0 && offset < input.length() {
    Some(input.unsafe_get(offset).to_int().unsafe_to_char())
  } else {
    None
  }
}

///|
fn compile_token_matches_at(
  input : StringView,
  offset : Int32,
  token : String,
) -> Bool {
  if offset < 0 || offset + token.length() > input.length() {
    return false
  }
  for i in 0..<token.length() {
    if input.unsafe_get(offset + i).to_int() != token.unsafe_get(i).to_int() {
      return false
    }
  }
  true
}

///|
fn compile_skip_ws_forward(input : StringView, offset : Int32) -> Int32 {
  let mut i = offset
  while i < input.length() &&
        compile_char_is_ws(input.unsafe_get(i).to_int().unsafe_to_char()) {
    i += 1
  }
  i
}

///|
fn compile_prev_word_is_def(input : StringView, offset : Int32) -> Bool {
  let mut i = offset - 1
  while i >= 0 &&
        compile_char_is_ws(input.unsafe_get(i).to_int().unsafe_to_char()) {
    i -= 1
  }
  if i < 2 {
    return false
  }
  let start = i - 2
  if input.unsafe_get(start).to_int() != 'd'.to_int() ||
    input.unsafe_get(start + 1).to_int() != 'e'.to_int() ||
    input.unsafe_get(start + 2).to_int() != 'f'.to_int() {
    return false
  }
  if start > 0 {
    let prev = input.unsafe_get(start - 1).to_int().unsafe_to_char()
    if compile_char_is_ident(prev) {
      return false
    }
  }
  true
}

///|
fn compile_find_function_offset(
  input : StringView,
  name : String,
  arity : Int32,
) -> Int32? {
  let mut i = 0
  while i + name.length() <= input.length() {
    if compile_token_matches_at(input, i, name) {
      let prev_ok = match compile_char_at(input, i - 1) {
        Some(c) =>
          !compile_char_is_ident_or_colon(c) && c != '$' && c != '.' && c != '@'
        None => true
      }
      let next_ok = if arity > 0 {
        let after = compile_skip_ws_forward(input, i + name.length())
        compile_char_at(input, after) is Some('(')
      } else {
        match compile_char_at(input, i + name.length()) {
          Some(c) => !compile_char_is_ident_or_colon(c) && c != '('
          None => true
        }
      }
      if prev_ok && next_ok && !compile_prev_word_is_def(input, i) {
        return Some(i)
      }
    }
    i += 1
  }
  None
}

///|
fn compile_find_variable_offset(input : StringView, name : String) -> Int32? {
  let token = "$" + name
  let mut i = 0
  while i + token.length() <= input.length() {
    if compile_token_matches_at(input, i, token) {
      let prev_ok = match compile_char_at(input, i - 1) {
        Some(c) => !compile_char_is_ident_or_colon(c) && c != '$'
        None => true
      }
      let next_ok = match compile_char_at(input, i + token.length()) {
        Some(c) => !compile_char_is_ident_or_colon(c)
        None => true
      }
      if prev_ok && next_ok {
        return Some(i)
      }
    }
    i += 1
  }
  None
}

///|
fn compile_find_label_offset(input : StringView, name : String) -> Int32? {
  let keyword = "break"
  let token = "$" + name
  let mut i = 0
  while i + keyword.length() <= input.length() {
    if compile_token_matches_at(input, i, keyword) {
      let prev_ok = match compile_char_at(input, i - 1) {
        Some(c) => !compile_char_is_ident_or_colon(c)
        None => true
      }
      let after_keyword = i + keyword.length()
      let next_ok = match compile_char_at(input, after_keyword) {
        Some(c) => !compile_char_is_ident(c)
        None => false
      }
      if prev_ok && next_ok {
        let dollar = compile_skip_ws_forward(input, after_keyword)
        if compile_token_matches_at(input, dollar, token) {
          let end_ok = match compile_char_at(input, dollar + token.length()) {
            Some(c) => !compile_char_is_ident_or_colon(c)
            None => true
          }
          if end_ok {
            return Some(i)
          }
        }
      }
    }
    i += 1
  }
  None
}

///|
fn compile_has_signature(
  signatures : Array[(String, Int32)],
  name : String,
  arity : Int32,
) -> Bool {
  for sig in signatures {
    if sig.0 == name && sig.1 == arity {
      return true
    }
  }
  false
}

///|
fn compile_scope_signatures(
  defs : Array[(String, Array[String], Filter)],
) -> Array[(String, Int32)] {
  let out = []
  for def_ in defs {
    out.push((def_.0, def_.1.length()))
  }
  out
}

///|
fn validate_filter_compile_diagnostics_with_vars(
  filter : Filter,
  input : StringView,
  vars : Array[String],
) -> Unit raise FilterError {
  match compile_first_diagnostic(filter, vars, []) {
    Some(UnknownVariable(name)) => {
      let offset = match compile_find_variable_offset(input, name) {
        Some(i) => i
        None => 0
      }
      raise Diagnostics([
        "$" + name + " is not defined " + filter_position_suffix(input, offset),
      ])
    }
    Some(UndefinedLabel(name)) => {
      let offset = match compile_find_label_offset(input, name) {
        Some(i) => i
        None => 0
      }
      raise Diagnostics([
        "$*label-" +
        name +
        " is not defined " +
        filter_position_suffix(input, offset),
      ])
    }
    Some(UnknownFunction(name, arity)) => {
      let offset = match compile_find_function_offset(input, name, arity) {
        Some(i) => i
        None => 0
      }
      raise Diagnostics([
        name +
        "/" +
        arity.to_string() +
        " is not defined " +
        filter_position_suffix(input, offset),
      ])
    }
    None => ()
  }
}

///|
pub fn validate_filter_compile_diagnostics(
  filter : Filter,
  input : StringView,
) -> Unit raise FilterError {
  validate_filter_compile_diagnostics_with_vars(filter, input, [])
}
