// Copyright 2026 International Digital Economy Academy
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

///|
priv type Parser

///|
priv enum CharOrClass {
  Char(Rechar)
  Class(RecharSet)
}

///|
const MAX_QUANT = 256

///|
fn Parser::class_atom(
  rest : StringView,
  ctx~ : ParserContext,
) -> (StringView, CharOrClass) raise ParserError {
  lexmatch rest with longest {
    (re"^\\[dDsSwW]", after=_) =>
      raise ctx.error_at(rest, HINT_USE_POSIX_CHARACTER_CLASS)
    (re"^\\b", after=rest) => (rest, Char('\b'))
    (re"^\\f", after=rest) => (rest, Char('\f'))
    (re"^\\n", after=rest) => (rest, Char('\n'))
    (re"^\\r", after=rest) => (rest, Char('\r'))
    (re"^\\t", after=rest) => (rest, Char('\t'))
    (re"^\\x" + (re"[0-9A-Fa-f]{2}" as hex), after=rest) => {
      if ctx.mode is String {
        raise ctx.error_at(rest, HINT_BYTE_ESCAPE_NOT_ALLOWED)
      }
      (rest, Char(hex2i(hex)))
    }
    (re"^\\u" + (re"[0-9A-Fa-f]{4}" as hex), after=rest2) => {
      if ctx.mode is Bytes {
        raise ctx.error_at(rest, HINT_UNICODE_ESCAPE_NOT_ALLOWED)
      }
      let c = hex2i(hex)
      guard ctx.profile.valid.contains(c) else {
        raise ctx.error_at(rest, HINT_CHARACTER_OUT_OF_RANGE)
      }
      (rest2, Char(c))
    }
    (re"^\\u[{]" + (re"[0-9A-Fa-f]{1,6}" as hex) + re"[}]", after=rest) => {
      if ctx.mode is Bytes {
        raise ctx.error_at(rest, HINT_UNICODE_ESCAPE_NOT_ALLOWED)
      }
      let c = hex2i(hex)
      guard ctx.profile.valid.contains(c) else {
        raise ctx.error_at(rest, HINT_CHARACTER_OUT_OF_RANGE)
      }
      (rest, Char(c))
    }
    (re"^\\" + (re"[\^$\\.*+?()\[\]{}|/\"\-:&]" as c), after=rest) =>
      (rest, Char(c.to_int()))
    (re"^\[:ascii:\]", after=rest) => (rest, Class(posix_cset_ascii))
    (re"^\[:upper:\]", after=rest) => (rest, Class(posix_cset_upper))
    (re"^\[:lower:\]", after=rest) => (rest, Class(posix_cset_lower))
    (re"^\[:alpha:\]", after=rest) => (rest, Class(posix_cset_alpha))
    (re"^\[:alnum:\]", after=rest) => (rest, Class(posix_cset_alnum))
    (re"^\[:digit:\]", after=rest) => (rest, Class(posix_cset_digit))
    (re"^\[:xdigit:\]", after=rest) => (rest, Class(posix_cset_xdigit))
    (re"^\[:blank:\]", after=rest) => (rest, Class(posix_cset_blank))
    (re"^\[:space:\]", after=rest) => (rest, Class(posix_cset_space))
    (re"^\[:word:\]", after=rest) => (rest, Class(ctx.profile.word))
    (re"^\[:[A-Za-z0-9_\-]+:\]", after=_) =>
      raise ctx.error_at(rest, HINT_UNSUPPORTED_POSIX_CLASS)
    (re"^\[:", after=_) => raise ctx.error_at(rest, HINT_INVALID_POSIX_CLASS)
    (re"^." as c, after=rest) => {
      guard ctx.profile.valid.contains(c.to_int()) else {
        raise ctx.error_at(rest, HINT_CHARACTER_OUT_OF_RANGE)
      }
      (rest, Char(c.to_int()))
    }
    _ => panic()
  }
}

///|
fn Parser::class_contents(
  rest : StringView,
  ctx~ : ParserContext,
) -> (StringView, RecharSet) raise ParserError {
  outer~: for rest = rest, char_set = RecharSet::empty() {
    match rest {
      [] => raise ctx.error_at(rest, HINT_UNCLOSED_CHAR_CLASS)
      [']', ..] => break outer~ (rest, char_set)
      _ => {
        let (rest, left) = match rest {
          ['[', ':', ..] =>
            // POSIX character class like [:digit:], handled by class_atom
            Parser::class_atom(rest, ctx~)
          ['[', ..] =>
            raise ctx.error_at(rest, HINT_UNSUPPORTED_NESTED_CHAR_CLASS)
          _ => Parser::class_atom(rest, ctx~)
        }
        let (rest, left_set) = match left {
          Char(c) =>
            match rest {
              ['-', '-', ..] =>
                raise ctx.error_at(rest, HINT_UNSUPPORTED_CLASS_SET_EXPRESSION)
              ['-', ']', ..] =>
                raise ctx.error_at(rest, offset=1, HINT_UNEXPECTED_CHAR)
              ['-', .. rest] => {
                let (rest2, right) = Parser::class_atom(rest, ctx~)
                match right {
                  Char(c2) => {
                    guard c <= c2 else {
                      raise ctx.error_at(rest, HINT_INVALID_CHAR_RANGE)
                    }
                    (rest2, RecharSet::char_range(c, c2))
                  }
                  Class(_) =>
                    raise ctx.error_at(
                      rest,
                      offset=1,
                      HINT_CHAR_RANGE_OVER_SETS,
                    )
                }
              }
              _ => (rest, RecharSet::char(c))
            }
          Class(cs) => (rest, cs)
        }
        let char_set = char_set + left_set
        match rest {
          [.. "--", ..] =>
            raise ctx.error_at(rest, HINT_UNSUPPORTED_CLASS_SET_EXPRESSION)
          [.. "&&", ..] =>
            raise ctx.error_at(rest, HINT_UNSUPPORTED_CLASS_SET_EXPRESSION)
          _ => continue outer~ rest, char_set
        }
      }
    }
  }
}

///|
fn Parser::character_class(
  rest : StringView,
  ctx~ : ParserContext,
) -> (StringView, RecharSet) raise ParserError {
  let (rest, neg) = match rest {
    ['[', '^', .. rest] => (rest, true)
    ['[', .. rest] => (rest, false)
    _ => raise ctx.error_at(rest, HINT_UNEXPECTED_CHAR)
  }
  let (rest, char_set) = Parser::class_contents(rest, ctx~)
  match rest {
    [']', .. rest] =>
      (rest, if neg { ctx.profile.valid - char_set } else { char_set })
    [] => raise ctx.error_at(rest, HINT_UNCLOSED_CHAR_CLASS)
    _ => panic()
  }
}

///|
fn Parser::quantifier_opt(
  rest : StringView,
  ctx~ : ParserContext,
) -> (StringView, Quantifier?) raise ParserError {
  let (rest, range) = lexmatch rest with longest {
    (re"^\*", after=rest) => (rest, Some((0, None)))
    (re"^\+", after=rest) => (rest, Some((1, None)))
    (re"^\?", after=rest) => (rest, Some((0, Some(1))))
    (re"^[{]" + (re"[0-9]+" as min) + re"[}]", after=rest) => {
      let min = Parser::quant_bound(min, ctx~)
      (rest, Some((min, Some(min))))
    }
    (re"^[{]" + (re"[0-9]+" as min) + re",[}]", after=rest) => {
      let min = Parser::quant_bound(min, ctx~)
      (rest, Some((min, None)))
    }
    (
      re"^[{]" +
      (re"[0-9]+" as min) +
      re"," +
      (re"[0-9]+" as max) +
      re"[}]",
      after=rest,
    ) => {
      let min = Parser::quant_bound(min, ctx~)
      let max = Parser::quant_bound(max, ctx~)
      guard min <= max else {
        raise ctx.error_at(rest, HINT_INVALID_QUANTIFIER)
      }
      (rest, Some((min, Some(max))))
    }
    (re"^[{]", after=_) => raise ctx.error_at(rest, HINT_INVALID_QUANTIFIER)
    _ => (rest, None)
  }
  match range {
    Some((min, max)) => {
      let rest0 = rest
      let (rest, mode) = match rest {
        ['?', .. rest] => (rest, QuantifierMode::NonGreedy)
        ['+', ..] =>
          raise ctx.error_at(rest0, HINT_UNSUPPORTED_POSSESSIVE_QUANTIFIER)
        _ => (rest, Greedy)
      }
      (rest, Some({ min, max, mode, }))
    }
    None => (rest, None)
  }
}

///|
fn Parser::quant_bound(
  digits : StringView,
  ctx~ : ParserContext,
) -> Int32 raise ParserError {
  let mut value = 0
  for c in digits {
    let digit = c.to_int() - '0'.to_int()
    let next = value * 10 + digit
    guard next <= MAX_QUANT else {
      raise ctx.error_at(digits, HINT_QUANTIFIER_TOO_LARGE)
    }
    value = next
  }
  value
}

///|
fn Parser::term(
  rest : StringView,
  ctx~ : ParserContext,
) -> (StringView, @re.Pattern) raise ParserError {
  let (rest, pat, is_assertion) = lexmatch rest with longest {
    (re"^\^", after=rest) => (rest, @re.start_of_input, true)
    (re"^\$", after=rest) => (rest, @re.end_of_input, true)
    (re"^\\b", after=rest) =>
      (rest, @re.alt([@re.start_of_word, @re.end_of_word]), true)
    (re"^\\B", after=rest) => (rest, @re.not_word_boundary, true)
    (re"^\\[dDsSwW]", after=_) =>
      raise ctx.error_at(rest, HINT_USE_POSIX_CHARACTER_CLASS)
    (re"^\\f", after=rest) => (rest, @re.char(@re.RecharSet::char('\f')), false)
    (re"^\\n", after=rest) => (rest, @re.char(@re.RecharSet::char('\n')), false)
    (re"^\\r", after=rest) => (rest, @re.char(@re.RecharSet::char('\r')), false)
    (re"^\\t", after=rest) => (rest, @re.char(@re.RecharSet::char('\t')), false)
    (re"^\\v", after=rest) =>
      (rest, @re.char(@re.RecharSet::char('\u{0b}')), false)
    (re"^\\x" + (re"[0-9A-Fa-f]{2}" as hex), after=rest) => {
      if ctx.mode is String {
        raise ctx.error_at(rest, HINT_BYTE_ESCAPE_NOT_ALLOWED)
      }
      (rest, @re.char(@re.RecharSet::char(hex2i(hex))), false)
    }
    (re"^\\u" + (re"[0-9A-Fa-f]{4}" as hex), after=rest) => {
      if ctx.mode is Bytes {
        raise ctx.error_at(rest, HINT_UNICODE_ESCAPE_NOT_ALLOWED)
      }
      let c = hex2i(hex)
      guard ctx.profile.valid.contains(c) else {
        raise ctx.error_at(rest, HINT_CHARACTER_OUT_OF_RANGE)
      }
      (rest, @re.char(@re.RecharSet::char(c)), false)
    }
    (re"^\\u[{]" + (re"[0-9A-Fa-f]{1,6}" as hex) + re"[}]", after=rest) => {
      if ctx.mode is Bytes {
        raise ctx.error_at(rest, HINT_UNICODE_ESCAPE_NOT_ALLOWED)
      }
      let c = hex2i(hex)
      guard ctx.profile.valid.contains(c) else {
        raise ctx.error_at(rest, HINT_CHARACTER_OUT_OF_RANGE)
      }
      (rest, @re.char(@re.RecharSet::char(c)), false)
    }
    (re"^\\" + (re"[\^$\\.*+?()\[\]{}|/\"]" as c), after=rest) =>
      (rest, @re.char(@re.RecharSet::char(c.to_int())), false)
    (re"^\\.", after=_) => raise ctx.error_at(rest, HINT_INVALID_ESCAPE)
    (re"^\.", after=rest) => (rest, @re.char(ctx.profile.valid), false)
    (re"^\(\?=", after=_) =>
      raise ctx.error_at(rest, HINT_UNSUPPORTED_LOOKAHEAD)
    (re"^\(\?!", after=_) =>
      raise ctx.error_at(rest, HINT_UNSUPPORTED_NEGATIVE_LOOKAHEAD)
    (re"^\(\?<=", after=_) =>
      raise ctx.error_at(rest, HINT_UNSUPPORTED_LOOKBEHIND)
    (re"^\(\?<!", after=_) =>
      raise ctx.error_at(rest, HINT_UNSUPPORTED_NEGATIVE_LOOKBEHIND)
    (re"^\(\?<" + (re"[A-Za-z_][A-Za-z0-9_]*" as name) + re">", after=rest) => {
      let (rest, pat) = Parser::parse_group_continue(rest, ctx~)
      (rest, @re.capture(name=name.to_owned(), pat), false)
    }
    (re"^\(\?:", after=rest) => {
      let (rest, pat) = Parser::parse_group_continue(rest, ctx~)
      (rest, pat, false)
    }
    (re"^\(\?<", after=_) => raise ctx.error_at(rest, HINT_INVALID_GROUP)
    (re"^\(\?" + (re"[A-Za-z]+" as modifier) + re":", after=rest) =>
      match modifier {
        "i" => {
          let need_process = !ctx.ignore_case
          let (rest, pat) = Parser::parse_group_continue(rest, ctx={
            ..ctx,
            ignore_case: true,
          })
          (
            rest,
            if need_process {
              pattern_map_char(pat, ignore_case)
            } else {
              pat
            },
            false,
          )
        }
        _ => raise ctx.error_at(rest, HINT_INVALID_GROUP)
      }
    (re"^\(", after=rest) => {
      let (rest, pat) = Parser::parse_group_continue(rest, ctx~)
      (rest, @re.capture(pat), false)
    }
    (re"^\[:", after=_) => raise ctx.error_at(rest, HINT_BARE_POSIX_CLASS)
    (re"^\[", after=_) => {
      let (rest, char_set) = Parser::character_class(rest, ctx~)
      (rest, @re.char(char_set), false)
    }
    (re"^[\^$\\.*+?()\[\]{}|]", after=_) =>
      raise ctx.error_at(rest, HINT_UNEXPECTED_CHAR)
    (re"^." as c, after=rest2) => {
      guard ctx.profile.valid.contains(c.to_int()) else {
        raise ctx.error_at(rest, HINT_CHARACTER_OUT_OF_RANGE)
      }
      (rest2, @re.char(@re.RecharSet::char(c.to_int())), false)
    }
    _ => raise ctx.error_at(rest, HINT_UNEXPECTED_CHAR)
  }
  if !is_assertion {
    let (rest, quantifier) = Parser::quantifier_opt(rest, ctx~)
    match quantifier {
      Some(q) => (rest, @re.quantifier(pat, q))
      None => (rest, pat)
    }
  } else {
    (rest, pat)
  }
}

///|
fn Parser::alternative(
  rest : StringView,
  ctx~ : ParserContext,
  stop_at_lookahead~ : Bool = false,
) -> (StringView, Pattern) raise ParserError {
  let seq = []
  let rest = for rest = rest {
    match rest {
      [] | ['|' | ')', ..] => break rest
      ['(', '?', '=', ..] if stop_at_lookahead => break rest
      _ => {
        let (rest, pat) = Parser::term(rest, ctx~)
        seq.push(pat)
        continue rest
      }
    }
  }
  (rest, @re.seq(ReadOnlyArray::from_array(seq)))
}

///|
fn Parser::parse_group_continue(
  rest : StringView,
  ctx~ : ParserContext,
) -> (StringView, Pattern) raise ParserError {
  if ctx.depth >= MAX_GROUP_DEPTH {
    raise ctx.error_at(rest, HINT_GROUP_NESTING_TOO_DEEP)
  }
  let inner_ctx = { ..ctx, depth: ctx.depth + 1, }
  let (rest, pat) = Parser::disjunction(rest, ctx=inner_ctx)
  match rest {
    [')', .. rest] => (rest, pat)
    [] => raise ctx.error_at(rest, HINT_UNCLOSED_GROUP)
    _ => raise ctx.error_at(rest, HINT_UNEXPECTED_CHAR)
  }
}

///|
fn Parser::disjunction(
  rest : StringView,
  ctx~ : ParserContext,
) -> (StringView, Pattern) raise ParserError {
  let (rest, alt) = Parser::alternative(rest, ctx~)
  Parser::remaining_alternatives(rest, alt, ctx~)
}

///|
fn Parser::remaining_alternatives(
  rest : StringView,
  first : Pattern,
  ctx~ : ParserContext,
) -> (StringView, Pattern) raise ParserError {
  let alts = [first]
  let rest = for rest = rest {
    match rest {
      ['|', .. rest] => {
        let (rest, pat) = Parser::alternative(rest, ctx~)
        alts.push(pat)
        continue rest
      }
      _ => break rest
    }
  }
  (rest, @re.alt(ReadOnlyArray::from_array(alts)))
}

///|
pub fn parse(
  profile~ : Profile,
  mode~ : Mode,
  pattern : StringView,
) -> Pattern raise ParserError {
  let ctx = ParserContext::new(profile~, base=pattern.start_offset(), mode~)
  let (rest, pat) = Parser::disjunction(pattern, ctx~)
  if !rest.is_empty() {
    raise ctx.error_at(rest, HINT_UNEXPECTED_CHAR)
  }
  pat
}

///|
/// Parse positive assertions at the edges of a single top-level sequence.
pub fn parse_with_context(
  profile~ : Profile,
  mode~ : Mode,
  caseless~ : Bool,
  pattern : StringView,
) -> (Pattern?, Pattern, Pattern?) raise ParserError {
  let ctx = ParserContext::new(profile~, base=pattern.start_offset(), mode~)
  let ctx = { ..ctx, ignore_case: caseless, }
  let (rest, before) = match pattern {
    ['(', '?', '<', '=', .. rest] => {
      let (rest, pat) = Parser::parse_group_continue(rest, ctx~)
      (rest, Some(pat))
    }
    _ => (pattern, None)
  }
  let (rest, body) = Parser::alternative(rest, ctx~, stop_at_lookahead=true)
  let (rest, after) = match rest {
    ['(', '?', '=', .. rest] => {
      let (rest, pat) = Parser::parse_group_continue(rest, ctx~)
      (rest, Some(pat))
    }
    _ => (rest, None)
  }
  let (rest, body) = if before is None && after is None && rest is ['|', ..] {
    Parser::remaining_alternatives(rest, body, ctx~)
  } else {
    (rest, body)
  }
  guard rest.is_empty() else { raise ctx.error_at(rest, HINT_UNEXPECTED_CHAR) }
  if caseless {
    let fold = pat => pattern_map_char(pat, ignore_case)
    (before.map(fold), fold(body), after.map(fold))
  } else {
    (before, body, after)
  }
}
