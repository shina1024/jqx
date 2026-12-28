///|
priv enum Inst {
  Char(RecharSet)
  GraphemeCluster
  Assert(AssertionKind)
  Save(Int32)
  Backref(ReadOnlyArray[Int32], Bool)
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
}

///|
fn Compiler::new() -> Compiler {
  { programs: [], }
}

///|
fn compile_node(compiler : Compiler, node : Node, out : Array[Inst]) -> Unit {
  match node {
    Empty => ()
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
    Capture(index, _, body) => {
      out.push(Save(index * 2))
      compile_node(compiler, body, out)
      out.push(Save(index * 2 + 1))
    }
    Assertion(kind) => out.push(Assert(kind))
    GraphemeCluster => out.push(GraphemeCluster)
    Backref(groups, caseless) => out.push(Backref(groups, caseless))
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
    BackrefNumber(_, _, _) | BackrefName(_, _) => panic()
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
  let compiler = Compiler::new()
  let main_id = compile_sub(compiler, ast)
  {
    programs: compiler.programs,
    main_id,
    group_names,
    group_count: group_names.length() - 1,
    word: profile.word,
  }
}
