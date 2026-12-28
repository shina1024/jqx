///|
priv enum Inst {
  Char(RecharSet)
  GraphemeCluster
  Assert(AssertionKind)
  Save(Int32)
  Backref(ReadOnlyArray[Int32], Bool)
  BackrefLevel(ReadOnlyArray[Int32], Int32, Bool)
  Call(Int32)
  ConditionalRef(ReadOnlyArray[Int32], Int32, Int32)
  ConditionalRefLevel(ReadOnlyArray[Int32], Int32, Int32, Int32)
  Conditional(Int32, Int32, Int32)
  Absent(Int32)
  AbsentExpr(Int32, Int32)
  AbsentStopper(Int32)
  RangeClear
  Split(Int32, Int32)
  Jump(Int32)
  Lookahead(Bool, Int32)
  Lookbehind(Bool, Int32)
  Atomic(Int32)
  Repeat(Int32, Int32, Int32, Bool, Bool)
  Keep
  Fail
  Match
}

///|
pub struct CompiledRegex {
  priv programs : Array[ReadOnlyArray[Inst]]
  priv main_id : Int32
  group_names : ReadOnlyArray[String?]
  priv group_count : Int32
  priv word : RecharSet
  priv has_level : Bool
}

///|
pub fn CompiledRegex::group_names(
  self : CompiledRegex,
) -> ReadOnlyArray[String?] {
  self.group_names
}

///|
priv struct Compiler {
  programs : Array[ReadOnlyArray[Inst]]
  called_groups : Array[Bool]
}

///|
fn Compiler::new(
  program_count : Int32,
  called_groups : Array[Bool],
) -> Compiler {
  let programs : Array[ReadOnlyArray[Inst]] = []
  let mut i = 0
  while i < program_count {
    programs.push(ReadOnlyArray::from_array([]))
    i += 1
  }
  { programs, called_groups, }
}

///|
fn compile_node(compiler : Compiler, node : Node, out : Array[Inst]) -> Unit {
  match node {
    Empty => ()
    Fail => out.push(Fail)
    Char(set) | Literal(set, _) => out.push(Char(set))
    Sequence(parts) =>
      for part in parts {
        compile_node(compiler, part, out)
      }
    Alternation(parts) =>
      if parts.length() == 0 {
        out.push(Fail)
      } else {
        let end_jumps : Array[Int32] = []
        let mut i = 0
        while i < parts.length() {
          if i == parts.length() - 1 {
            compile_node(compiler, parts[i], out)
          } else {
            let split_idx = out.length()
            out.push(Split(0, 0))
            let branch_start = out.length()
            compile_node(compiler, parts[i], out)
            let jump_idx = out.length()
            out.push(Jump(0))
            let next_start = out.length()
            out[split_idx] = Split(branch_start, next_start)
            end_jumps.push(jump_idx)
          }
          i += 1
        }
        let end_pc = out.length()
        for jump_idx in end_jumps {
          out[jump_idx] = Jump(end_pc)
        }
      }
    Quantifier(q, body) => {
      let sub = compile_sub(compiler, body)
      let max = match q.max {
        Some(max) => max
        None => -1
      }
      let greedy = match q.mode {
        NonGreedy => false
        _ => true
      }
      let possessive = match q.mode {
        Possessive => true
        _ => false
      }
      out.push(Repeat(sub, q.min, max, greedy, possessive))
    }
    Capture(index, _, body) =>
      if index > 0 &&
        index < compiler.called_groups.length() &&
        compiler.called_groups[index] {
        out.push(Call(index))
      } else {
        out.push(Save(index * 2))
        compile_node(compiler, body, out)
        out.push(Save(index * 2 + 1))
      }
    Assertion(kind) => out.push(Assert(kind))
    GraphemeCluster => out.push(GraphemeCluster)
    Backref(groups, caseless) => out.push(Backref(groups, caseless))
    BackrefLevel(groups, level, caseless) =>
      out.push(BackrefLevel(groups, level, caseless))
    Subroutine(index) => out.push(Call(index))
    ConditionalRef(groups, then_node, else_node) => {
      let then_id = compile_sub(compiler, then_node)
      let else_id = compile_sub(compiler, else_node)
      out.push(ConditionalRef(groups, then_id, else_id))
    }
    ConditionalRefLevel(groups, level, then_node, else_node) => {
      let then_id = compile_sub(compiler, then_node)
      let else_id = compile_sub(compiler, else_node)
      out.push(ConditionalRefLevel(groups, level, then_id, else_id))
    }
    Conditional(condition, then_node, else_node) => {
      let condition_id = compile_sub(compiler, condition)
      let then_id = compile_sub(compiler, then_node)
      let else_id = compile_sub(compiler, else_node)
      out.push(Conditional(condition_id, then_id, else_id))
    }
    Absent(body) => {
      let sub = compile_sub(compiler, body)
      out.push(Absent(sub))
    }
    AbsentExpr(absent, expr) => {
      let absent_id = compile_sub(compiler, absent)
      let expr_id = compile_sub(compiler, expr)
      out.push(AbsentExpr(absent_id, expr_id))
    }
    AbsentStopper(absent) => {
      let absent_id = compile_sub(compiler, absent)
      out.push(AbsentStopper(absent_id))
    }
    RangeClear => out.push(RangeClear)
    Lookahead(negative, body) => {
      let sub = compile_sub(compiler, body)
      out.push(Lookahead(negative, sub))
    }
    Lookbehind(negative, body) => {
      let sub = compile_sub(compiler, body)
      out.push(Lookbehind(negative, sub))
    }
    Atomic(body) => {
      let sub = compile_sub(compiler, body)
      out.push(Atomic(sub))
    }
    Keep => out.push(Keep)
    BackrefNumber(_, _, _) | SubroutineNumber(_, _) | SubroutineName(_) =>
      panic()
  }
}

///|
fn compile_sub(compiler : Compiler, node : Node) -> Int32 {
  let out : Array[Inst] = []
  compile_node(compiler, node, out)
  out.push(Match)
  let id = compiler.programs.length()
  compiler.programs.push(ReadOnlyArray::from_array(out))
  id
}

///|
fn collect_group_nodes(node : Node, groups : Array[Node?]) -> Unit {
  match node {
    Empty
    | Fail
    | Char(_)
    | Literal(_, _)
    | Assertion(_)
    | GraphemeCluster
    | BackrefNumber(_, _, _)
    | Backref(_, _)
    | BackrefLevel(_, _, _)
    | Subroutine(_)
    | SubroutineNumber(_, _)
    | SubroutineName(_)
    | Keep => ()
    Sequence(parts) | Alternation(parts) =>
      for part in parts {
        collect_group_nodes(part, groups)
      }
    Quantifier(_, inner) => collect_group_nodes(inner, groups)
    Capture(index, _, inner) => {
      if index >= 0 && index < groups.length() {
        groups[index] = Some(node)
      }
      collect_group_nodes(inner, groups)
    }
    ConditionalRef(_, then_node, else_node) => {
      collect_group_nodes(then_node, groups)
      collect_group_nodes(else_node, groups)
    }
    ConditionalRefLevel(_, _, then_node, else_node) => {
      collect_group_nodes(then_node, groups)
      collect_group_nodes(else_node, groups)
    }
    Conditional(condition, then_node, else_node) => {
      collect_group_nodes(condition, groups)
      collect_group_nodes(then_node, groups)
      collect_group_nodes(else_node, groups)
    }
    Absent(inner)
    | AbsentStopper(inner)
    | Lookahead(_, inner)
    | Lookbehind(_, inner)
    | Atomic(inner) => collect_group_nodes(inner, groups)
    AbsentExpr(absent, expr) => {
      collect_group_nodes(absent, groups)
      collect_group_nodes(expr, groups)
    }
    RangeClear => ()
  }
}

///|
const RECURSION_EXIST : Int32 = 1

///|
const RECURSION_MUST : Int32 = 2

///|
const RECURSION_INFINITE : Int32 = 4

///|
const MIN_LEN_CAP : Int32 = 1_000_000

///|
fn min_len_add(a : Int32, b : Int32) -> Int32 {
  if a >= MIN_LEN_CAP - b {
    MIN_LEN_CAP
  } else {
    a + b
  }
}

///|
fn min_len_mul(n : Int32, a : Int32) -> Int32 {
  if n == 0 || a == 0 {
    0
  } else if a >= MIN_LEN_CAP / n {
    MIN_LEN_CAP
  } else {
    a * n
  }
}

///|
fn int_array_has(arr : Array[Int32], value : Int32) -> Bool {
  for item in arr {
    if item == value {
      return true
    }
  }
  false
}

///|
fn recursion_group_body(
  index : Int32,
  main_ast : Node,
  group_nodes : Array[Node?],
) -> Node? {
  if index == 0 {
    Some(main_ast)
  } else if index >= 0 && index < group_nodes.length() {
    match group_nodes[index] {
      Some(Capture(_, _, inner)) => Some(inner)
      Some(other) => Some(other)
      None => None
    }
  } else {
    None
  }
}

///|
fn recursion_min_len(
  node : Node,
  main_ast : Node,
  group_nodes : Array[Node?],
  active : Array[Int32],
) -> Int32 {
  match node {
    Empty | Fail | Assertion(_) | Keep | Lookahead(_, _) | Lookbehind(_, _) => 0
    Char(_) | Literal(_, _) | GraphemeCluster => 1
    Sequence(parts) => {
      let mut total = 0
      for part in parts {
        total = min_len_add(
          total,
          recursion_min_len(part, main_ast, group_nodes, active),
        )
      }
      total
    }
    Alternation(parts) =>
      if parts.length() == 0 {
        0
      } else {
        let mut min = recursion_min_len(parts[0], main_ast, group_nodes, active)
        for i in 1..<parts.length() {
          let value = recursion_min_len(parts[i], main_ast, group_nodes, active)
          if value < min {
            min = value
          }
        }
        min
      }
    Quantifier(q, inner) =>
      min_len_mul(
        q.min,
        recursion_min_len(inner, main_ast, group_nodes, active),
      )
    Capture(index, _, inner) =>
      if int_array_has(active, index) {
        0
      } else {
        active.push(index)
        let value = recursion_min_len(inner, main_ast, group_nodes, active)
        let _ = active.pop()
        value
      }
    Backref(refs, _) | BackrefLevel(refs, _, _) => {
      let mut min = MIN_LEN_CAP
      for group in refs {
        if !int_array_has(active, group) {
          match recursion_group_body(group, main_ast, group_nodes) {
            Some(body) => {
              active.push(group)
              let value = recursion_min_len(body, main_ast, group_nodes, active)
              let _ = active.pop()
              if value < min {
                min = value
              }
            }
            None => ()
          }
        }
      }
      if min == MIN_LEN_CAP {
        0
      } else {
        min
      }
    }
    Subroutine(index) =>
      if int_array_has(active, index) {
        0
      } else {
        match recursion_group_body(index, main_ast, group_nodes) {
          Some(body) => {
            active.push(index)
            let value = recursion_min_len(body, main_ast, group_nodes, active)
            let _ = active.pop()
            value
          }
          None => 0
        }
      }
    ConditionalRef(_, then_node, else_node)
    | ConditionalRefLevel(_, _, then_node, else_node) => {
      let then_len = recursion_min_len(then_node, main_ast, group_nodes, active)
      match else_node {
        Fail => then_len
        _ => {
          let else_len = recursion_min_len(
            else_node, main_ast, group_nodes, active,
          )
          if then_len < else_len {
            then_len
          } else {
            else_len
          }
        }
      }
    }
    Conditional(condition, then_node, else_node) => {
      let condition_len = recursion_min_len(
        condition, main_ast, group_nodes, active,
      )
      let then_len = min_len_add(
        condition_len,
        recursion_min_len(then_node, main_ast, group_nodes, active),
      )
      match else_node {
        Fail => then_len
        _ => {
          let else_len = recursion_min_len(
            else_node, main_ast, group_nodes, active,
          )
          if then_len < else_len {
            then_len
          } else {
            else_len
          }
        }
      }
    }
    Absent(inner) => {
      let _ = recursion_min_len(inner, main_ast, group_nodes, active)
      0
    }
    AbsentExpr(_, expr) =>
      recursion_min_len(expr, main_ast, group_nodes, active)
    AbsentStopper(_) | RangeClear => 0
    Atomic(inner) => recursion_min_len(inner, main_ast, group_nodes, active)
    BackrefNumber(_, _, _) | SubroutineNumber(_, _) | SubroutineName(_) => 0
  }
}

///|
fn recursion_check(
  node : Node,
  target : Int32,
  head : Int32,
  active : Array[Int32],
  main_ast : Node,
  group_nodes : Array[Node?],
) -> Int32 {
  match node {
    Sequence(parts) => {
      let mut result = 0
      let mut current_head = head
      for part in parts {
        let ret = recursion_check(
          part, target, current_head, active, main_ast, group_nodes,
        )
        if (ret & RECURSION_INFINITE) != 0 {
          return ret
        }
        result = result | ret
        if current_head != 0 {
          let min = recursion_min_len(part, main_ast, group_nodes, active)
          if min != 0 {
            current_head = 0
          }
        }
      }
      result
    }
    Alternation(parts) =>
      if parts.length() == 0 {
        0
      } else {
        let mut result = 0
        let mut must = RECURSION_MUST
        for part in parts {
          let ret = recursion_check(
            part, target, head, active, main_ast, group_nodes,
          )
          if (ret & RECURSION_INFINITE) != 0 {
            return ret
          }
          result = result | (ret & RECURSION_EXIST)
          must = must & ret
        }
        result | must
      }
    Quantifier(q, inner) =>
      if q.max == Some(0) {
        0
      } else {
        let mut result = recursion_check(
          inner, target, head, active, main_ast, group_nodes,
        )
        if (result & RECURSION_INFINITE) != 0 {
          return result
        }
        if (result & RECURSION_MUST) != 0 && q.min == 0 {
          result = result & (RECURSION_EXIST | RECURSION_INFINITE)
        }
        result
      }
    Capture(index, _, inner) =>
      if int_array_has(active, index) {
        if head == 0 {
          RECURSION_EXIST | RECURSION_MUST
        } else {
          RECURSION_EXIST | RECURSION_MUST | RECURSION_INFINITE
        }
      } else {
        active.push(index)
        let result = recursion_check(
          inner, target, head, active, main_ast, group_nodes,
        )
        let _ = active.pop()
        result
      }
    Lookahead(_, inner)
    | Lookbehind(_, inner)
    | Atomic(inner)
    | Absent(inner) =>
      recursion_check(inner, target, head, active, main_ast, group_nodes)
    AbsentExpr(absent, expr) => {
      let absent_ret = recursion_check(
        absent, target, head, active, main_ast, group_nodes,
      )
      if (absent_ret & RECURSION_INFINITE) != 0 {
        return absent_ret
      }
      let expr_ret = recursion_check(
        expr, target, head, active, main_ast, group_nodes,
      )
      if (expr_ret & RECURSION_INFINITE) != 0 {
        return expr_ret
      }
      absent_ret | expr_ret
    }
    AbsentStopper(absent) =>
      recursion_check(absent, target, head, active, main_ast, group_nodes)
    RangeClear => 0
    Subroutine(index) =>
      if index == target || int_array_has(active, index) {
        if head == 0 {
          RECURSION_EXIST | RECURSION_MUST
        } else {
          RECURSION_EXIST | RECURSION_MUST | RECURSION_INFINITE
        }
      } else {
        match recursion_group_body(index, main_ast, group_nodes) {
          Some(body) => {
            active.push(index)
            let result = recursion_check(
              body, target, head, active, main_ast, group_nodes,
            )
            let _ = active.pop()
            result
          }
          None => 0
        }
      }
    ConditionalRef(_, then_node, else_node)
    | ConditionalRefLevel(_, _, then_node, else_node) => {
      let then_ret = recursion_check(
        then_node, target, head, active, main_ast, group_nodes,
      )
      if (then_ret & RECURSION_INFINITE) != 0 {
        return then_ret
      }
      let mut result = then_ret
      let else_ret = recursion_check(
        else_node, target, head, active, main_ast, group_nodes,
      )
      if (else_ret & RECURSION_INFINITE) != 0 {
        return else_ret
      }
      result = result | (else_ret & RECURSION_EXIST)
      if (else_ret & RECURSION_MUST) == 0 {
        result = result & (RECURSION_EXIST | RECURSION_INFINITE)
      }
      result
    }
    Conditional(condition, then_node, else_node) => {
      let condition_ret = recursion_check(
        condition, target, head, active, main_ast, group_nodes,
      )
      if (condition_ret & RECURSION_INFINITE) != 0 {
        return condition_ret
      }
      let mut result = condition_ret
      let condition_min = recursion_min_len(
        condition, main_ast, group_nodes, active,
      )
      let then_head = if head != 0 && condition_min != 0 { 0 } else { head }
      let then_ret = recursion_check(
        then_node, target, then_head, active, main_ast, group_nodes,
      )
      if (then_ret & RECURSION_INFINITE) != 0 {
        return then_ret
      }
      result = result | then_ret
      let else_ret = recursion_check(
        else_node, target, head, active, main_ast, group_nodes,
      )
      if (else_ret & RECURSION_INFINITE) != 0 {
        return else_ret
      }
      result = result | (else_ret & RECURSION_EXIST)
      if (else_ret & RECURSION_MUST) == 0 {
        result = result & (RECURSION_EXIST | RECURSION_INFINITE)
      }
      result
    }
    _ => 0
  }
}

///|
fn collect_called_groups(node : Node, called : Array[Bool]) -> Unit {
  match node {
    Sequence(parts) | Alternation(parts) =>
      for part in parts {
        collect_called_groups(part, called)
      }
    Quantifier(_, inner)
    | Capture(_, _, inner)
    | Lookahead(_, inner)
    | Lookbehind(_, inner)
    | Atomic(inner)
    | Absent(inner)
    | AbsentStopper(inner) => collect_called_groups(inner, called)
    AbsentExpr(absent, expr) => {
      collect_called_groups(absent, called)
      collect_called_groups(expr, called)
    }
    ConditionalRef(_, then_node, else_node)
    | ConditionalRefLevel(_, _, then_node, else_node) => {
      collect_called_groups(then_node, called)
      collect_called_groups(else_node, called)
    }
    Conditional(condition, then_node, else_node) => {
      collect_called_groups(condition, called)
      collect_called_groups(then_node, called)
      collect_called_groups(else_node, called)
    }
    Subroutine(index) =>
      if index >= 0 && index < called.length() {
        called[index] = true
      }
    _ => ()
  }
}

///|
fn node_has_level(node : Node) -> Bool {
  match node {
    BackrefLevel(_, _, _) | ConditionalRefLevel(_, _, _, _) => true
    Sequence(parts) | Alternation(parts) => {
      for part in parts {
        if node_has_level(part) {
          return true
        }
      }
      false
    }
    Quantifier(_, inner)
    | Capture(_, _, inner)
    | Lookahead(_, inner)
    | Lookbehind(_, inner)
    | Atomic(inner)
    | Absent(inner)
    | AbsentStopper(inner) => node_has_level(inner)
    AbsentExpr(absent, expr) => node_has_level(absent) || node_has_level(expr)
    ConditionalRef(_, then_node, else_node) =>
      node_has_level(then_node) || node_has_level(else_node)
    Conditional(condition, then_node, else_node) =>
      node_has_level(condition) ||
      node_has_level(then_node) ||
      node_has_level(else_node)
    _ => false
  }
}

///|
fn check_infinite_recursion(
  main_ast : Node,
  group_nodes : Array[Node?],
) -> Unit raise RegexError {
  let main_active : Array[Int32] = [0]
  let main_result = recursion_check(
    main_ast, 0, 1, main_active, main_ast, group_nodes,
  )
  guard (main_result & (RECURSION_MUST | RECURSION_INFINITE)) == 0 else {
    raise RegexError(at=0, hint="never ending recursion")
  }
  let mut group = 1
  while group < group_nodes.length() {
    match group_nodes[group] {
      Some(Capture(_, _, inner)) => {
        let active : Array[Int32] = [group]
        let result = recursion_check(
          inner, group, 1, active, main_ast, group_nodes,
        )
        guard (result & (RECURSION_MUST | RECURSION_INFINITE)) == 0 else {
          raise RegexError(at=0, hint="never ending recursion")
        }
      }
      _ => ()
    }
    group += 1
  }
}

///|
pub fn compile(
  profile~ : Profile,
  pattern : String,
  caseless~ : Bool,
  dot_all~ : Bool,
  extended~ : Bool,
) -> CompiledRegex raise RegexError {
  let (ast, group_names) = parse(
    profile~,
    pattern,
    caseless~,
    dot_all~,
    extended~,
  )
  let group_count = group_names.length() - 1
  let group_nodes : Array[Node?] = Array::make(group_count + 1, None)
  collect_group_nodes(ast, group_nodes)
  check_infinite_recursion(ast, group_nodes)
  let called_groups : Array[Bool] = Array::make(group_count + 1, false)
  collect_called_groups(ast, called_groups)
  let has_level = node_has_level(ast)
  let compiler = Compiler::new(group_count + 1, called_groups)
  let main_out : Array[Inst] = []
  compile_node(compiler, ast, main_out)
  main_out.push(Match)
  compiler.programs[0] = ReadOnlyArray::from_array(main_out)
  let mut group = 1
  while group <= group_count {
    let out : Array[Inst] = []
    match group_nodes[group] {
      Some(Capture(index, _, inner)) => {
        out.push(Save(index * 2))
        compile_node(compiler, inner, out)
        out.push(Save(index * 2 + 1))
      }
      Some(node) => compile_node(compiler, node, out)
      None => ()
    }
    out.push(Match)
    compiler.programs[group] = ReadOnlyArray::from_array(out)
    group += 1
  }
  {
    programs: compiler.programs,
    main_id: 0,
    group_names,
    group_count,
    word: profile.word,
    has_level,
  }
}
