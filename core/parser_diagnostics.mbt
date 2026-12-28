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
priv struct DefSourceDecl {
  start : Int32
  name : String
  arity : Int32
  body_start : Int32
  body_end : Int32
}

///|
priv struct CompileDiagnosticEntry {
  diagnostic : CompileDiagnostic
  source_start : Int32
  source_end : Int32
}

///|
priv struct CompileDiagFrame {
  filter : Filter
  vars : Array[String]
  labels : Array[String]
  visible_functions : Array[(String, Int32)]
  source_start : Int32
  source_end : Int32
}

///|
fn compile_skip_filter_string(input : StringView, start : Int32) -> Int32 {
  let len = input.length()
  let mut i = start + 1
  while i < len {
    let ch = input.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '\\' {
      i += 2
    } else if ch == '"' {
      return i + 1
    } else {
      i += 1
    }
  }
  len
}

///|
fn compile_mark_string_mask(
  input : StringView,
  start : Int32,
  mask : Array[Bool],
) -> Int32 {
  let len = input.length()
  mask[start] = false
  let mut i = start + 1
  while i < len {
    let ch = input.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '\\' {
      mask[i] = false
      if i + 1 >= len {
        return len
      }
      let next = input.unsafe_get(i + 1).to_int().unsafe_to_char()
      if next == '(' {
        mask[i + 1] = false
        let mut j = i + 2
        let mut depth = 1
        while j < len && depth > 0 {
          let inner = input.unsafe_get(j).to_int().unsafe_to_char()
          if inner == '"' {
            j = compile_mark_string_mask(input, j, mask)
          } else {
            mask[j] = true
            if inner == '(' {
              depth += 1
            } else if inner == ')' {
              depth -= 1
            }
            j += 1
          }
        }
        i = j
        continue
      } else {
        mask[i + 1] = false
        i += 2
        continue
      }
    } else if ch == '"' {
      mask[i] = false
      return i + 1
    } else {
      mask[i] = false
      i += 1
    }
  }
  len
}

///|
fn compile_build_code_mask(input : StringView) -> Array[Bool] {
  let len = input.length()
  let mask = Array::make(len, true)
  let mut i = 0
  while i < len {
    let ch = input.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '"' {
      i = compile_mark_string_mask(input, i, mask)
    } else if ch == '#' {
      while i < len && input.unsafe_get(i).to_int().unsafe_to_char() != '\n' {
        mask[i] = false
        i += 1
      }
    } else {
      i += 1
    }
  }
  mask
}

///|
fn compile_parse_def_decl(
  input : StringView,
  def_start : Int32,
  end : Int32,
) -> DefSourceDecl? {
  let len = input.length()
  let mut i = def_start + 3
  while i < end &&
        compile_char_is_ws(input.unsafe_get(i).to_int().unsafe_to_char()) {
    i += 1
  }
  let name_start = i
  while i < end {
    let ch = input.unsafe_get(i).to_int().unsafe_to_char()
    if compile_char_is_ident(ch) {
      i += 1
    } else if ch == ':' &&
      i + 1 < end &&
      input.unsafe_get(i + 1).to_int().unsafe_to_char() == ':' {
      i += 2
    } else {
      break
    }
  }
  if i == name_start {
    return None
  }
  let name = input.exact_view(start=name_start, end=i).to_owned()
  while i < end &&
        compile_char_is_ws(input.unsafe_get(i).to_int().unsafe_to_char()) {
    i += 1
  }
  let mut arity = 0
  if i < end && input.unsafe_get(i).to_int().unsafe_to_char() == '(' {
    let mut depth = 1
    let mut semicolons = 0
    let mut has_param = false
    i += 1
    while i < end && depth > 0 {
      let ch = input.unsafe_get(i).to_int().unsafe_to_char()
      if ch == '(' {
        depth += 1
      } else if ch == ')' {
        depth -= 1
      } else if depth == 1 && ch == ';' {
        semicolons += 1
      } else if depth == 1 && !compile_char_is_ws(ch) && ch != ';' {
        has_param = true
      }
      i += 1
    }
    if has_param {
      arity = semicolons + 1
    }
  }
  while i < end &&
        compile_char_is_ws(input.unsafe_get(i).to_int().unsafe_to_char()) {
    i += 1
  }
  if i >= end || input.unsafe_get(i).to_int().unsafe_to_char() != ':' {
    return None
  }
  i += 1
  while i < end &&
        compile_char_is_ws(input.unsafe_get(i).to_int().unsafe_to_char()) {
    i += 1
  }
  let body_start = i
  let mut paren_depth = 0
  let mut bracket_depth = 0
  let mut brace_depth = 0
  let mut nested_def_depth = 0
  let mut body_end = end
  while i < end {
    let ch = input.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '"' {
      i = compile_skip_filter_string(input, i)
      continue
    }
    if ch == '#' {
      while i < end && input.unsafe_get(i).to_int().unsafe_to_char() != '\n' {
        i += 1
      }
      continue
    }
    if ch == '(' {
      paren_depth += 1
    } else if ch == ')' {
      if paren_depth > 0 {
        paren_depth -= 1
      }
    } else if ch == '[' {
      bracket_depth += 1
    } else if ch == ']' {
      if bracket_depth > 0 {
        bracket_depth -= 1
      }
    } else if ch == '{' {
      brace_depth += 1
    } else if ch == '}' {
      if brace_depth > 0 {
        brace_depth -= 1
      }
    }
    if paren_depth == 0 && bracket_depth == 0 && brace_depth == 0 {
      if ch == 'd' && compile_token_matches_at(input, i, "def") {
        let prev_ok = match compile_char_at(input, i - 1) {
          Some(c) => !compile_char_is_ident(c) && c != '$' && c != '.'
          None => true
        }
        let next_ok = match compile_char_at(input, i + 3) {
          Some(c) => !compile_char_is_ident(c)
          None => true
        }
        if prev_ok && next_ok {
          nested_def_depth += 1
          i += 3
          continue
        }
      }
      if ch == ';' {
        if nested_def_depth > 0 {
          nested_def_depth -= 1
        } else {
          body_end = i
          break
        }
      }
    }
    i += 1
  }
  ignore(len)
  Some({ start: def_start, name, arity, body_start, body_end, })
}

///|
fn compile_collect_def_decls_in_range(
  input : StringView,
  start : Int32,
  end : Int32,
  out : Array[DefSourceDecl],
) -> Unit {
  let mut i = start
  while i < end {
    let ch = input.unsafe_get(i).to_int().unsafe_to_char()
    if ch == '"' {
      i = compile_skip_filter_string(input, i)
      continue
    }
    if ch == '#' {
      while i < end && input.unsafe_get(i).to_int().unsafe_to_char() != '\n' {
        i += 1
      }
      continue
    }
    if ch == 'd' && compile_token_matches_at(input, i, "def") {
      let prev_ok = match compile_char_at(input, i - 1) {
        Some(c) => !compile_char_is_ident(c) && c != '$' && c != '.'
        None => true
      }
      let next_ok = match compile_char_at(input, i + 3) {
        Some(c) => !compile_char_is_ident(c)
        None => true
      }
      if prev_ok && next_ok {
        match compile_parse_def_decl(input, i, end) {
          Some(decl) => {
            out.push(decl)
            compile_collect_def_decls_in_range(
              input,
              decl.body_start,
              decl.body_end,
              out,
            )
            i = if decl.body_end < end { decl.body_end + 1 } else { end }
            continue
          }
          None => ()
        }
      }
    }
    i += 1
  }
}

///|
fn compile_collect_def_decls(input : StringView) -> Array[DefSourceDecl] {
  let out : Array[DefSourceDecl] = []
  compile_collect_def_decls_in_range(input, 0, input.length(), out)
  out
}

///|
fn compile_find_def_decl(
  decls : Array[DefSourceDecl],
  name : String,
  arity : Int32,
  search_start : Int32,
  range_end : Int32,
) -> DefSourceDecl? {
  for decl in decls {
    if decl.start >= search_start &&
      decl.start < range_end &&
      decl.name == name &&
      decl.arity == arity {
      return Some(decl)
    }
  }
  None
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
fn compile_find_local_def_index(
  sigs : Array[(String, Int32)],
  name : String,
  arity : Int32,
) -> Int32? {
  for i in 0..<sigs.length() {
    let idx = sigs.length() - 1 - i
    if sigs[idx].0 == name && sigs[idx].1 == arity {
      return Some(idx)
    }
  }
  None
}

///|
fn compile_mark_reachable(
  filter : Filter,
  vars : Array[String],
  labels : Array[String],
  visible_functions : Array[(String, Int32)],
  local_sigs : Array[(String, Int32)],
  reachable : Array[Bool],
) -> Unit {
  let stack : Array[CompileDiagnosticFrame] = [
    { filter, vars, labels, visible_functions, },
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
          | SliceOpt(_, _)
          | Var(_)
          | Break(_) => ()
          Builtin(name) =>
            if compile_has_signature(frame.visible_functions, name, 0) {
              match compile_find_local_def_index(local_sigs, name, 0) {
                Some(idx) => reachable[idx] = true
                None => ()
              }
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
            for i = defs.length() - 1; i >= 0; i = i - 1 {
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
              stack.push({
                filter: def_.2,
                vars: def_vars,
                labels: frame.labels,
                visible_functions: def_functions,
              })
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
            let visible = compile_has_signature(
              frame.visible_functions,
              name,
              arity,
            )
            let builtin = builtin_signature_supported(name, arity)
            if visible || builtin {
              if visible {
                match compile_find_local_def_index(local_sigs, name, arity) {
                  Some(idx) => reachable[idx] = true
                  None => ()
                }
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
          TryCatchNoBreak(inner, handler) => {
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
}

///|
fn compile_collect_with_mode(
  filter : Filter,
  vars : Array[String],
  labels : Array[String],
  visible_functions : Array[(String, Int32)],
  collect_defs : Bool,
  decls : Array[DefSourceDecl],
  source_start : Int32,
  source_end : Int32,
) -> Array[CompileDiagnosticEntry] {
  let out : Array[CompileDiagnosticEntry] = []
  let stack : Array[CompileDiagFrame] = [
    { filter, vars, labels, visible_functions, source_start, source_end, },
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
              out.push({
                diagnostic: UnknownFunction(name, 0),
                source_start: frame.source_start,
                source_end: frame.source_end,
              })
            }
          Var(name) =>
            if !frame.vars.contains(name) && !is_compile_special_variable(name) {
              out.push({
                diagnostic: UnknownVariable(name),
                source_start: frame.source_start,
                source_end: frame.source_end,
              })
            }
          Break(name) =>
            if !frame.labels.contains(name) {
              out.push({
                diagnostic: UndefinedLabel(name),
                source_start: frame.source_start,
                source_end: frame.source_end,
              })
            }
          Scope(defs, body) => {
            let local_signatures = compile_scope_signatures(defs)
            let body_functions = frame.visible_functions.copy()
            for sig in local_signatures {
              body_functions.push(sig)
            }
            let mut search = frame.source_start
            let def_ranges : Array[(Int32, Int32)?] = []
            for def_ in defs {
              match
                compile_find_def_decl(
                  decls,
                  def_.0,
                  def_.1.length(),
                  search,
                  frame.source_end,
                ) {
                Some(decl) => {
                  def_ranges.push(Some((decl.body_start, decl.body_end)))
                  search = if decl.body_end < frame.source_end {
                    decl.body_end + 1
                  } else {
                    frame.source_end
                  }
                }
                None => def_ranges.push(None)
              }
            }
            let body_start = search
            if !collect_defs {
              let body_diags = compile_collect_with_mode(
                body,
                frame.vars,
                frame.labels,
                body_functions,
                false,
                decls,
                body_start,
                frame.source_end,
              )
              for diag in body_diags {
                out.push(diag)
              }
            } else {
              let reachable = Array::make(defs.length(), false)
              compile_mark_reachable(
                body,
                frame.vars,
                frame.labels,
                body_functions,
                local_signatures,
                reachable,
              )
              let scanned = Array::make(defs.length(), false)
              let mut changed = true
              while changed {
                changed = false
                for i in 0..<defs.length() {
                  if reachable[i] && !scanned[i] {
                    scanned[i] = true
                    changed = true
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
                    compile_mark_reachable(
                      def_.2,
                      def_vars,
                      frame.labels,
                      def_functions,
                      local_signatures,
                      reachable,
                    )
                  }
                }
              }
              for i in 0..<defs.length() {
                if reachable[i] {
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
                  let (def_start, def_end) = match def_ranges[i] {
                    Some(range) => range
                    None => (frame.source_start, frame.source_end)
                  }
                  let def_diags = compile_collect_entries(
                    def_.2,
                    def_vars,
                    frame.labels,
                    def_functions,
                    decls,
                    def_start,
                    def_end,
                  )
                  for diag in def_diags {
                    out.push(diag)
                  }
                }
              }
              let nested_diags = compile_collect_with_mode(
                body,
                frame.vars,
                frame.labels,
                body_functions,
                true,
                decls,
                body_start,
                frame.source_end,
              )
              for diag in nested_diags {
                out.push(diag)
              }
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
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
            stack.push({
              filter: left,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
          }
          Array(items) =>
            for i = items.length() - 1; i >= 0; i = i - 1 {
              stack.push({
                filter: items[i],
                vars: frame.vars,
                labels: frame.labels,
                visible_functions: frame.visible_functions,
                source_start: frame.source_start,
                source_end: frame.source_end,
              })
            }
          Object(items) =>
            for i = items.length() - 1; i >= 0; i = i - 1 {
              stack.push({
                filter: items[i].1,
                vars: frame.vars,
                labels: frame.labels,
                visible_functions: frame.visible_functions,
                source_start: frame.source_start,
                source_end: frame.source_end,
              })
            }
          Call(name, args) => {
            let arity = args.length()
            if !compile_has_signature(frame.visible_functions, name, arity) &&
              !builtin_signature_supported(name, arity) {
              out.push({
                diagnostic: UnknownFunction(name, arity),
                source_start: frame.source_start,
                source_end: frame.source_end,
              })
            } else {
              for i = args.length() - 1; i >= 0; i = i - 1 {
                stack.push({
                  filter: args[i],
                  vars: frame.vars,
                  labels: frame.labels,
                  visible_functions: frame.visible_functions,
                  source_start: frame.source_start,
                  source_end: frame.source_end,
                })
              }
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
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
            stack.push({
              filter: value,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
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
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
          }
          Try(inner) =>
            stack.push({
              filter: inner,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
          TryCatch(inner, handler) => {
            stack.push({
              filter: handler,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
            stack.push({
              filter: inner,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
          }
          TryCatchNoBreak(inner, handler) => {
            stack.push({
              filter: handler,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
            stack.push({
              filter: inner,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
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
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
            stack.push({
              filter: init,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
            stack.push({
              filter: source,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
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
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
            stack.push({
              filter: update,
              vars: update_vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
            stack.push({
              filter: init,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
            stack.push({
              filter: source,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
          }
          Not(inner) =>
            stack.push({
              filter: inner,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
          IfElse(cond, then_branch, else_branch) => {
            stack.push({
              filter: else_branch,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
            stack.push({
              filter: then_branch,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
            stack.push({
              filter: cond,
              vars: frame.vars,
              labels: frame.labels,
              visible_functions: frame.visible_functions,
              source_start: frame.source_start,
              source_end: frame.source_end,
            })
          }
        }
    }
  }
  out
}

///|
fn compile_collect_entries(
  filter : Filter,
  vars : Array[String],
  labels : Array[String],
  visible_functions : Array[(String, Int32)],
  decls : Array[DefSourceDecl],
  source_start : Int32,
  source_end : Int32,
) -> Array[CompileDiagnosticEntry] {
  let main_diags = compile_collect_with_mode(
    filter, vars, labels, visible_functions, false, decls, source_start, source_end,
  )
  if main_diags.length() > 0 {
    main_diags
  } else {
    compile_collect_with_mode(
      filter, vars, labels, visible_functions, true, decls, source_start, source_end,
    )
  }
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
  while i < input.length() {
    let ch = input.unsafe_get(i).to_int().unsafe_to_char()
    if compile_char_is_ws(ch) {
      i += 1
    } else if ch == '#' {
      i += 1
      while i < input.length() &&
            input.unsafe_get(i).to_int().unsafe_to_char() != '\n' {
        i += 1
      }
    } else {
      break
    }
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
fn compile_find_function_offsets(
  input : StringView,
  name : String,
  arity : Int32,
  mask? : Array[Bool],
) -> Array[Int32] {
  let code_mask = match mask {
    Some(value) => value
    None => compile_build_code_mask(input)
  }
  let out : Array[Int32] = []
  let mut i = 0
  while i + name.length() <= input.length() {
    if code_mask[i] && compile_token_matches_at(input, i, name) {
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
        out.push(i)
      }
    }
    i += 1
  }
  out
}

///|
fn compile_find_variable_offsets(
  input : StringView,
  name : String,
  mask? : Array[Bool],
) -> Array[Int32] {
  let code_mask = match mask {
    Some(value) => value
    None => compile_build_code_mask(input)
  }
  let out : Array[Int32] = []
  let token = "$" + name
  let mut i = 0
  while i + token.length() <= input.length() {
    if code_mask[i] && compile_token_matches_at(input, i, token) {
      let prev_ok = match compile_char_at(input, i - 1) {
        Some(c) => !compile_char_is_ident_or_colon(c) && c != '$'
        None => true
      }
      let next_ok = match compile_char_at(input, i + token.length()) {
        Some(c) => !compile_char_is_ident(c)
        None => true
      }
      if prev_ok && next_ok {
        out.push(i)
      }
    }
    i += 1
  }
  out
}

///|
fn compile_find_label_offsets(
  input : StringView,
  name : String,
  mask? : Array[Bool],
) -> Array[Int32] {
  let code_mask = match mask {
    Some(value) => value
    None => compile_build_code_mask(input)
  }
  let out : Array[Int32] = []
  let keyword = "break"
  let token = "$" + name
  let mut i = 0
  while i + keyword.length() <= input.length() {
    if code_mask[i] && compile_token_matches_at(input, i, keyword) {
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
            out.push(i)
          }
        }
      }
    }
    i += 1
  }
  out
}

///|
fn compile_next_occurrence_offset(
  offsets : Array[Int32],
  cursors : Map[String, Int32],
  key : String,
) -> Int32 {
  let index = match cursors.get(key) {
    Some(value) => value
    None => 0
  }
  cursors[key] = index + 1
  if index < offsets.length() {
    offsets[index]
  } else if offsets.length() > 0 {
    offsets[offsets.length() - 1]
  } else {
    0
  }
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
fn compile_offsets_in_range(
  offsets : Array[Int32],
  start : Int32,
  end : Int32,
) -> Array[Int32] {
  let out : Array[Int32] = []
  for offset in offsets {
    if offset >= start && offset < end {
      out.push(offset)
    }
  }
  out
}

///|
fn validate_filter_compile_diagnostics_with_vars(
  filter : Filter,
  input : StringView,
  vars : Array[String],
) -> Unit raise FilterError {
  let decls = compile_collect_def_decls(input)
  let entries = compile_collect_entries(
    filter,
    vars,
    [],
    [],
    decls,
    0,
    input.length(),
  )
  if entries.length() == 0 {
    return
  }
  let cursors : Map[String, Int32] = Map([])
  let lines : Array[Diagnostic] = []
  let mask = compile_build_code_mask(input)
  for entry in entries {
    let range_key = ":" +
      entry.source_start.to_string() +
      ":" +
      entry.source_end.to_string()
    match entry.diagnostic {
      UnknownVariable(name) => {
        let all_offsets = compile_find_variable_offsets(input, name, mask~)
        let scoped = compile_offsets_in_range(
          all_offsets,
          entry.source_start,
          entry.source_end,
        )
        let offsets = if scoped.length() > 0 { scoped } else { all_offsets }
        let offset = compile_next_occurrence_offset(
          offsets,
          cursors,
          "v:" + name + range_key,
        )
        lines.push(diagnostic_at(input, offset, "$" + name + " is not defined"))
      }
      UndefinedLabel(name) => {
        let all_offsets = compile_find_label_offsets(input, name, mask~)
        let scoped = compile_offsets_in_range(
          all_offsets,
          entry.source_start,
          entry.source_end,
        )
        let offsets = if scoped.length() > 0 { scoped } else { all_offsets }
        let offset = compile_next_occurrence_offset(
          offsets,
          cursors,
          "l:" + name + range_key,
        )
        lines.push(
          diagnostic_at(input, offset, "$*label-" + name + " is not defined"),
        )
      }
      UnknownFunction(name, arity) => {
        let all_offsets = compile_find_function_offsets(
          input,
          name,
          arity,
          mask~,
        )
        let scoped = compile_offsets_in_range(
          all_offsets,
          entry.source_start,
          entry.source_end,
        )
        let offsets = if scoped.length() > 0 { scoped } else { all_offsets }
        let offset = compile_next_occurrence_offset(
          offsets,
          cursors,
          "f:" + name + "/" + arity.to_string() + range_key,
        )
        lines.push(
          diagnostic_at(
            input,
            offset,
            name + "/" + arity.to_string() + " is not defined",
          ),
        )
      }
    }
  }
  raise Diagnostics(lines)
}

///|
pub fn validate_filter_compile_diagnostics(
  filter : Filter,
  input : StringView,
) -> Unit raise FilterError {
  validate_filter_compile_diagnostics_with_vars(filter, input, [])
}
