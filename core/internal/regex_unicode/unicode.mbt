///|
fn normalize_unicode_property_name(name : String) -> String? {
  let buf = StringBuilder()
  for ch in name {
    let code = ch.to_int()
    if code >= 0x80 {
      return None
    }
    if code == ' '.to_int() || code == '-'.to_int() || code == '_'.to_int() {
      continue
    }
    let lower = if code >= 'A'.to_int() && code <= 'Z'.to_int() {
      code + 32
    } else {
      code
    }
    buf.write_char(lower.unsafe_to_char())
  }
  Some(buf.to_string())
}

///|
fn unicode_property_set_by_id(property_id : Int32) -> RecharSet {
  let start = unicode_property_range_offsets[property_id]
  let end = unicode_property_range_offsets[property_id + 1]
  let ranges : Array[(Int32, Int32)] = []
  let mut i = start
  while i < end {
    ranges.push((unicode_property_ranges[i], unicode_property_ranges[i + 1]))
    i += 2
  }
  RecharSet::from_sorted_array(ranges[:])
}

///|
fn compare_ascii_lex(a : String, b : String) -> Int32 {
  let al = a.length()
  let bl = b.length()
  let n = if al < bl { al } else { bl }
  let mut i = 0
  while i < n {
    let ac = a.unsafe_get(i).to_int()
    let bc = b.unsafe_get(i).to_int()
    if ac < bc {
      return -1
    } else if ac > bc {
      return 1
    }
    i += 1
  }
  if al < bl {
    -1
  } else if al > bl {
    1
  } else {
    0
  }
}

///|
pub fn lookup_unicode_property(name : String) -> RecharSet? {
  guard normalize_unicode_property_name(name) is Some(normalized) else {
    return None
  }
  let mut lo = 0
  let mut hi = unicode_property_alias_names.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    let cmp = compare_ascii_lex(normalized, unicode_property_alias_names[mid])
    if cmp == 0 {
      return Some(unicode_property_set_by_id(unicode_property_alias_ids[mid]))
    } else if cmp < 0 {
      hi = mid
    } else {
      lo = mid + 1
    }
  }
  None
}

///|
fn ascii_lowercase(name : String) -> String {
  let buf = StringBuilder()
  for ch in name {
    let code = ch.to_int()
    let lower = if code >= 'A'.to_int() && code <= 'Z'.to_int() {
      code + 32
    } else {
      code
    }
    buf.write_char(lower.unsafe_to_char())
  }
  buf.to_string()
}

///|
pub fn lookup_posix_class(name : String) -> RecharSet? {
  let property_name = match ascii_lowercase(name) {
    "alpha" => "Alpha"
    "alnum" => "Alnum"
    "ascii" => "ASCII"
    "blank" => "Blank"
    "cntrl" => "Cntrl"
    "digit" => "Digit"
    "graph" => "Graph"
    "lower" => "Lower"
    "print" => "Print"
    "punct" => "PosixPunct"
    "space" => "Space"
    "upper" => "Upper"
    "word" => "Word"
    "xdigit" => "XDigit"
    "newline" => "NEWLINE"
    _ => return None
  }
  lookup_unicode_property(property_name)
}

///|
pub fn unicode_word_set() -> RecharSet {
  match lookup_unicode_property("Word") {
    Some(set) => set
    None => panic()
  }
}

///|
pub fn unicode_valid_set() -> RecharSet {
  RecharSet::char_range(0, 0x10FFFF)
}

///|
pub fn unicode_case_fold_set(cs : RecharSet) -> RecharSet {
  let mut out = cs
  let group_count = unicode_case_fold_group_offsets.length() - 1
  let mut g = 0
  while g < group_count {
    let start = unicode_case_fold_group_offsets[g]
    let end = unicode_case_fold_group_offsets[g + 1]
    let mut found = false
    let mut i = start
    while i < end {
      if cs.contains(unicode_case_fold_group_members[i]) {
        found = true
        break
      }
      i += 1
    }
    if found {
      let mut j = start
      while j < end {
        out = out + RecharSet::char(unicode_case_fold_group_members[j])
        j += 1
      }
    }
    g += 1
  }
  let multi_count = unicode_multi_fold_key_offsets.length() - 1
  let mut entry = 0
  while entry < multi_count {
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
      let mut j = start
      while j < end {
        out = out + RecharSet::char(unicode_multi_fold_targets[j])
        j += 1
      }
    }
    entry += 1
  }
  out
}

///|
pub fn unicode_case_fold_char(c : Int32) -> Int32 {
  let mut lo = 0
  let mut hi = unicode_case_fold_map_keys.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    let key = unicode_case_fold_map_keys[mid]
    if c == key {
      return unicode_case_fold_map_values[mid]
    } else if c < key {
      hi = mid
    } else {
      lo = mid + 1
    }
  }
  c
}
