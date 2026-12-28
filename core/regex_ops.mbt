///|
let regex_unicode_word_set : @regex_engine.RecharSet = @regex_unicode.unicode_word_set()

///|
let regex_unicode_profile : @regex_engine.Profile = @regex_engine.Profile::new(
  valid=@regex_unicode.unicode_valid_set(),
  word=regex_unicode_word_set,
  category=c => {
    if regex_unicode_word_set.contains(c) {
      @regex_engine.Category::word()
    } else if c == '\n'.to_int() {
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
fn regex_pattern_may_need_multi_fold(pattern : String, flags : String) -> Bool {
  let case_fold_active = split_regex_flag_enabled(flags, 'i') ||
    pattern.contains("(?i")
  if !case_fold_active {
    return false
  }
  if split_regex_flag_enabled(flags, 'x') {
    return true
  }
  let chars = string_to_chars(pattern)
  let mut i = 0
  while i < chars.length() {
    let ch = chars[i]
    if ch == '\\' {
      if i + 1 < chars.length() && chars[i + 1] == 'u' {
        return true
      }
      i += 2
      continue
    }
    if ch == '[' && i + 1 < chars.length() && chars[i + 1] == ':' {
      return true
    }
    if @regex_unicode.unicode_is_multi_fold_target(ch.to_int()) {
      return true
    }
    if i + 1 < chars.length() {
      let pair = [ch.to_int(), chars[i + 1].to_int()]
      if @regex_unicode.unicode_is_multi_fold_key(
          ReadOnlyArray::from_array(pair),
        ) {
        return true
      }
    }
    if i + 2 < chars.length() {
      let triple = [ch.to_int(), chars[i + 1].to_int(), chars[i + 2].to_int()]
      if @regex_unicode.unicode_is_multi_fold_key(
          ReadOnlyArray::from_array(triple),
        ) {
        return true
      }
    }
    i += 1
  }
  false
}

///|
fn regex_error_hint(message : String) -> String {
  match message.find(": ") {
    Some(index) => message.exact_view(start=index + 2).to_owned()
    None => message
  }
}

///|
fn regex_jq_error_message(message : String) -> String {
  let hint = regex_error_hint(message)
  if hint == "Invalid character class range" {
    "empty range in char class"
  } else if hint == "Unclosed character class" {
    "premature end of char-class"
  } else if hint == "Unclosed group" {
    "end pattern with unmatched parenthesis"
  } else if hint == "Invalid quantifier" {
    "upper is smaller than lower in repeat range"
  } else if hint == "Invalid backreference" {
    "invalid backref number/name"
  } else if hint == "Unclosed character property" {
    "end pattern with unmatched parenthesis"
  } else if hint.has_prefix("Invalid character property name ") {
    "invalid" + hint.exact_view(start=7).to_owned()
  } else if hint == "Too long wide-char value" {
    "too long wide-char value"
  } else if hint == "Invalid code point value" {
    "invalid code point value"
  } else if hint.has_prefix("Invalid group name ") {
    "invalid" + hint.exact_view(start=7).to_owned()
  } else if hint == "Group name is empty" {
    "group name is empty"
  } else if hint == "End pattern at control" {
    "end pattern at control"
  } else if hint == "Quantifier too large" {
    "too big number for repeat range"
  } else {
    hint
  }
}

///|
fn regex_pattern_needs_multi_fold_compression(
  pattern : @regex_engine.Pattern,
) -> Bool {
  match pattern.desc {
    Char(_) | Assertion(_) => false
    Sequence(parts) => {
      let flat : Array[@regex_engine.Pattern] = []
      fn collect(parts : ReadOnlyArray[@regex_engine.Pattern]) {
        for part in parts {
          match part.desc {
            Sequence(inner) => collect(inner)
            _ => flat.push(part)
          }
        }
      }
      collect(parts)
      let mut i = 0
      while i < flat.length() {
        if regex_pattern_needs_multi_fold_compression(flat[i]) {
          return true
        }
        let mut len = 2
        while len <= 3 {
          if i + len <= flat.length() {
            let sets : Array[@regex_engine.RecharSet] = []
            let mut ok = true
            let mut j = 0
            while j < len {
              match flat[i + j].desc {
                Char(cs) => sets.push(cs)
                _ => {
                  ok = false
                  break
                }
              }
              j += 1
            }
            if ok {
              match
                @regex_unicode.unicode_multi_fold_targets_for_sets(
                  ReadOnlyArray::from_array(sets),
                ) {
                Some(_) => return true
                None => ()
              }
            }
          }
          len += 1
        }
        i += 1
      }
      false
    }
    Alternation(parts) => {
      for part in parts {
        if regex_pattern_needs_multi_fold_compression(part) {
          return true
        }
      }
      false
    }
    Quantifier(_, inner) | Preference(_, inner) | Capture(inner, ..) =>
      regex_pattern_needs_multi_fold_compression(inner)
  }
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
priv enum CompiledRegexBackend {
  Fast(@regex_engine.Regex, Int32, Int32)
  Backtrack(@regex_backtrack.CompiledRegex)
}

///|
priv struct CompiledRegexPattern {
  backend : CompiledRegexBackend
  group_names : ReadOnlyArray[String?]
  skip_empty_match : Bool
  longest : Bool
}

///|
priv struct RegexMatchData {
  start : Int32
  end_ : Int32
  captures : ReadOnlyArray[(Int32, Int32)?]
}

///|
fn RegexMatchData::capture_group(
  self : RegexMatchData,
  index : Int32,
) -> (Int32, Int32)? {
  match self.captures.get(index) {
    Some(value) => value
    None => None
  }
}

///|
fn regex_is_extended_ws(ch : Char) -> Bool {
  is_ascii_ws(ch) || ch == '\f' || ch == '\u{0b}'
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
fn regex_fixed_width(pattern : @regex_engine.Pattern) -> Int32? {
  match pattern.desc {
    Char(_) => Some(1)
    Assertion(_) => Some(0)
    Capture(inner, ..) | Preference(_, inner) => regex_fixed_width(inner)
    Sequence(parts) => {
      let mut width = 0
      for part in parts {
        guard regex_fixed_width(part) is Some(n) && n <= max_regex_width - width else {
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
      if q.min == 0 || n <= max_regex_width / q.min {
        Some(n * q.min)
      } else {
        None
      }
    }
  }
}

///|
fn regex_compile_fast_pattern_result(
  pattern : String,
  flags : String,
) -> (CompiledRegexPattern?, String) {
  let mut normalized = pattern
  if split_regex_flag_enabled(flags, 'x') {
    normalized = regex_apply_extended_mode(normalized)
  }
  let parsed = Some(
    @regex_parser.parse_with_context(
      profile=regex_unicode_profile,
      mode=String,
      caseless=split_regex_flag_enabled(flags, 'i'),
      dot_all=split_regex_flag_enabled(flags, 'm') ||
        split_regex_flag_enabled(flags, 'p'),
      normalized[:],
    ),
  ) catch {
    err => return (None, err.to_string())
  }
  let (before, body, after) = parsed.unwrap()
  let before_needs = match before {
    Some(pat) => regex_pattern_needs_multi_fold_compression(pat)
    None => false
  }
  let after_needs = match after {
    Some(pat) => regex_pattern_needs_multi_fold_compression(pat)
    None => false
  }
  if regex_pattern_needs_multi_fold_compression(body) ||
    before_needs ||
    after_needs {
    return (None, "")
  }
  let lookbehind_width = match before {
    Some(pat) => {
      guard regex_fixed_width(pat) is Some(width) else {
        return (None, "lookbehind must have fixed width")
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
  let regex = @regex_engine.compile(profile=regex_unicode_profile, parsed)
  let names = regex.group_names()
  let match_group = names.search(Some("")).unwrap_or(0)
  let group_names = if match_group == 0 {
    names
  } else {
    ReadOnlyArray::from_array([ for name in names if name != Some("") => name ])
  }
  (
    Some({
      backend: Fast(regex, match_group, lookbehind_width),
      group_names,
      skip_empty_match: split_regex_flag_enabled(flags, 'n'),
      longest: false,
    }),
    "",
  )
}

///|
fn regex_compile_backtrack_pattern_result(
  pattern : String,
  flags : String,
) -> (@regex_backtrack.CompiledRegex?, String) {
  try {
    let compiled = @regex_backtrack.compile(
      profile=regex_unicode_profile,
      pattern,
      caseless=split_regex_flag_enabled(flags, 'i'),
      dot_all=split_regex_flag_enabled(flags, 'm') ||
        split_regex_flag_enabled(flags, 'p'),
      extended=split_regex_flag_enabled(flags, 'x'),
    )
    (Some(compiled), "")
  } catch {
    err => (None, Show::to_string(err))
  }
}

///|
fn regex_compile_pattern_uncached(
  pattern : String,
  flags : String,
) -> CompiledRegexPattern raise EvalError {
  let longest = split_regex_flag_enabled(flags, 'l')
  let use_fast = !longest &&
    !regex_pattern_may_need_multi_fold(pattern, flags) &&
    !pattern.contains("\\u") &&
    !pattern.contains("(?<=") &&
    !pattern.contains("(?<!")
  if use_fast {
    let (fast, fast_error) = regex_compile_fast_pattern_result(pattern, flags)
    match fast {
      Some(compiled) => return compiled
      None => {
        let (backtrack, backtrack_error) = regex_compile_backtrack_pattern_result(
          pattern, flags,
        )
        match backtrack {
          Some(compiled) =>
            return {
              backend: Backtrack(compiled),
              group_names: compiled.group_names(),
              skip_empty_match: split_regex_flag_enabled(flags, 'n'),
              longest: false,
            }
          None => {
            let message = if backtrack_error.is_empty() {
              fast_error
            } else {
              backtrack_error
            }
            raise TypeError("Regex failure: " + regex_jq_error_message(message))
          }
        }
      }
    }
  }
  let (backtrack, backtrack_error) = regex_compile_backtrack_pattern_result(
    pattern, flags,
  )
  match backtrack {
    Some(compiled) =>
      {
        backend: Backtrack(compiled),
        group_names: compiled.group_names(),
        skip_empty_match: split_regex_flag_enabled(flags, 'n'),
        longest,
      }
    None =>
      raise TypeError(
        "Regex failure: " + regex_jq_error_message(backtrack_error),
      )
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
fn regex_compile_pattern(
  pattern : String,
  flags : String,
) -> CompiledRegexPattern raise EvalError {
  let key = regex_compile_cache_key(pattern, flags)
  match regex_compile_cache.get(key) {
    Some(compiled) => compiled
    None => {
      let compiled = regex_compile_pattern_uncached(pattern, flags)
      if regex_compile_cache.length() < regex_compile_cache_limit {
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
    match compiled.backend {
      Fast(regex, match_group, lookbehind_width) => {
        let start = (current_start - lookbehind_width).max(0)
        guard regex.execute(input, start) is Some(result) &&
          result.group(match_group) is Some((match_start, end_)) else {
          return None
        }
        if compiled.skip_empty_match && match_start == end_ {
          if match_start == len {
            return None
          }
          current_start = match_start + 1
        } else {
          let captures : Array[(Int32, Int32)?] = [Some((match_start, end_))]
          for i in 1..<compiled.group_names.length() {
            let engine_index = if match_group != 0 && i >= match_group {
              i + 1
            } else {
              i
            }
            captures.push(result.group(engine_index))
          }
          return Some({
            start: match_start,
            end_,
            captures: ReadOnlyArray::from_array(captures),
          })
        }
      }
      Backtrack(backtrack) =>
        match
          @regex_backtrack.find_at(
            backtrack,
            input,
            current_start,
            search_start,
            compiled.longest,
          ) {
          Some(result) => {
            guard result.capture(0) is Some((match_start, end_)) else {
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
                captures: result.captures,
              })
            }
          }
          None => current_start += 1
        }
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
