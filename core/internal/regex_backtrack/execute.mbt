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
priv struct CaptureRecord {
  group : Int32
  depth : Int32
  start : Int32
  end_ : Int32
}

///|
priv struct SubMatch {
  end_pos : Int32
  caps : Array[Int32]
  history : Array[CaptureRecord]
  right_limit : Int32
}

///|
priv struct Choice {
  pc : Int32
  pos : Int32
  caps : Array[Int32]
  history : Array[CaptureRecord]
  right_limit : Int32
}

///|
priv struct RepeatState {
  pos : Int32
  caps : Array[Int32]
  history : Array[CaptureRecord]
  right_limit : Int32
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
  has_level : Bool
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
  right_limit : Int32,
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
      if pos == 0 {
        pos < right_limit && is_word_at(input, pos, word)
      } else {
        is_word_at(input, pos - 1, word) != is_word_at(input, pos, word)
      }
    NotWordBoundary =>
      if pos == 0 {
        !(pos < right_limit && is_word_at(input, pos, word))
      } else {
        is_word_at(input, pos - 1, word) == is_word_at(input, pos, word)
      }
    GraphemeBoundary => @regex_unicode.is_grapheme_boundary(input, pos)
    NotGraphemeBoundary => !@regex_unicode.is_grapheme_boundary(input, pos)
    SearchStart => pos == search_start
  }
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
fn match_backref_groups(
  input : Array[Char],
  pos : Int32,
  groups : ReadOnlyArray[Int32],
  caps : Array[Int32],
  caseless : Bool,
  right_limit : Int32,
) -> Int32? {
  for group in groups {
    let start_slot = group * 2
    if start_slot + 1 < caps.length() {
      let start = caps[start_slot]
      let end_ = caps[start_slot + 1]
      if start >= 0 && end_ >= start {
        match backref_match_len(input, pos, start, end_, caseless) {
          Some(len) if pos + len <= right_limit => return Some(pos + len)
          _ => ()
        }
      }
    }
  }
  None
}

///|
fn capture_record_matches_group(
  record : CaptureRecord,
  groups : ReadOnlyArray[Int32],
) -> Bool {
  for group in groups {
    if record.group == group {
      return true
    }
  }
  false
}

///|
fn find_level_capture(
  groups : ReadOnlyArray[Int32],
  level : Int32,
  history : Array[CaptureRecord],
) -> CaptureRecord? {
  let mut i = history.length() - 1
  while i >= 0 {
    let record = history[i]
    if record.depth == level && capture_record_matches_group(record, groups) {
      return Some(record)
    }
    i -= 1
  }
  None
}

///|
fn has_level_capture(
  groups : ReadOnlyArray[Int32],
  level : Int32,
  history : Array[CaptureRecord],
) -> Bool {
  for record in history {
    if record.depth == level && capture_record_matches_group(record, groups) {
      return true
    }
  }
  false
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
fn merge_call_caps(
  outer_caps : Array[Int32],
  sub_caps : Array[Int32],
) -> Array[Int32] {
  let merged = merge_sub_caps(outer_caps, sub_caps)
  let mut group = 1
  while group * 2 + 1 < outer_caps.length() {
    let start_slot = group * 2
    let end_slot = start_slot + 1
    if outer_caps[start_slot] >= 0 && outer_caps[end_slot] < 0 {
      merged[start_slot] = outer_caps[start_slot]
      merged[end_slot] = outer_caps[end_slot]
    }
    group += 1
  }
  merged
}

///|
fn group_captured(groups : ReadOnlyArray[Int32], caps : Array[Int32]) -> Bool {
  for group in groups {
    if group * 2 < caps.length() && caps[group * 2] >= 0 {
      return true
    }
  }
  false
}

///|
fn absent_limit(
  vm : VmContext,
  sub : Int32,
  pos : Int32,
  caps : Array[Int32],
  history : Array[CaptureRecord],
  depth : Int32,
  right_limit : Int32,
  call_depth : Int32,
) -> Int32 {
  let len = vm.input.length()
  let end_limit = if right_limit < len { right_limit } else { len }
  let mut start = pos
  while start <= end_limit {
    let results = run_program(
      vm,
      sub,
      start,
      caps.copy(),
      history.copy(),
      None,
      First,
      depth + 1,
      right_limit,
      call_depth,
    )
    if results.length() > 0 {
      return start
    }
    start += 1
  }
  end_limit
}

///|
fn run_program(
  vm : VmContext,
  program_id : Int32,
  start_pos : Int32,
  initial_caps : Array[Int32],
  initial_history : Array[CaptureRecord],
  required_end : Int32?,
  mode : RunMode,
  depth : Int32,
  initial_right_limit : Int32,
  call_depth : Int32,
) -> Array[SubMatch] {
  if depth > MAX_VM_DEPTH || vm.remaining <= 0 {
    return []
  }
  let program = vm.programs[program_id]
  let mut pc = 0
  let mut pos = start_pos
  let mut caps = initial_caps.copy()
  let mut history = initial_history.copy()
  let mut right_limit = initial_right_limit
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
        if pos < right_limit &&
          pos < vm.input.length() &&
          set.contains(vm.input[pos].to_int()) {
          pos += 1
          pc += 1
        } else {
          step_ok = false
        }
      GraphemeCluster =>
        match @regex_unicode.grapheme_cluster_end(vm.input, pos) {
          Some(end_) if end_ <= right_limit => {
            pos = end_
            pc += 1
          }
          _ => step_ok = false
        }
      Assert(kind) =>
        if assertion_holds(
            kind,
            vm.input,
            pos,
            vm.search_start,
            vm.word,
            right_limit,
          ) {
          pc += 1
        } else {
          step_ok = false
        }
      Save(slot) =>
        if slot >= 0 && slot < caps.length() {
          caps[slot] = pos
          if vm.has_level && (slot & 1) == 1 {
            let group = slot / 2
            if group > 0 {
              let start = caps[slot - 1]
              if start >= 0 {
                history.push({ group, depth: call_depth, start, end_: pos, })
              }
            }
          }
          pc += 1
        } else {
          step_ok = false
        }
      Backref(groups, caseless) =>
        match
          match_backref_groups(
            vm.input,
            pos,
            groups,
            caps,
            caseless,
            right_limit,
          ) {
          Some(next_pos) => {
            pos = next_pos
            pc += 1
          }
          None => step_ok = false
        }
      BackrefLevel(groups, level, caseless) =>
        match find_level_capture(groups, level, history) {
          Some(record) =>
            match
              backref_match_len(
                vm.input,
                pos,
                record.start,
                record.end_,
                caseless,
              ) {
              Some(len) if pos + len <= right_limit => {
                pos += len
                pc += 1
              }
              _ => step_ok = false
            }
          None => step_ok = false
        }
      Call(sub) => {
        let sub_results = run_program(
          vm,
          sub,
          pos,
          caps.copy(),
          history.copy(),
          None,
          All(LOOK_RESULT_LIMIT),
          depth + 1,
          right_limit,
          call_depth + 1,
        )
        if sub_results.length() == 0 {
          step_ok = false
        } else {
          let mut i = sub_results.length() - 1
          while i >= 1 {
            let result = sub_results[i]
            let merged = merge_call_caps(caps, result.caps)
            stack.push({
              pc: pc + 1,
              pos: result.end_pos,
              caps: merged,
              history: result.history.copy(),
              right_limit: result.right_limit,
            })
            i -= 1
          }
          let first = sub_results[0]
          caps = merge_call_caps(caps, first.caps)
          history = first.history.copy()
          pos = first.end_pos
          right_limit = first.right_limit
          pc += 1
        }
      }
      ConditionalRef(groups, then_id, else_id) => {
        let branch = if group_captured(groups, caps) {
          then_id
        } else {
          else_id
        }
        let sub_results = run_program(
          vm,
          branch,
          pos,
          caps.copy(),
          history.copy(),
          None,
          All(LOOK_RESULT_LIMIT),
          depth + 1,
          right_limit,
          call_depth,
        )
        if sub_results.length() == 0 {
          step_ok = false
        } else {
          let mut i = sub_results.length() - 1
          while i >= 1 {
            let result = sub_results[i]
            let merged = merge_sub_caps(caps, result.caps)
            stack.push({
              pc: pc + 1,
              pos: result.end_pos,
              caps: merged,
              history: result.history.copy(),
              right_limit: result.right_limit,
            })
            i -= 1
          }
          let first = sub_results[0]
          caps = merge_sub_caps(caps, first.caps)
          history = first.history.copy()
          pos = first.end_pos
          right_limit = first.right_limit
          pc += 1
        }
      }
      ConditionalRefLevel(groups, level, then_id, else_id) => {
        let branch = if has_level_capture(groups, level, history) {
          then_id
        } else {
          else_id
        }
        let sub_results = run_program(
          vm,
          branch,
          pos,
          caps.copy(),
          history.copy(),
          None,
          All(LOOK_RESULT_LIMIT),
          depth + 1,
          right_limit,
          call_depth,
        )
        if sub_results.length() == 0 {
          step_ok = false
        } else {
          let mut i = sub_results.length() - 1
          while i >= 1 {
            let result = sub_results[i]
            let merged = merge_sub_caps(caps, result.caps)
            stack.push({
              pc: pc + 1,
              pos: result.end_pos,
              caps: merged,
              history: result.history.copy(),
              right_limit: result.right_limit,
            })
            i -= 1
          }
          let first = sub_results[0]
          caps = merge_sub_caps(caps, first.caps)
          history = first.history.copy()
          pos = first.end_pos
          right_limit = first.right_limit
          pc += 1
        }
      }
      Conditional(condition_id, then_id, else_id) => {
        let condition_results = run_program(
          vm,
          condition_id,
          pos,
          caps.copy(),
          history.copy(),
          None,
          First,
          depth + 1,
          right_limit,
          call_depth,
        )
        let branch = if condition_results.length() > 0 {
          then_id
        } else {
          else_id
        }
        let branch_pos = if condition_results.length() > 0 {
          condition_results[0].end_pos
        } else {
          pos
        }
        let branch_caps = if condition_results.length() > 0 {
          merge_sub_caps(caps, condition_results[0].caps)
        } else {
          caps.copy()
        }
        let branch_right_limit = if condition_results.length() > 0 {
          condition_results[0].right_limit
        } else {
          right_limit
        }
        let branch_history = if condition_results.length() > 0 {
          condition_results[0].history.copy()
        } else {
          history.copy()
        }
        let sub_results = run_program(
          vm,
          branch,
          branch_pos,
          branch_caps,
          branch_history,
          None,
          All(LOOK_RESULT_LIMIT),
          depth + 1,
          branch_right_limit,
          call_depth,
        )
        if sub_results.length() == 0 {
          step_ok = false
        } else {
          let mut i = sub_results.length() - 1
          while i >= 1 {
            let result = sub_results[i]
            let merged = merge_sub_caps(caps, result.caps)
            stack.push({
              pc: pc + 1,
              pos: result.end_pos,
              caps: merged,
              history: result.history.copy(),
              right_limit: result.right_limit,
            })
            i -= 1
          }
          let first = sub_results[0]
          caps = merge_sub_caps(caps, first.caps)
          history = first.history.copy()
          pos = first.end_pos
          right_limit = first.right_limit
          pc += 1
        }
      }
      Absent(sub) => {
        let limit = absent_limit(
          vm, sub, pos, caps, history, depth, right_limit, call_depth,
        )
        let mut end_ = pos
        while end_ < limit {
          stack.push({
            pc: pc + 1,
            pos: end_,
            caps: caps.copy(),
            history: history.copy(),
            right_limit,
          })
          end_ += 1
        }
        pos = limit
        pc += 1
      }
      AbsentExpr(absent_sub, expr_sub) => {
        let limit = absent_limit(
          vm, absent_sub, pos, caps, history, depth, right_limit, call_depth,
        )
        let sub_results = run_program(
          vm,
          expr_sub,
          pos,
          caps.copy(),
          history.copy(),
          None,
          All(LOOK_RESULT_LIMIT),
          depth + 1,
          limit,
          call_depth,
        )
        if sub_results.length() == 0 {
          step_ok = false
        } else {
          let mut i = sub_results.length() - 1
          while i >= 1 {
            let result = sub_results[i]
            let merged = merge_sub_caps(caps, result.caps)
            stack.push({
              pc: pc + 1,
              pos: result.end_pos,
              caps: merged,
              history: result.history.copy(),
              right_limit,
            })
            i -= 1
          }
          let first = sub_results[0]
          caps = merge_sub_caps(caps, first.caps)
          history = first.history.copy()
          pos = first.end_pos
          pc += 1
        }
      }
      AbsentStopper(absent_sub) => {
        right_limit = absent_limit(
          vm, absent_sub, pos, caps, history, depth, right_limit, call_depth,
        )
        pc += 1
      }
      RangeClear => {
        right_limit = vm.input.length()
        pc += 1
      }
      Split(pc1, pc2) => {
        stack.push({
          pc: pc2,
          pos,
          caps: caps.copy(),
          history: history.copy(),
          right_limit,
        })
        pc = pc1
      }
      Jump(target) => pc = target
      Lookahead(negative, sub) => {
        let sub_results = run_program(
          vm,
          sub,
          pos,
          caps.copy(),
          history.copy(),
          None,
          All(LOOK_RESULT_LIMIT),
          depth + 1,
          right_limit,
          call_depth,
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
            stack.push({
              pc: pc + 1,
              pos,
              caps: merged,
              history: sub_results[i].history.copy(),
              right_limit: sub_results[i].right_limit,
            })
            i -= 1
          }
          caps = merge_sub_caps(caps, sub_results[0].caps)
          history = sub_results[0].history.copy()
          right_limit = sub_results[0].right_limit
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
              history.copy(),
              Some(pos),
              First,
              depth + 1,
              right_limit,
              call_depth,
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
              history.copy(),
              Some(pos),
              All(LOOK_RESULT_LIMIT),
              depth + 1,
              right_limit,
              call_depth,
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
              stack.push({
                pc: pc + 1,
                pos,
                caps: merged,
                history: all[i].history.copy(),
                right_limit,
              })
              i -= 1
            }
            caps = merge_sub_caps(caps, all[0].caps)
            history = all[0].history.copy()
            pc += 1
          }
        }
      Atomic(sub) => {
        let sub_results = run_program(
          vm,
          sub,
          pos,
          caps.copy(),
          history.copy(),
          None,
          First,
          depth + 1,
          right_limit,
          call_depth,
        )
        if sub_results.length() == 0 {
          step_ok = false
        } else {
          let result = sub_results[0]
          caps = merge_sub_caps(caps, result.caps)
          history = result.history.copy()
          pos = result.end_pos
          right_limit = result.right_limit
          pc += 1
        }
      }
      Repeat(sub, min, max, greedy, possessive) => {
        let levels = repeat_levels(
          vm, sub, pos, caps, history, right_limit, min, max, depth, call_depth,
        )
        let max_level = levels.length() - 1
        if max_level < min {
          step_ok = false
        } else {
          let ordered : Array[RepeatState] = []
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
                stack.push({
                  pc: pc + 1,
                  pos: state.pos,
                  caps: state.caps,
                  history: state.history.copy(),
                  right_limit: state.right_limit,
                })
                i -= 1
              }
            }
            pos = ordered[0].pos
            caps = ordered[0].caps
            history = ordered[0].history.copy()
            right_limit = ordered[0].right_limit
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
        let accept = if pos <= right_limit {
          match required_end {
            Some(end_) => pos == end_
            None => true
          }
        } else {
          false
        }
        if accept {
          let matched_caps = caps.copy()
          matched_caps[1] = pos
          let result : SubMatch = {
            end_pos: pos,
            caps: matched_caps,
            history: history.copy(),
            right_limit,
          }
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
          history = choice.history
          right_limit = choice.right_limit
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
  initial_history : Array[CaptureRecord],
  initial_right_limit : Int32,
  min : Int32,
  max : Int32,
  depth : Int32,
  call_depth : Int32,
) -> Array[Array[RepeatState]] {
  let levels : Array[Array[RepeatState]] = []
  let level0 : Array[RepeatState] = [
    {
      pos: start_pos,
      caps: initial_caps.copy(),
      history: initial_history.copy(),
      right_limit: initial_right_limit,
    },
  ]
  levels.push(level0)
  let max_count = if max >= 0 { max } else { vm.input.length() + 1 + min }
  let mut count = 1
  while count <= max_count {
    let prev = levels[count - 1]
    let next : Array[RepeatState] = []
    for state in prev {
      let sub_results = run_program(
        vm,
        sub,
        state.pos,
        state.caps.copy(),
        state.history.copy(),
        None,
        All(REPEAT_RESULT_LIMIT),
        depth + 1,
        state.right_limit,
        call_depth,
      )
      for result in sub_results {
        if result.end_pos == state.pos &&
          result.right_limit == state.right_limit &&
          count > min {
          continue
        }
        let merged = merge_sub_caps(initial_caps, result.caps)
        next.push({
          pos: result.end_pos,
          caps: merged,
          history: result.history.copy(),
          right_limit: result.right_limit,
        })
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
    has_level: compiled.has_level,
    remaining: MAX_VM_STEPS,
  }
  let mode = if longest { Longest } else { First }
  let results = run_program(
    vm,
    compiled.main_id,
    start_pos,
    caps,
    [],
    None,
    mode,
    0,
    input.length(),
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
