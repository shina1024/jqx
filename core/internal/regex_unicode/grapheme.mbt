///|
const EGCB_OTHER : Int32 = 0

///|
const EGCB_CR : Int32 = 1

///|
const EGCB_LF : Int32 = 2

///|
const EGCB_CONTROL : Int32 = 3

///|
const EGCB_EXTEND : Int32 = 4

///|
const EGCB_PREPEND : Int32 = 5

///|
const EGCB_REGIONAL_INDICATOR : Int32 = 6

///|
const EGCB_SPACING_MARK : Int32 = 7

///|
const EGCB_ZWJ : Int32 = 8

///|
const EGCB_L : Int32 = 13

///|
const EGCB_LV : Int32 = 14

///|
const EGCB_LVT : Int32 = 15

///|
const EGCB_T : Int32 = 16

///|
const EGCB_V : Int32 = 17

///|
let unicode_extended_pictographic_set : RecharSet = match
  lookup_unicode_property("Extended_Pictographic") {
  Some(set) => set
  None => RecharSet::empty()
}

///|
fn egcb_type(code : Int32) -> Int32 {
  let mut lo = 0
  let mut hi = unicode_egcb_starts.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    if code < unicode_egcb_starts[mid] {
      hi = mid
    } else if code > unicode_egcb_ends[mid] {
      lo = mid + 1
    } else {
      return unicode_egcb_types[mid]
    }
  }
  EGCB_OTHER
}

///|
fn is_egcb_control_cr_lf(t : Int32) -> Bool {
  t >= EGCB_CR && t <= EGCB_CONTROL
}

///|
fn is_egcb_hangul(t : Int32) -> Bool {
  t >= EGCB_L
}

///|
fn is_extended_pictographic(code : Int32) -> Bool {
  unicode_extended_pictographic_set.contains(code)
}

///|
fn grapheme_break_between(input : Array[Char], pos : Int32) -> Bool {
  let from_code = input[pos - 1].to_int()
  let to_code = input[pos].to_int()
  let from = egcb_type(from_code)
  let to = egcb_type(to_code)
  if from == EGCB_OTHER && to == EGCB_OTHER {
    return true
  }
  // GB3
  if from == EGCB_CR && to == EGCB_LF {
    return false
  }
  // GB4, GB5
  if is_egcb_control_cr_lf(from) || is_egcb_control_cr_lf(to) {
    return true
  }
  // GB6, GB7, GB8
  if is_egcb_hangul(from) && is_egcb_hangul(to) {
    if from == EGCB_L && to != EGCB_T {
      return false
    }
    if (from == EGCB_LV || from == EGCB_V) && (to == EGCB_V || to == EGCB_T) {
      return false
    }
    if to == EGCB_T && (from == EGCB_LVT || from == EGCB_T) {
      return false
    }
    return true
  }
  // GB9
  if to == EGCB_EXTEND || to == EGCB_ZWJ {
    return false
  }
  // GB9a, GB9b
  if to == EGCB_SPACING_MARK {
    return false
  }
  if from == EGCB_PREPEND {
    return false
  }
  // GB11
  if from == EGCB_ZWJ {
    if is_extended_pictographic(to_code) {
      let mut i = pos - 2
      while i >= 0 {
        let code = input[i].to_int()
        if is_extended_pictographic(code) {
          return false
        }
        if egcb_type(code) != EGCB_EXTEND {
          break
        }
        i -= 1
      }
    }
    return true
  }
  // GB12, GB13
  if from == EGCB_REGIONAL_INDICATOR && to == EGCB_REGIONAL_INDICATOR {
    let mut count = 0
    let mut i = pos - 2
    while i >= 0 && egcb_type(input[i].to_int()) == EGCB_REGIONAL_INDICATOR {
      count += 1
      i -= 1
    }
    return count % 2 != 0
  }
  true
}

///|
pub fn is_grapheme_boundary(input : Array[Char], pos : Int32) -> Bool {
  if pos <= 0 || pos >= input.length() {
    true
  } else {
    grapheme_break_between(input, pos)
  }
}

///|
pub fn grapheme_cluster_end(input : Array[Char], pos : Int32) -> Int32? {
  if pos < 0 || pos >= input.length() {
    return None
  }
  let mut end_ = pos + 1
  while end_ < input.length() && !grapheme_break_between(input, end_) {
    end_ += 1
  }
  Some(end_)
}
