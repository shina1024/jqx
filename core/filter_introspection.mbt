///|
/// Returns true when `filter` references the stream builtins `input` or
/// `inputs` without shadowing them. Hosts use this to decide whether an
/// incremental input session can execute values as they arrive or must buffer
/// until EOF so `input`/`inputs` can pull later values.
pub fn filter_reads_input(filter : Filter) -> Bool {
  let stack : Array[(Filter, Map[String, Bool])] = [(filter, Map([]))]
  while stack.length() > 0 {
    let (current, shadowed) = stack.pop().unwrap()
    match current {
      Builtin(name) =>
        if (name == "input" || name == "inputs") && !shadowed.contains(name) {
          return true
        }
      Call(name, args) => {
        if (name == "input" || name == "inputs") &&
          args.length() == 0 &&
          !shadowed.contains(name) {
          return true
        }
        for arg in args {
          stack.push((arg, shadowed))
        }
      }
      Scope(defs, body) => {
        let local_shadowed = shadowed.copy()
        for def_ in defs {
          if def_.1.length() == 0 {
            local_shadowed[def_.0] = true
          }
        }
        for def_ in defs {
          let def_shadowed = local_shadowed.copy()
          for param in def_.1 {
            def_shadowed[param] = true
          }
          stack.push((def_.2, def_shadowed))
        }
        stack.push((body, local_shadowed))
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
        stack.push((left, shadowed))
        stack.push((right, shadowed))
      }
      As(value, _, body) => {
        stack.push((value, shadowed))
        stack.push((body, shadowed))
      }
      Label(_, body) | Not(body) | Try(body) => stack.push((body, shadowed))
      TryCatch(inner, handler) => {
        stack.push((inner, shadowed))
        stack.push((handler, shadowed))
      }
      Reduce(source, _, init, update) => {
        stack.push((source, shadowed))
        stack.push((init, shadowed))
        stack.push((update, shadowed))
      }
      Foreach(source, _, init, update, extract) => {
        stack.push((source, shadowed))
        stack.push((init, shadowed))
        stack.push((update, shadowed))
        stack.push((extract, shadowed))
      }
      IfElse(cond, then_branch, else_branch) => {
        stack.push((cond, shadowed))
        stack.push((then_branch, shadowed))
        stack.push((else_branch, shadowed))
      }
      Array(items) =>
        for item in items {
          stack.push((item, shadowed))
        }
      Object(items) =>
        for kv in items {
          stack.push((kv.1, shadowed))
        }
      _ => ()
    }
  }
  false
}

///|
/// Returns true when `filter` mentions `input` or `inputs` anywhere, ignoring
/// shadowing. The evaluator uses this as a cheap routing check to decide
/// whether a filter must run through the streaming prefix evaluator so pulled
/// values are not materialized before downstream stages.
fn filter_mentions_input(filter : Filter) -> Bool {
  match filter {
    Builtin(name) => name == "input" || name == "inputs"
    Call(name, args) => {
      if (name == "input" || name == "inputs") && args.length() == 0 {
        return true
      }
      for arg in args {
        if filter_mentions_input(arg) {
          return true
        }
      }
      false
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
    | Fallback(left, right) =>
      filter_mentions_input(left) || filter_mentions_input(right)
    As(value, _, body) =>
      filter_mentions_input(value) || filter_mentions_input(body)
    Label(_, body) | Not(body) | Try(body) => filter_mentions_input(body)
    TryCatch(inner, handler) =>
      filter_mentions_input(inner) || filter_mentions_input(handler)
    Reduce(source, _, init, update) =>
      filter_mentions_input(source) ||
      filter_mentions_input(init) ||
      filter_mentions_input(update)
    Foreach(source, _, init, update, extract) =>
      filter_mentions_input(source) ||
      filter_mentions_input(init) ||
      filter_mentions_input(update) ||
      filter_mentions_input(extract)
    IfElse(cond, then_branch, else_branch) =>
      filter_mentions_input(cond) ||
      filter_mentions_input(then_branch) ||
      filter_mentions_input(else_branch)
    Scope(defs, body) => {
      for def_ in defs {
        if filter_mentions_input(def_.2) {
          return true
        }
      }
      filter_mentions_input(body)
    }
    Array(items) => {
      for item in items {
        if filter_mentions_input(item) {
          return true
        }
      }
      false
    }
    Object(items) => {
      for kv in items {
        if filter_mentions_input(kv.1) {
          return true
        }
      }
      false
    }
    _ => false
  }
}
