///|
const MAX_VM_DEPTH : Int32 = 64

///|
const MAX_VM_STEPS : Int32 = 2_000_000

///|
const LOOK_RESULT_LIMIT : Int32 = 64

///|
const REPEAT_RESULT_LIMIT : Int32 = 32

///|
const REPEAT_STATE_LIMIT : Int32 = 64

///|
pub struct MatchResult {
  captures : ReadOnlyArray[(Int32, Int32)?]
}

///|
pub fn MatchResult::capture(
  self : MatchResult,
  index : Int32,
) -> (Int32, Int32)? {
  match self.captures.get(index) {
    Some(value) => value
    None => None
  }
}

///|
priv struct SubMatch {
  end_pos : Int32
  caps : Array[Int32]
}

///|
priv struct Choice {
  pc : Int32
  pos : Int32
  caps : Array[Int32]
}

///|
priv enum RunMode {
  First
  All(Int32)
  Longest
}

///|
priv struct VmContext {
  programs : Array[ReadOnlyArray[Inst]]
  input : Array[Char]
  search_start : Int32
  word : RecharSet
  mut remaining : Int32
}

///|
fn is_word_at(input : Array[Char], pos : Int32, word : RecharSet) -> Bool {
  if pos < 0 || pos >= input.length() {
    false
  } else {
    word.contains(input[pos].to_int())
  }
}

///|
fn assertion_holds(
  kind : AssertionKind,
  input : Array[Char],
  pos : Int32,
  search_start : Int32,
  word : RecharSet,
) -> Bool {
  let len = input.length()
  match kind {
    StartOfInput => pos == 0
    EndOfInput => pos == len
    EndOfInputOrFinalNewline =>
      pos == len || (pos == len - 1 && input[pos].to_int() == 0x0A)
    StartOfLine =>
      pos == 0 || (pos > 0 && pos < len && input[pos - 1].to_int() == 0x0A)
    EndOfLine => pos == len || (pos < len && input[pos].to_int() == 0x0A)
    WordBoundary =>
      is_word_at(input, pos - 1, word) != is_word_at(input, pos, word)
    NotWordBoundary =>
      is_word_at(input, pos - 1, word) == is_word_at(input, pos, word)
    GraphemeBoundary => @regex_unicode.is_grapheme_boundary(input, pos)
    NotGraphemeBoundary => !@regex_unicode.is_grapheme_boundary(input, pos)
    SearchStart => pos == search_start
  }
}

///|
fn find_backref_group(
  groups : ReadOnlyArray[Int32],
  caps : Array[Int32],
) -> Int32? {
  let mut i = groups.length() - 1
  while i >= 0 {
    let group = groups[i]
    if caps[group * 2] >= 0 {
      return Some(group)
    }
    i -= 1
  }
  None
}

///|
fn push_full_case_fold(
  input : Array[Char],
  start : Int32,
  end_ : Int32,
  out : Array[Int32],
) -> Unit {
  let mut i = start
  while i < end_ {
    let code = input[i].to_int()
    match @regex_unicode.unicode_multi_fold_key_for_char(code) {
      Some(key) =>
        for key_code in key {
          out.push(@regex_unicode.unicode_case_fold_char(key_code))
        }
      None => out.push(@regex_unicode.unicode_case_fold_char(code))
    }
    i += 1
  }
}

///|
fn backref_match_len(
  input : Array[Char],
  pos : Int32,
  start : Int32,
  end_ : Int32,
  caseless : Bool,
) -> Int32? {
  let len = end_ - start
  if !caseless {
    if pos + len > input.length() {
      return None
    }
    let mut i = 0
    while i < len {
      if input[pos + i].to_int() != input[start + i].to_int() {
        return None
      }
      i += 1
    }
    return Some(len)
  }
  let captured : Array[Int32] = []
  push_full_case_fold(input, start, end_, captured)
  if captured.length() == 0 {
    return Some(0)
  }
  let mut cursor = pos
  let mut captured_index = 0
  while captured_index < captured.length() {
    if cursor >= input.length() {
      return None
    }
    let folded_here : Array[Int32] = []
    push_full_case_fold(input, cursor, cursor + 1, folded_here)
    if captured_index + folded_here.length() > captured.length() {
      return None
    }
    let mut j = 0
    while j < folded_here.length() {
      if folded_here[j] != captured[captured_index + j] {
        return None
      }
      j += 1
    }
    captured_index += folded_here.length()
    cursor += 1
  }
  Some(cursor - pos)
}

///|
fn merge_sub_caps(
  outer_caps : Array[Int32],
  sub_caps : Array[Int32],
) -> Array[Int32] {
  let merged = sub_caps.copy()
  merged[0] = outer_caps[0]
  merged[1] = outer_caps[1]
  merged
}

///|
fn run_program(
  vm : VmContext,
  program_id : Int32,
  start_pos : Int32,
  initial_caps : Array[Int32],
  required_end : Int32?,
  mode : RunMode,
  depth : Int32,
) -> Array[SubMatch] {
  if depth > MAX_VM_DEPTH || vm.remaining <= 0 {
    return []
  }
  let program = vm.programs[program_id]
  let mut pc = 0
  let mut pos = start_pos
  let mut caps = initial_caps.copy()
  let stack : Array[Choice] = []
  let results : Array[SubMatch] = []
  let mut best : SubMatch? = None
  let mut best_len = -1
  while true {
    vm.remaining -= 1
    if vm.remaining <= 0 {
      break
    }
    let mut step_ok = true
    match program[pc] {
      Char(set) =>
        if pos < vm.input.length() && set.contains(vm.input[pos].to_int()) {
          pos += 1
          pc += 1
        } else {
          step_ok = false
        }
      GraphemeCluster =>
        match @regex_unicode.grapheme_cluster_end(vm.input, pos) {
          Some(end_) => {
            pos = end_
            pc += 1
          }
          None => step_ok = false
        }
      Assert(kind) =>
        if assertion_holds(kind, vm.input, pos, vm.search_start, vm.word) {
          pc += 1
        } else {
          step_ok = false
        }
      Save(slot) =>
        if slot >= 0 && slot < caps.length() {
          caps[slot] = pos
          pc += 1
        } else {
          step_ok = false
        }
      Backref(groups, caseless) =>
        match find_backref_group(groups, caps) {
          Some(group) => {
            let start = caps[group * 2]
            let end_ = caps[group * 2 + 1]
            match backref_match_len(vm.input, pos, start, end_, caseless) {
              Some(len) => {
                pos += len
                pc += 1
              }
              None => step_ok = false
            }
          }
          None => step_ok = false
        }
      Split(pc1, pc2) => {
        stack.push({ pc: pc2, pos, caps: caps.copy(), })
        pc = pc1
      }
      Jump(target) => pc = target
      Lookahead(negative, sub) => {
        let sub_results = run_program(
          vm,
          sub,
          pos,
          caps.copy(),
          None,
          All(LOOK_RESULT_LIMIT),
          depth + 1,
        )
        if negative {
          if sub_results.length() > 0 {
            step_ok = false
          } else {
            pc += 1
          }
        } else if sub_results.length() == 0 {
          step_ok = false
        } else {
          let mut i = sub_results.length() - 1
          while i >= 1 {
            let merged = merge_sub_caps(caps, sub_results[i].caps)
            stack.push({ pc: pc + 1, pos, caps: merged, })
            i -= 1
          }
          caps = merge_sub_caps(caps, sub_results[0].caps)
          pc += 1
        }
      }
      Lookbehind(negative, sub) =>
        if negative {
          let mut found = false
          let mut start = pos
          while start >= 0 {
            let sub_results = run_program(
              vm,
              sub,
              start,
              caps.copy(),
              Some(pos),
              First,
              depth + 1,
            )
            if sub_results.length() > 0 {
              found = true
              break
            }
            start -= 1
          }
          if found {
            step_ok = false
          } else {
            pc += 1
          }
        } else {
          let all : Array[SubMatch] = []
          let mut start = pos
          while start >= 0 && all.length() < LOOK_RESULT_LIMIT {
            let sub_results = run_program(
              vm,
              sub,
              start,
              caps.copy(),
              Some(pos),
              All(LOOK_RESULT_LIMIT),
              depth + 1,
            )
            for result in sub_results {
              if all.length() < LOOK_RESULT_LIMIT {
                all.push(result)
              }
            }
            start -= 1
          }
          if all.length() == 0 {
            step_ok = false
          } else {
            let mut i = all.length() - 1
            while i >= 1 {
              let merged = merge_sub_caps(caps, all[i].caps)
              stack.push({ pc: pc + 1, pos, caps: merged, })
              i -= 1
            }
            caps = merge_sub_caps(caps, all[0].caps)
            pc += 1
          }
        }
      Atomic(sub) => {
        let sub_results = run_program(
          vm,
          sub,
          pos,
          caps.copy(),
          None,
          First,
          depth + 1,
        )
        if sub_results.length() == 0 {
          step_ok = false
        } else {
          let result = sub_results[0]
          caps = merge_sub_caps(caps, result.caps)
          pos = result.end_pos
          pc += 1
        }
      }
      Repeat(sub, min, max, greedy, possessive) => {
        let levels = repeat_levels(vm, sub, pos, caps, min, max, depth)
        let max_level = levels.length() - 1
        if max_level < min {
          step_ok = false
        } else {
          let ordered : Array[(Int32, Array[Int32])] = []
          if greedy {
            let mut count = max_level
            while count >= min {
              for state in levels[count] {
                ordered.push(state)
              }
              count -= 1
            }
          } else {
            let mut count = min
            while count <= max_level {
              for state in levels[count] {
                ordered.push(state)
              }
              count += 1
            }
          }
          if ordered.length() == 0 {
            step_ok = false
          } else {
            if !possessive {
              let mut i = ordered.length() - 1
              while i >= 1 {
                let state = ordered[i]
                stack.push({ pc: pc + 1, pos: state.0, caps: state.1, })
                i -= 1
              }
            }
            pos = ordered[0].0
            caps = ordered[0].1
            pc += 1
          }
        }
      }
      Keep => {
        caps[0] = pos
        pc += 1
      }
      Fail => step_ok = false
      Match => {
        let accept = match required_end {
          Some(end_) => pos == end_
          None => true
        }
        if accept {
          let matched_caps = caps.copy()
          matched_caps[1] = pos
          let result : SubMatch = { end_pos: pos, caps: matched_caps, }
          match mode {
            First => {
              results.push(result)
              return results
            }
            All(limit) => {
              results.push(result)
              if results.length() >= limit {
                return results
              }
            }
            Longest => {
              let len = pos - start_pos
              if len > best_len {
                best_len = len
                best = Some(result)
              }
            }
          }
        }
        step_ok = false
      }
    }
    if !step_ok {
      match stack.pop() {
        Some(choice) => {
          pc = choice.pc
          pos = choice.pos
          caps = choice.caps
        }
        None => break
      }
    }
  }
  match mode {
    Longest =>
      match best {
        Some(result) => [result]
        None => []
      }
    _ => results
  }
}

///|
fn repeat_levels(
  vm : VmContext,
  sub : Int32,
  start_pos : Int32,
  initial_caps : Array[Int32],
  min : Int32,
  max : Int32,
  depth : Int32,
) -> Array[Array[(Int32, Array[Int32])]] {
  let levels : Array[Array[(Int32, Array[Int32])]] = []
  let level0 : Array[(Int32, Array[Int32])] = [(start_pos, initial_caps.copy())]
  levels.push(level0)
  let max_count = if max >= 0 { max } else { vm.input.length() + 1 + min }
  let mut count = 1
  while count <= max_count {
    let prev = levels[count - 1]
    let next : Array[(Int32, Array[Int32])] = []
    for state in prev {
      let state_pos = state.0
      let state_caps = state.1
      let sub_results = run_program(
        vm,
        sub,
        state_pos,
        state_caps.copy(),
        None,
        All(REPEAT_RESULT_LIMIT),
        depth + 1,
      )
      for result in sub_results {
        if result.end_pos == state_pos && count > min {
          continue
        }
        let merged = merge_sub_caps(initial_caps, result.caps)
        next.push((result.end_pos, merged))
        if next.length() >= REPEAT_STATE_LIMIT {
          break
        }
      }
      if next.length() >= REPEAT_STATE_LIMIT {
        break
      }
    }
    if next.length() == 0 {
      break
    }
    levels.push(next)
    count += 1
  }
  levels
}

///|
pub fn find_at(
  compiled : CompiledRegex,
  input : Array[Char],
  start_pos : Int32,
  search_start : Int32,
  longest : Bool,
) -> MatchResult? {
  if start_pos < 0 || start_pos > input.length() {
    return None
  }
  let caps = Array::make((compiled.group_count + 1) * 2, -1)
  caps[0] = start_pos
  let vm : VmContext = {
    programs: compiled.programs,
    input,
    search_start,
    word: compiled.word,
    remaining: MAX_VM_STEPS,
  }
  let mode = if longest { Longest } else { First }
  let results = run_program(
    vm,
    compiled.main_id,
    start_pos,
    caps,
    None,
    mode,
    0,
  )
  if results.length() == 0 {
    return None
  }
  let result = results[0]
  let captures : Array[(Int32, Int32)?] = []
  let mut group = 0
  while group <= compiled.group_count {
    let start = result.caps[group * 2]
    let end_ = result.caps[group * 2 + 1]
    if start >= 0 && end_ >= start {
      captures.push(Some((start, end_)))
    } else {
      captures.push(None)
    }
    group += 1
  }
  Some({ captures: ReadOnlyArray::from_array(captures), })
}
