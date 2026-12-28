///|
fn multi_fold_entry_count() -> Int32 {
  unicode_multi_fold_key_offsets.length() - 1
}

///|
fn multi_fold_key_at(entry : Int32) -> ReadOnlyArray[Int32] {
  let start = unicode_multi_fold_key_offsets[entry]
  let end = unicode_multi_fold_key_offsets[entry + 1]
  let key : Array[Int32] = []
  let mut i = start
  while i < end {
    key.push(unicode_multi_fold_key_codepoints[i])
    i += 1
  }
  ReadOnlyArray::from_array(key)
}

///|
fn multi_fold_targets_at(entry : Int32) -> ReadOnlyArray[Int32] {
  let start = unicode_multi_fold_target_offsets[entry]
  let end = unicode_multi_fold_target_offsets[entry + 1]
  let targets : Array[Int32] = []
  let mut i = start
  while i < end {
    targets.push(unicode_multi_fold_targets[i])
    i += 1
  }
  ReadOnlyArray::from_array(targets)
}

///|
pub fn unicode_multi_fold_expansions_for_set(
  cs : RecharSet,
) -> Array[ReadOnlyArray[Int32]] {
  let out : Array[ReadOnlyArray[Int32]] = []
  let count = multi_fold_entry_count()
  let mut entry = 0
  while entry < count {
    let start = unicode_multi_fold_target_offsets[entry]
    let end = unicode_multi_fold_target_offsets[entry + 1]
    let mut found = false
    let mut i = start
    while i < end {
      if cs.contains(unicode_multi_fold_targets[i]) {
        found = true
        break
      }
      i += 1
    }
    if found {
      out.push(multi_fold_key_at(entry))
    }
    entry += 1
  }
  out
}

///|
pub fn unicode_multi_fold_targets_for_sets(
  sets : ReadOnlyArray[RecharSet],
) -> RecharSet? {
  let count = multi_fold_entry_count()
  let mut entry = 0
  while entry < count {
    let key_start = unicode_multi_fold_key_offsets[entry]
    let key_end = unicode_multi_fold_key_offsets[entry + 1]
    if key_end - key_start == sets.length() {
      let mut matched = true
      let mut i = 0
      while i < sets.length() {
        let key_code = unicode_multi_fold_key_codepoints[key_start + i]
        if !sets[i].contains(key_code) &&
          !sets[i].contains(unicode_case_fold_char(key_code)) {
          matched = false
          break
        }
        i += 1
      }
      if matched {
        let targets = multi_fold_targets_at(entry)
        let ranges : Array[(Int32, Int32)] = []
        for target in targets {
          ranges.push((target, target))
        }
        return Some(
          unicode_case_fold_set(RecharSet::from_sorted_array(ranges[:])),
        )
      }
    }
    entry += 1
  }
  None
}

///|
pub fn unicode_multi_fold_key_for_char(c : Int32) -> ReadOnlyArray[Int32]? {
  let count = multi_fold_entry_count()
  let mut entry = 0
  while entry < count {
    let start = unicode_multi_fold_target_offsets[entry]
    let end = unicode_multi_fold_target_offsets[entry + 1]
    let mut i = start
    while i < end {
      if unicode_multi_fold_targets[i] == c {
        return Some(multi_fold_key_at(entry))
      }
      i += 1
    }
    entry += 1
  }
  None
}

///|
pub fn unicode_is_multi_fold_target(c : Int32) -> Bool {
  unicode_multi_fold_key_for_char(c) is Some(_)
}

///|
pub fn unicode_is_multi_fold_key(codes : ReadOnlyArray[Int32]) -> Bool {
  let count = multi_fold_entry_count()
  let mut entry = 0
  while entry < count {
    let key_start = unicode_multi_fold_key_offsets[entry]
    let key_end = unicode_multi_fold_key_offsets[entry + 1]
    if key_end - key_start == codes.length() {
      let mut matched = true
      let mut i = 0
      while i < codes.length() {
        let key_code = unicode_multi_fold_key_codepoints[key_start + i]
        if unicode_case_fold_char(codes[i]) != unicode_case_fold_char(key_code) {
          matched = false
          break
        }
        i += 1
      }
      if matched {
        return true
      }
    }
    entry += 1
  }
  false
}
