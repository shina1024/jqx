///|
let regex_combining_mark_lo = 0x0300

///|
let regex_combining_mark_hi = 0x036F

///|
fn regex_is_word_char(ch : Char) -> Bool {
  match ch {
    'a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_' | '\u{0300}'..<='\u{036F}' =>
      true
    _ => false
  }
}

///|
let regex_unicode_profile : @regex_engine.Profile = @regex_engine.Profile::new(
  valid=@regex_engine.RecharSet::char_range(0, 0x10FFFF),
  word=@regex_engine.RecharSet::char_range('a', 'z') +
    @regex_engine.RecharSet::char_range('A', 'Z') +
    @regex_engine.RecharSet::char_range('0', '9') +
    @regex_engine.RecharSet::char('_') +
    @regex_engine.RecharSet::char_range(
      regex_combining_mark_lo, regex_combining_mark_hi,
    ),
  category=c => {
    let ch = c.unsafe_to_char()
    if regex_is_word_char(ch) {
      @regex_engine.Category::word()
    } else if ch == '\n' {
      @regex_engine.Category::newline()
    } else {
      @regex_engine.Category::not_word()
    }
  },
)

///|
fn split_regex_flag_enabled(flags : String, flag : Char) -> Bool {
  for ch in flags {
    if ch == flag {
      return true
    }
  }
  false
}

///|
fn string_to_chars(s : String) -> Array[Char] {
  let out = []
  for ch in s {
    out.push(ch)
  }
  out
}

///|
fn chars_slice_to_string(
  chars : Array[Char],
  start : Int32,
  end_ : Int32,
) -> String {
  let buf = StringBuilder()
  for i in start..<end_ {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
priv struct CompiledRegexPattern {
  regex : @regex_engine.Regex
  group_names : ReadOnlyArray[String?]
  match_group : Int32
  lookbehind_width : Int32
  skip_empty_match : Bool
}

///|
priv struct RegexMatchData {
  start : Int32
  end_ : Int32
  result : @regex_engine.MatchResult
  match_group : Int32
}

///|
fn RegexMatchData::capture_group(
  self : RegexMatchData,
  index : Int32,
) -> (Int32, Int32)? {
  let index = if self.match_group != 0 && index >= self.match_group {
    index + 1
  } else {
    index
  }
  self.result.group(index)
}

///|
fn regex_is_extended_ws(ch : Char) -> Bool {
  is_ascii_ws(ch) || ch == '\f' || ch == '\u{0b}'
}

///|
fn regex_expand_shorthand_classes(pattern : String) -> String {
  let chars = string_to_chars(pattern)
  let len = chars.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < len {
    let ch = chars[i]
    if ch == '\\' && i + 1 < len {
      match chars[i + 1] {
        'd' => buf.write_string("[[:digit:]]")
        'D' => buf.write_string("[^[:digit:]]")
        's' => buf.write_string("[[:space:]]")
        'S' => buf.write_string("[^[:space:]]")
        'w' => buf.write_string("[[:word:]]")
        'W' => buf.write_string("[^[:word:]]")
        c => {
          buf.write_char('\\')
          buf.write_char(c)
        }
      }
      i += 2
      continue
    }
    buf.write_char(ch)
    i += 1
  }
  buf.to_string()
}

///|
fn regex_apply_extended_mode(pattern : String) -> String {
  let chars = string_to_chars(pattern)
  let len = chars.length()
  let buf = StringBuilder()
  let mut in_char_class = false
  let mut i = 0
  while i < len {
    let ch = chars[i]
    if ch == '\\' {
      buf.write_char(ch)
      if i + 1 < len {
        i += 1
        buf.write_char(chars[i])
      }
      i += 1
      continue
    }
    if !in_char_class && ch == '[' {
      in_char_class = true
      buf.write_char(ch)
      i += 1
      continue
    }
    if in_char_class && ch == ']' {
      in_char_class = false
      buf.write_char(ch)
      i += 1
      continue
    }
    if !in_char_class && ch == '#' {
      i += 1
      while i < len {
        let c = chars[i]
        if c == '\n' || c == '\r' {
          break
        }
        i += 1
      }
      continue
    }
    if !in_char_class && regex_is_extended_ws(ch) {
      i += 1
      continue
    }
    buf.write_char(ch)
    i += 1
  }
  buf.to_string()
}

///|
fn regex_rewrite_multiline(
  pattern : @regex_engine.Pattern,
) -> @regex_engine.Pattern {
  match pattern.desc {
    Char(_) => pattern
    Sequence(parts) =>
      @regex_engine.seq(parts.map(part => regex_rewrite_multiline(part)))
    Alternation(parts) =>
      @regex_engine.alt(parts.map(part => regex_rewrite_multiline(part)))
    Quantifier(q, part) =>
      @regex_engine.quantifier(regex_rewrite_multiline(part), q)
    Preference(pref, part) =>
      @regex_engine.preference(pref, regex_rewrite_multiline(part))
    Capture(name~, part) =>
      @regex_engine.capture(name?, regex_rewrite_multiline(part))
    Assertion(assertion) =>
      match assertion {
        StartOfInput => @regex_engine.start_of_line
        EndOfInput => @regex_engine.end_of_line
        _ => pattern
      }
  }
}

///|
const REGEX_MAX_WIDTH = 0x7fffffff

///|
fn regex_fixed_width(pattern : @regex_engine.Pattern) -> Int32? {
  match pattern.desc {
    Char(_) => Some(1)
    Assertion(_) => Some(0)
    Capture(inner, ..) | Preference(_, inner) => regex_fixed_width(inner)
    Sequence(parts) => {
      let mut width = 0
      for part in parts {
        guard regex_fixed_width(part) is Some(n) && n <= REGEX_MAX_WIDTH - width else {
          return None
        }
        width += n
      }
      Some(width)
    }
    Alternation(parts) => {
      guard parts.get(0) is Some(first) &&
        regex_fixed_width(first) is Some(width) else {
        return None
      }
      for i in 1..<parts.length() {
        if regex_fixed_width(parts[i]) != Some(width) {
          return None
        }
      }
      Some(width)
    }
    Quantifier(q, inner) => {
      guard q.max == Some(q.min) && regex_fixed_width(inner) is Some(n) else {
        return None
      }
      if q.min == 0 || n <= REGEX_MAX_WIDTH / q.min {
        Some(n * q.min)
      } else {
        None
      }
    }
  }
}

///|
fn regex_compile_pattern_uncached(
  pattern : String,
  flags : String,
) -> CompiledRegexPattern raise EvalError {
  let mut normalized = regex_expand_shorthand_classes(pattern)
  if split_regex_flag_enabled(flags, 'x') {
    normalized = regex_apply_extended_mode(normalized)
  }
  let (before, body, after) = @regex_parser.parse_with_context(
    profile=regex_unicode_profile,
    mode=String,
    caseless=split_regex_flag_enabled(flags, 'i'),
    normalized[:],
  ) catch {
    err => raise TypeError("Regex failure: " + err.to_string())
  }
  let lookbehind_width = match before {
    Some(pat) => {
      guard regex_fixed_width(pat) is Some(width) else {
        raise TypeError("Regex failure: lookbehind must have fixed width")
      }
      width
    }
    None => 0
  }
  // An empty capture name cannot occur in source. It marks the consumed span
  // while the DFA matches and records captures in the surrounding assertions.
  let parsed = if before is None && after is None {
    body
  } else {
    @regex_engine.seq([
      before.unwrap_or(@regex_engine.epsilon),
      @regex_engine.capture(name="", body),
      after.unwrap_or(@regex_engine.epsilon),
    ])
  }
  let parsed = if split_regex_flag_enabled(flags, 'm') ||
    split_regex_flag_enabled(flags, 'p') {
    regex_rewrite_multiline(parsed)
  } else {
    parsed
  }
  let regex = @regex_engine.compile(profile=regex_unicode_profile, parsed)
  let names = regex.group_names()
  let match_group = names.search(Some("")).unwrap_or(0)
  let group_names = if match_group == 0 {
    names
  } else {
    ReadOnlyArray::from_array([ for name in names if name != Some("") => name ])
  }
  {
    regex,
    group_names,
    match_group,
    lookbehind_width,
    skip_empty_match: split_regex_flag_enabled(flags, 'n'),
  }
}

///|
fn regex_compile_cache_key(pattern : String, flags : String) -> String {
  flags + "\u{0000}" + pattern
}

///|
/// Process-wide cache of compiled regex patterns keyed by flags and pattern.
/// Compilation is pure, so results are shared across compiled filters and
/// executions instead of recompiling for every input value. Once the cache
/// reaches its cap, new patterns compile without being stored so dynamic
/// patterns cannot grow it without bound.
let regex_compile_cache : Map[String, CompiledRegexPattern] = Map([])

///|
const REGEX_COMPILE_CACHE_LIMIT : Int32 = 256

///|
fn regex_compile_pattern(
  pattern : String,
  flags : String,
) -> CompiledRegexPattern raise EvalError {
  let key = regex_compile_cache_key(pattern, flags)
  match regex_compile_cache.get(key) {
    Some(compiled) => compiled
    None => {
      let compiled = regex_compile_pattern_uncached(pattern, flags)
      if regex_compile_cache.length() < REGEX_COMPILE_CACHE_LIMIT {
        regex_compile_cache[key] = compiled
      }
      compiled
    }
  }
}

///|
fn regex_slice_string(
  chars : Array[Char],
  start : Int32,
  end_ : Int32,
) -> String {
  chars_slice_to_string(chars, start, end_)
}

///|
fn regex_find_next_match(
  compiled : CompiledRegexPattern,
  input : Array[Char],
  search_start : Int32,
) -> RegexMatchData? {
  let len = input.length()
  let mut current_start = search_start
  while current_start <= len {
    let start = (current_start - compiled.lookbehind_width).max(0)
    guard compiled.regex.execute(input, start) is Some(result) &&
      result.group(compiled.match_group) is Some((match_start, end_)) else {
      return None
    }
    if compiled.skip_empty_match && match_start == end_ {
      if match_start == len {
        return None
      }
      current_start = match_start + 1
    } else {
      return Some({
        start: match_start,
        end_,
        result,
        match_group: compiled.match_group,
      })
    }
  }
  None
}

///|
fn regex_group_value_or_null(
  s : Array[Char],
  result : RegexMatchData,
  index : Int32,
) -> Value {
  match result.capture_group(index) {
    Some((start, end_)) => Value::string(regex_slice_string(s, start, end_))
    None => Value::null()
  }
}

///|
fn regex_capture_entry(
  s : Array[Char],
  result : RegexMatchData,
  group_names : ReadOnlyArray[String?],
  index : Int32,
) -> Value {
  let name_json = match group_names.get(index) {
    Some(Some(name)) => Value::string(name)
    _ => Value::null()
  }
  match result.capture_group(index) {
    Some((start, end_)) =>
      if start == end_ {
        Value::object_from_entries([
          ("offset", Value::number(start.to_double())),
          ("string", Value::string("")),
          ("length", Value::number(0.0)),
          ("name", name_json),
        ])
      } else {
        Value::object_from_entries([
          ("offset", Value::number(start.to_double())),
          ("length", Value::number((end_ - start).to_double())),
          ("string", Value::string(regex_slice_string(s, start, end_))),
          ("name", name_json),
        ])
      }
    None =>
      Value::object_from_entries([
        ("offset", Value::number(-1.0)),
        ("string", Value::null()),
        ("length", Value::number(0.0)),
        ("name", name_json),
      ])
  }
}

///|
fn regex_named_capture_object(
  s : Array[Char],
  result : RegexMatchData,
  group_names : ReadOnlyArray[String?],
) -> Value {
  let out = Map([])
  for i in 1..<group_names.length() {
    match group_names[i] {
      Some(name) => out[name] = regex_group_value_or_null(s, result, i)
      None => ()
    }
  }
  Value::object(out)
}

///|
fn regex_next_search_start(
  current_start : Int32,
  match_start : Int32,
  match_end : Int32,
  input_len : Int32,
) -> Int32? {
  if match_start == match_end {
    if match_start < input_len {
      Some(match_start + 1)
    } else {
      None
    }
  } else if match_end > current_start {
    Some(match_end)
  } else if match_start < input_len {
    Some(match_start + 1)
  } else {
    None
  }
}

///|
fn regex_has_match(
  text : String,
  pattern : String,
  flags : String,
) -> Bool raise EvalError {
  let compiled = regex_compile_pattern(pattern, flags)
  let s = string_to_chars(text)
  regex_find_next_match(compiled, s, 0) is Some(_)
}

///|
fn regex_scan_values(
  text : String,
  pattern : String,
  flags : String,
) -> Array[Value] raise EvalError {
  let compiled = regex_compile_pattern(pattern, flags)
  let s = string_to_chars(text)
  let mut search_start = 0
  let len = s.length()
  let has_captures = compiled.group_names.length() > 1
  let out = []
  while search_start <= len {
    match regex_find_next_match(compiled, s, search_start) {
      Some(found) => {
        if has_captures {
          let groups = []
          for i in 1..<compiled.group_names.length() {
            groups.push(regex_group_value_or_null(s, found, i))
          }
          out.push(Value::array(groups))
        } else {
          out.push(
            Value::string(regex_slice_string(s, found.start, found.end_)),
          )
        }
        match
          regex_next_search_start(search_start, found.start, found.end_, len) {
          Some(next_start) => {
            search_start = next_start
            continue
          }
          None => return out
        }
      }
      None => return out
    }
  }
  out
}

///|
fn regex_split_tokens(
  text : String,
  pattern : String,
  flags : String,
) -> Array[Value] raise EvalError {
  let compiled = regex_compile_pattern(pattern, flags)
  let s = string_to_chars(text)
  let mut search_start = 0
  let mut token_start = 0
  let len = s.length()
  let out = []
  while search_start <= len {
    match regex_find_next_match(compiled, s, search_start) {
      Some(found) => {
        out.push(Value::string(regex_slice_string(s, token_start, found.start)))
        token_start = found.end_
        match
          regex_next_search_start(search_start, found.start, found.end_, len) {
          Some(next_start) => {
            search_start = next_start
            continue
          }
          None => {
            out.push(Value::string(regex_slice_string(s, token_start, len)))
            return out
          }
        }
      }
      None => {
        out.push(Value::string(regex_slice_string(s, token_start, len)))
        return out
      }
    }
  }
  out
}

///|
fn regex_match_objects(
  text : String,
  pattern : String,
  flags : String,
) -> Array[Value] raise EvalError {
  let compiled = regex_compile_pattern(pattern, flags)
  let s = string_to_chars(text)
  let global = split_regex_flag_enabled(flags, 'g')
  let mut search_start = 0
  let len = s.length()
  let out = []
  while search_start <= len {
    match regex_find_next_match(compiled, s, search_start) {
      Some(found) => {
        let captures = []
        for i in 1..<compiled.group_names.length() {
          captures.push(regex_capture_entry(s, found, compiled.group_names, i))
        }
        out.push(
          Value::object_from_entries([
            ("offset", Value::number(found.start.to_double())),
            ("length", Value::number((found.end_ - found.start).to_double())),
            (
              "string",
              Value::string(regex_slice_string(s, found.start, found.end_)),
            ),
            ("captures", Value::array(captures)),
          ]),
        )
        if !global {
          return out
        }
        match
          regex_next_search_start(search_start, found.start, found.end_, len) {
          Some(next_start) => {
            search_start = next_start
            continue
          }
          None => return out
        }
      }
      None => return out
    }
  }
  out
}

///|
fn regex_capture_objects(
  text : String,
  pattern : String,
  flags : String,
) -> Array[Value] raise EvalError {
  let compiled = regex_compile_pattern(pattern, flags)
  let s = string_to_chars(text)
  let global = split_regex_flag_enabled(flags, 'g')
  let mut search_start = 0
  let len = s.length()
  let out = []
  while search_start <= len {
    match regex_find_next_match(compiled, s, search_start) {
      Some(found) => {
        out.push(regex_named_capture_object(s, found, compiled.group_names))
        if !global {
          return out
        }
        match
          regex_next_search_start(search_start, found.start, found.end_, len) {
          Some(next_start) => {
            search_start = next_start
            continue
          }
          None => return out
        }
      }
      None => return out
    }
  }
  out
}

///|
fn regex_apply_replacement_chunks(
  variants : Array[Array[String]],
  replacements : Array[String],
  matched : String,
) -> Array[Array[String]] {
  if replacements.length() == 0 {
    if matched.length() == 0 {
      return variants
    }
    for variant in variants {
      variant.push(matched)
    }
    return variants
  }
  if variants.length() == 1 && replacements.length() > 1 {
    let base_chunks = variants[0]
    let out : Array[Array[String]] = []
    for replacement in replacements {
      let next_chunks = base_chunks.copy()
      if replacement.length() > 0 {
        next_chunks.push(replacement)
      }
      out.push(next_chunks)
    }
    return out
  }
  let out : Array[Array[String]] = []
  for i in 0..<variants.length() {
    let next_chunks = variants[i].copy()
    if i < replacements.length() && replacements[i].length() > 0 {
      next_chunks.push(replacements[i])
    }
    out.push(next_chunks)
  }
  out
}

///|
fn regex_join_chunks(chunks : Array[String]) -> String {
  let buf = StringBuilder()
  for chunk in chunks {
    buf.write_string(chunk)
  }
  buf.to_string()
}

///|
fn regex_substitute_values(
  runtime : RuntimeContext,
  text : String,
  pattern : String,
  replacement_filter : Filter,
  flags : String,
  env : Map[String, Value],
  global~ : Bool,
  replacement_error : String,
) -> Array[String] raise EvalError {
  let compiled = regex_compile_pattern(pattern, flags)
  let s = string_to_chars(text)
  let len = s.length()
  let mut search_start = 0
  let mut token_start = 0
  let mut variants : Array[Array[String]] = [[]]
  while search_start <= len {
    match regex_find_next_match(compiled, s, search_start) {
      Some(found) => {
        let prefix = regex_slice_string(s, token_start, found.start)
        if prefix.length() > 0 {
          for variant in variants {
            variant.push(prefix)
          }
        }
        let replacement_input = regex_named_capture_object(
          s,
          found,
          compiled.group_names,
        )
        let replacement_values_json = execute_with_runtime(
          runtime, replacement_filter, replacement_input, env,
        )
        let replacement_values = []
        for value in replacement_values_json {
          match value {
            String(text) => replacement_values.push(text)
            _ => raise TypeError(replacement_error)
          }
        }
        let matched = regex_slice_string(s, found.start, found.end_)
        variants = regex_apply_replacement_chunks(
          variants, replacement_values, matched,
        )
        token_start = found.end_
        if !global {
          let suffix = regex_slice_string(s, token_start, len)
          if suffix.length() > 0 {
            for variant in variants {
              variant.push(suffix)
            }
          }
          let out = []
          for chunks in variants {
            out.push(regex_join_chunks(chunks))
          }
          return out
        }
        match
          regex_next_search_start(search_start, found.start, found.end_, len) {
          Some(next_start) => {
            search_start = next_start
            continue
          }
          None => {
            let suffix = regex_slice_string(s, token_start, len)
            if suffix.length() > 0 {
              for variant in variants {
                variant.push(suffix)
              }
            }
            let out = []
            for chunks in variants {
              out.push(regex_join_chunks(chunks))
            }
            return out
          }
        }
      }
      None => {
        let suffix = regex_slice_string(s, token_start, len)
        if suffix.length() > 0 {
          for variant in variants {
            variant.push(suffix)
          }
        }
        let out = []
        for chunks in variants {
          out.push(regex_join_chunks(chunks))
        }
        return out
      }
    }
  }
  let suffix = regex_slice_string(s, token_start, len)
  if suffix.length() > 0 {
    for variant in variants {
      variant.push(suffix)
    }
  }
  let out = []
  for chunks in variants {
    out.push(regex_join_chunks(chunks))
  }
  out
}
