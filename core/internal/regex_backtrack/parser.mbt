///|
const MAX_GROUP_DEPTH : Int32 = 64

///|
const MAX_QUANT : Int32 = 100000

///|
fn string_chars(s : String) -> Array[Char] {
  let out : Array[Char] = []
  for ch in s {
    out.push(ch)
  }
  out
}

///|
fn ascii_is_ws(code : Int32) -> Bool {
  code == 0x20 ||
  code == 0x09 ||
  code == 0x0A ||
  code == 0x0D ||
  code == 0x0C ||
  code == 0x0B
}

///|
priv enum ClassAtom {
  ClassSingle(Int32)
  ClassSet(RecharSet)
}

///|
priv struct Parser {
  chars : Array[Char]
  profile : Profile
  mut pos : Int32
  mut ignore_case : Bool
  mut dot_all : Bool
  mut line_anchors : Bool
  mut extended : Bool
  group_names : Array[String?]
  mut depth : Int32
}

///|
fn Parser::new(
  chars : Array[Char],
  profile : Profile,
  ignore_case : Bool,
  dot_all : Bool,
  extended : Bool,
) -> Parser {
  let names : Array[String?] = [None]
  {
    chars,
    profile,
    pos: 0,
    ignore_case,
    dot_all,
    line_anchors: false,
    extended,
    group_names: names,
    depth: 0,
  }
}

///|
fn Parser::error(self : Parser, hint : String) -> RegexError {
  RegexError(at=self.pos, hint~)
}

///|
fn Parser::peek(self : Parser) -> Char? {
  if self.pos < self.chars.length() {
    Some(self.chars[self.pos])
  } else {
    None
  }
}

///|
fn Parser::peek_at(self : Parser, offset : Int32) -> Char? {
  let index = self.pos + offset
  if index >= 0 && index < self.chars.length() {
    Some(self.chars[index])
  } else {
    None
  }
}

///|
fn Parser::advance(self : Parser) -> Char? {
  if self.pos < self.chars.length() {
    let ch = self.chars[self.pos]
    self.pos += 1
    Some(ch)
  } else {
    None
  }
}

///|
fn Parser::consume_code(self : Parser, code : Int32) -> Bool {
  match self.peek() {
    Some(ch) if ch.to_int() == code => {
      self.pos += 1
      true
    }
    _ => false
  }
}

///|
fn Parser::skip_extended(self : Parser) -> Unit {
  if !self.extended {
    return
  }
  while true {
    match self.peek() {
      Some(ch) if ascii_is_ws(ch.to_int()) => self.pos += 1
      Some(ch) if ch.to_int() == 0x23 => {
        self.pos += 1
        while true {
          match self.peek() {
            Some(c) if c.to_int() == 0x0A || c.to_int() == 0x0D => break
            Some(_) => self.pos += 1
            None => break
          }
        }
      }
      _ => break
    }
  }
}

///|
fn Parser::literal_code(self : Parser, code : Int32) -> Node {
  let set = RecharSet::char(code)
  let set = if self.ignore_case {
    @regex_unicode.unicode_case_fold_set(set)
  } else {
    set
  }
  Literal(set, self.ignore_case)
}

///|
fn Parser::literal_char(self : Parser, ch : Char) -> Node {
  self.literal_code(ch.to_int())
}

///|
fn hex_value(ch : Char) -> Int32? {
  let code = ch.to_int()
  if code >= 0x30 && code <= 0x39 {
    Some(code - 0x30)
  } else if code >= 0x61 && code <= 0x66 {
    Some(code - 0x61 + 10)
  } else if code >= 0x41 && code <= 0x46 {
    Some(code - 0x41 + 10)
  } else {
    None
  }
}

///|
fn octal_value(ch : Char) -> Int32? {
  let code = ch.to_int()
  if code >= 0x30 && code <= 0x37 {
    Some(code - 0x30)
  } else {
    None
  }
}

///|
fn Parser::parse_hex_escape(self : Parser) -> Node {
  let after_x = self.pos
  if self.consume_code(0x7B) {
    let mut value = 0
    let mut digits = 0
    let mut ok = true
    while true {
      match self.peek() {
        Some(ch) if ch.to_int() == 0x7D => {
          self.pos += 1
          break
        }
        Some(ch) =>
          match hex_value(ch) {
            Some(digit) if digits < 6 => {
              value = value * 16 + digit
              digits += 1
              self.pos += 1
            }
            _ => {
              ok = false
              break
            }
          }
        None => {
          ok = false
          break
        }
      }
    }
    if !ok || digits == 0 {
      self.pos = after_x
      self.literal_code(0x78)
    } else if value > 0x10FFFF {
      Char(RecharSet::empty())
    } else {
      self.literal_code(value)
    }
  } else {
    let mut value = 0
    let mut digits = 0
    while digits < 2 {
      match self.peek() {
        Some(ch) =>
          match hex_value(ch) {
            Some(digit) => {
              value = value * 16 + digit
              digits += 1
              self.pos += 1
            }
            None => break
          }
        None => break
      }
    }
    if digits == 0 {
      self.pos = after_x
      self.literal_code(0x78)
    } else {
      self.literal_code(value)
    }
  }
}

///|
fn Parser::parse_octal_brace(self : Parser) -> Node raise RegexError {
  let after_o = self.pos
  if !self.consume_code(0x7B) {
    return self.literal_code(0x6F)
  }
  let mut value = 0
  let mut digits = 0
  let mut bad_non_octal = false
  while true {
    match self.peek() {
      Some(ch) if ch.to_int() == 0x7D => {
        self.pos += 1
        break
      }
      Some(ch) => {
        let code = ch.to_int()
        if code == 0x38 || code == 0x39 {
          raise self.error("Too long wide-char value")
        }
        match octal_value(ch) {
          Some(digit) => {
            guard digits < 7 else {
              raise self.error("Too long wide-char value")
            }
            value = value * 8 + digit
            digits += 1
            self.pos += 1
          }
          None => {
            bad_non_octal = true
            break
          }
        }
      }
      None => {
        if digits == 0 {
          self.pos = after_o
          return self.literal_code(0x6F)
        }
        raise self.error("Invalid code point value")
      }
    }
  }
  if digits == 0 || bad_non_octal {
    self.pos = after_o
    self.literal_code(0x6F)
  } else if value > 0x10FFFF {
    raise self.error("Invalid code point value")
  } else {
    self.literal_code(value)
  }
}

///|
fn Parser::parse_control_escape(self : Parser) -> Node raise RegexError {
  match self.advance() {
    Some(ch) if ch.to_int() == 0x3F => self.literal_code(0x7F)
    Some(ch) => self.literal_code(ch.to_int() & 0x1F)
    None => raise self.error("End pattern at control")
  }
}

///|
fn Parser::parse_property_escape(
  self : Parser,
  negate : Bool,
  property_letter : Int32,
) -> Node raise RegexError {
  if !self.consume_code(0x7B) {
    return self.literal_code(property_letter)
  }
  let mut inner_negate = false
  if self.consume_code(0x5E) {
    inner_negate = true
  }
  let buf = StringBuilder()
  while true {
    match self.advance() {
      Some(ch) if ch.to_int() == 0x7D => break
      Some(ch) => buf.write_char(ch)
      None => raise self.error("Unclosed character property")
    }
  }
  let name = buf.to_string()
  guard name.length() > 0 else {
    raise self.error("Invalid character property name {}")
  }
  guard @regex_unicode.lookup_unicode_property(name) is Some(set) else {
    raise self.error("Invalid character property name {" + name + "}")
  }
  let set = if negate != inner_negate { self.profile.valid - set } else { set }
  Char(set)
}

///|
fn starts_with_digit(text : String) -> Bool {
  for ch in text {
    return ch.to_int() >= 0x30 && ch.to_int() <= 0x39
  }
  false
}

///|
fn parse_backref_target(text : String) -> (String, Int32, Bool)? {
  let chars = string_chars(text)
  if chars.length() == 0 {
    return None
  }
  let mut index = 0
  if (chars[0].to_int() == 0x2D || chars[0].to_int() == 0x2B) &&
    chars.length() > 1 {
    index = 1
  }
  let mut separator = -1
  while index < chars.length() {
    let code = chars[index].to_int()
    if code == 0x2B || code == 0x2D {
      separator = index
      break
    }
    index += 1
  }
  if separator < 0 {
    return Some((text, 0, false))
  }
  let name_buf = StringBuilder()
  for i in 0..<separator {
    name_buf.write_char(chars[i])
  }
  let sign = if chars[separator].to_int() == 0x2D { -1 } else { 1 }
  let mut i = separator + 1
  if i >= chars.length() {
    return None
  }
  let mut level = 0
  while i < chars.length() {
    let code = chars[i].to_int()
    if code < 0x30 || code > 0x39 {
      return None
    }
    level = level * 10 + (code - 0x30)
    i += 1
  }
  Some((name_buf.to_string(), sign * level, true))
}

///|
fn is_callout_name_char(code : Int32) -> Bool {
  (code >= 0x41 && code <= 0x5A) ||
  (code >= 0x61 && code <= 0x7A) ||
  (code >= 0x30 && code <= 0x39) ||
  code == 0x5F
}

///|
fn is_valid_callout_name(name : String) -> Bool {
  let chars = string_chars(name)
  if chars.length() == 0 {
    return false
  }
  let first = chars[0].to_int()
  if first >= 0x30 && first <= 0x39 {
    return false
  }
  for ch in chars {
    if !is_callout_name_char(ch.to_int()) {
      return false
    }
  }
  true
}

///|
fn invalid_backref_group_name_hint(text : String) -> String {
  let chars = string_chars(text)
  if chars.length() > 0 {
    let code = chars[0].to_int()
    if (code >= 0x30 && code <= 0x39) ||
      (code >= 0x41 && code <= 0x5A) ||
      (code >= 0x61 && code <= 0x7A) ||
      code == 0x5F {
      return "Invalid group name <" + text + ">>"
    }
  }
  "Invalid group name <" + text + ">"
}

///|
fn Parser::parse_named_backref(self : Parser) -> Node raise RegexError {
  let close_code = match self.peek() {
    Some(ch) if ch.to_int() == 0x3C => 0x3E
    Some(ch) if ch.to_int() == 0x27 => 0x27
    _ => return self.literal_code(0x6B)
  }
  self.pos += 1
  let buf = StringBuilder()
  while true {
    match self.advance() {
      Some(ch) if ch.to_int() == close_code => break
      Some(ch) => buf.write_char(ch)
      None => {
        let partial = buf.to_string()
        if partial.length() == 0 {
          raise self.error("Group name is empty")
        }
        raise self.error("Invalid group name <" + partial + ">")
      }
    }
  }
  let name = buf.to_string()
  guard name.length() > 0 else { raise self.error("Group name is empty") }
  guard parse_backref_target(name) is Some((target, level, exist_level)) else {
    raise self.error(invalid_backref_group_name_hint(name))
  }
  match parse_number_text(target) {
    Some((relative, value)) => {
      let index = self.relative_group_index(relative, value)
      if exist_level {
        BackrefLevel(
          ReadOnlyArray::from_array([index]),
          level,
          self.ignore_case,
        )
      } else {
        let raw = if target.length() == 1 { target } else { "0" }
        BackrefNumber(index, raw, self.ignore_case)
      }
    }
    None => {
      if starts_with_digit(target) {
        raise self.error("Invalid group name <" + target + ">")
      }
      let indices : Array[Int32] = []
      for i in 1..<self.group_names.length() {
        match self.group_names[i] {
          Some(group_name) if group_name == target => indices.push(i)
          _ => ()
        }
      }
      guard indices.length() > 0 else {
        raise self.error("undefined name <" + target + "> reference")
      }
      if exist_level {
        BackrefLevel(
          ReadOnlyArray::from_array(indices),
          level,
          self.ignore_case,
        )
      } else {
        Backref(ReadOnlyArray::from_array(indices), self.ignore_case)
      }
    }
  }
}

///|
fn parse_number_text(text : String) -> (Bool, Int32)? {
  let chars = string_chars(text)
  if chars.length() == 0 {
    return None
  }
  let first = chars[0].to_int()
  let mut relative = false
  let mut index = 0
  if first == 0x2D || first == 0x2B {
    relative = true
    index = 1
  }
  if index >= chars.length() {
    return None
  }
  let mut value = 0
  while index < chars.length() {
    let code = chars[index].to_int()
    if code < 0x30 || code > 0x39 {
      return None
    }
    value = value * 10 + (code - 0x30)
    index += 1
  }
  if first == 0x2D {
    Some((relative, -value))
  } else {
    Some((relative, value))
  }
}

///|
fn Parser::relative_group_index(
  self : Parser,
  relative : Bool,
  value : Int32,
) -> Int32 {
  if relative {
    let group_count = self.group_names.length() - 1
    if value > 0 {
      group_count + value
    } else {
      group_count + 1 + value
    }
  } else {
    value
  }
}

///|
fn Parser::parse_subroutine_target(
  self : Parser,
  close_code : Int32,
) -> Node raise RegexError {
  let name = self.parse_group_name(close_code)
  match parse_number_text(name) {
    Some((relative, value)) => {
      let index = self.relative_group_index(relative, value)
      SubroutineNumber(index, name)
    }
    None => SubroutineName(name)
  }
}

///|
fn Parser::parse_numeric_subroutine(self : Parser) -> Node raise RegexError {
  let mut relative = false
  let mut negative = false
  match self.peek() {
    Some(ch) if ch.to_int() == 0x2D => {
      relative = true
      negative = true
      self.pos += 1
    }
    Some(ch) if ch.to_int() == 0x2B => {
      relative = true
      self.pos += 1
    }
    _ => ()
  }
  let digits = StringBuilder()
  while true {
    match self.peek() {
      Some(ch) if ch.to_int() >= 0x30 && ch.to_int() <= 0x39 => {
        digits.write_char(ch)
        self.pos += 1
      }
      _ => break
    }
  }
  let raw_digits = digits.to_string()
  if raw_digits.length() == 0 {
    raise self.error("Invalid group name <>")
  }
  guard self.consume_code(0x29) else {
    raise self.error("Invalid group name <>")
  }
  let mut value = 0
  for ch in raw_digits {
    value = value * 10 + (ch.to_int() - 0x30)
  }
  if negative {
    value = -value
  }
  let raw = if negative {
    "-" + raw_digits
  } else if relative {
    "+" + raw_digits
  } else {
    raw_digits
  }
  let index = self.relative_group_index(relative, value)
  SubroutineNumber(index, raw)
}

///|
fn Parser::parse_numeric_backref(self : Parser, first : Char) -> Node {
  let buf = StringBuilder()
  buf.write_char(first)
  while true {
    match self.peek() {
      Some(ch) if ch.to_int() >= 0x30 && ch.to_int() <= 0x39 => {
        buf.write_char(ch)
        self.pos += 1
      }
      _ => break
    }
  }
  let raw = buf.to_string()
  let mut index = 0
  for ch in raw {
    index = index * 10 + (ch.to_int() - 0x30)
  }
  BackrefNumber(index, raw, self.ignore_case)
}

///|
fn Parser::parse_octal_escape(self : Parser, first : Char) -> Node {
  let mut value = first.to_int() - 0x30
  let mut count = 1
  while count < 3 {
    match self.peek() {
      Some(ch) =>
        match octal_value(ch) {
          Some(digit) => {
            value = value * 8 + digit
            count += 1
            self.pos += 1
          }
          None => break
        }
      None => break
    }
  }
  self.literal_code(value)
}

///|
fn Parser::parse_quote_literal(self : Parser) -> Node {
  let parts : Array[Node] = []
  while true {
    match self.peek() {
      None => break
      Some(ch) if ch.to_int() == 0x5C =>
        match self.peek_at(1) {
          Some(next) if next.to_int() == 0x45 => {
            self.pos += 2
            break
          }
          _ => {
            self.pos += 1
            match self.advance() {
              Some(c) => parts.push(self.literal_char(c))
              None => break
            }
          }
        }
      Some(_) =>
        match self.advance() {
          Some(c) => parts.push(self.literal_char(c))
          None => break
        }
    }
  }
  if parts.length() == 0 {
    Empty
  } else if parts.length() == 1 {
    parts[0]
  } else {
    Sequence(ReadOnlyArray::from_array(parts))
  }
}

///|
fn Parser::parse_escape_outside(self : Parser) -> Node raise RegexError {
  guard self.consume_code(0x5C) else { raise self.error("Invalid escape") }
  guard self.advance() is Some(ch) else { raise self.error("Invalid escape") }
  let code = ch.to_int()
  match code {
    0x64 => Char(@regex_unicode.lookup_posix_class("digit").unwrap())
    0x44 =>
      Char(
        self.profile.valid - @regex_unicode.lookup_posix_class("digit").unwrap(),
      )
    0x73 => Char(@regex_unicode.lookup_posix_class("space").unwrap())
    0x53 =>
      Char(
        self.profile.valid - @regex_unicode.lookup_posix_class("space").unwrap(),
      )
    0x77 => Char(@regex_unicode.lookup_posix_class("word").unwrap())
    0x57 =>
      Char(
        self.profile.valid - @regex_unicode.lookup_posix_class("word").unwrap(),
      )
    0x62 => Assertion(WordBoundary)
    0x42 => Assertion(NotWordBoundary)
    0x41 => Assertion(StartOfInput)
    0x7A => Assertion(EndOfInput)
    0x5A => Assertion(EndOfInputOrFinalNewline)
    0x47 => Assertion(SearchStart)
    0x4B => Keep
    0x4F => Char(self.profile.valid)
    0x4E => Char(self.profile.valid - RecharSet::char(0x0A))
    0x58 => GraphemeCluster
    0x79 => Assertion(GraphemeBoundary)
    0x59 => Assertion(NotGraphemeBoundary)
    0x52 => {
      let lb = RecharSet::empty() +
        RecharSet::char(0x0A) +
        RecharSet::char(0x0B) +
        RecharSet::char(0x0C) +
        RecharSet::char(0x0D) +
        RecharSet::char(0x85) +
        RecharSet::char(0x2028) +
        RecharSet::char(0x2029)
      Alternation(
        ReadOnlyArray::from_array([
          Sequence(
            ReadOnlyArray::from_array([
              Char(RecharSet::char(0x0D)),
              Char(RecharSet::char(0x0A)),
            ]),
          ),
          Char(lb),
        ]),
      )
    }
    0x51 => self.parse_quote_literal()
    0x45 => self.literal_code(0x45)
    0x70 => self.parse_property_escape(false, 0x70)
    0x50 => self.parse_property_escape(true, 0x50)
    0x78 => self.parse_hex_escape()
    0x6F => self.parse_octal_brace()
    0x75 => self.literal_code(0x75)
    0x63 => self.parse_control_escape()
    0x61 => self.literal_code(0x07)
    0x65 => self.literal_code(0x1B)
    0x66 => self.literal_code(0x0C)
    0x6E => self.literal_code(0x0A)
    0x72 => self.literal_code(0x0D)
    0x74 => self.literal_code(0x09)
    0x76 => self.literal_code(0x0B)
    0x6B => self.parse_named_backref()
    0x67 =>
      match self.peek() {
        Some(ch) if ch.to_int() == 0x3C || ch.to_int() == 0x27 => {
          let close_code = if ch.to_int() == 0x3C { 0x3E } else { 0x27 }
          self.pos += 1
          self.parse_subroutine_target(close_code)
        }
        _ => self.literal_code(0x67)
      }
    0x30 => self.parse_octal_escape(ch)
    c if c >= 0x31 && c <= 0x39 => self.parse_numeric_backref(ch)
    _ => self.literal_char(ch)
  }
}

///|
fn Parser::parse_class_atom(self : Parser) -> ClassAtom raise RegexError {
  match self.peek() {
    Some(ch) if ch.to_int() == 0x5B &&
      self.peek_at(1) is Some(c) &&
      c.to_int() == 0x3A => {
      self.pos += 2
      let mut negate = false
      if self.consume_code(0x5E) {
        negate = true
      }
      let buf = StringBuilder()
      while true {
        match self.peek() {
          Some(ch) if ch.to_int() == 0x3A &&
            self.peek_at(1) is Some(c) &&
            c.to_int() == 0x5D => {
            self.pos += 2
            break
          }
          Some(ch) => {
            buf.write_char(ch)
            self.pos += 1
          }
          None => raise self.error("Invalid POSIX character class")
        }
      }
      let name = buf.to_string()
      guard @regex_unicode.lookup_posix_class(name) is Some(set) else {
        raise self.error("Unsupported POSIX character class")
      }
      let set = if negate { self.profile.valid - set } else { set }
      ClassSet(set)
    }
    Some(ch) if ch.to_int() == 0x5C => {
      self.pos += 1
      guard self.advance() is Some(escaped) else {
        raise self.error("Invalid escape")
      }
      let code = escaped.to_int()
      match code {
        0x64 => ClassSet(@regex_unicode.lookup_posix_class("digit").unwrap())
        0x44 =>
          ClassSet(
            self.profile.valid -
            @regex_unicode.lookup_posix_class("digit").unwrap(),
          )
        0x73 => ClassSet(@regex_unicode.lookup_posix_class("space").unwrap())
        0x53 =>
          ClassSet(
            self.profile.valid -
            @regex_unicode.lookup_posix_class("space").unwrap(),
          )
        0x77 => ClassSet(@regex_unicode.lookup_posix_class("word").unwrap())
        0x57 =>
          ClassSet(
            self.profile.valid -
            @regex_unicode.lookup_posix_class("word").unwrap(),
          )
        0x62 => ClassSingle(0x08)
        0x70 | 0x50 => {
          let negate = code == 0x50
          if !self.consume_code(0x7B) {
            ClassSingle(code)
          } else {
            let mut inner_negate = false
            if self.consume_code(0x5E) {
              inner_negate = true
            }
            let buf = StringBuilder()
            while true {
              match self.advance() {
                Some(ch) if ch.to_int() == 0x7D => break
                Some(ch) => buf.write_char(ch)
                None => raise self.error("Unclosed character property")
              }
            }
            let name = buf.to_string()
            guard name.length() > 0 else {
              raise self.error("Invalid character property name {}")
            }
            guard @regex_unicode.lookup_unicode_property(name) is Some(set) else {
              raise self.error("Invalid character property name {" + name + "}")
            }
            let set = if negate != inner_negate {
              self.profile.valid - set
            } else {
              set
            }
            ClassSet(set)
          }
        }
        0x78 => {
          let after_x = self.pos
          if self.consume_code(0x7B) {
            let mut value = 0
            let mut digits = 0
            let mut ok = true
            while true {
              match self.peek() {
                Some(ch) if ch.to_int() == 0x7D => {
                  self.pos += 1
                  break
                }
                Some(ch) =>
                  match hex_value(ch) {
                    Some(digit) if digits < 6 => {
                      value = value * 16 + digit
                      digits += 1
                      self.pos += 1
                    }
                    _ => {
                      ok = false
                      break
                    }
                  }
                None => {
                  ok = false
                  break
                }
              }
            }
            if !ok || digits == 0 {
              self.pos = after_x
              ClassSingle(0x78)
            } else if value > 0x10FFFF {
              ClassSet(RecharSet::empty())
            } else {
              ClassSingle(value)
            }
          } else {
            let mut value = 0
            let mut digits = 0
            while digits < 2 {
              match self.peek() {
                Some(ch) =>
                  match hex_value(ch) {
                    Some(digit) => {
                      value = value * 16 + digit
                      digits += 1
                      self.pos += 1
                    }
                    None => break
                  }
                None => break
              }
            }
            if digits == 0 {
              self.pos = after_x
              ClassSingle(0x78)
            } else {
              ClassSingle(value)
            }
          }
        }
        0x6F => {
          let after_o = self.pos
          if !self.consume_code(0x7B) {
            ClassSingle(0x6F)
          } else {
            let mut value = 0
            let mut digits = 0
            let mut bad_non_octal = false
            while true {
              match self.peek() {
                Some(ch) if ch.to_int() == 0x7D => {
                  self.pos += 1
                  break
                }
                Some(ch) => {
                  let c = ch.to_int()
                  if c == 0x38 || c == 0x39 {
                    raise self.error("Too long wide-char value")
                  }
                  match octal_value(ch) {
                    Some(digit) => {
                      guard digits < 7 else {
                        raise self.error("Too long wide-char value")
                      }
                      value = value * 8 + digit
                      digits += 1
                      self.pos += 1
                    }
                    None => {
                      bad_non_octal = true
                      break
                    }
                  }
                }
                None => {
                  if digits == 0 {
                    self.pos = after_o
                    return ClassSingle(0x6F)
                  }
                  raise self.error("Invalid code point value")
                }
              }
            }
            if digits == 0 || bad_non_octal {
              self.pos = after_o
              ClassSingle(0x6F)
            } else if value > 0x10FFFF {
              raise self.error("Invalid code point value")
            } else {
              ClassSingle(value)
            }
          }
        }
        0x75 => ClassSingle(0x75)
        0x63 =>
          match self.advance() {
            Some(c) if c.to_int() == 0x3F => ClassSingle(0x7F)
            Some(c) => ClassSingle(c.to_int() & 0x1F)
            None => raise self.error("End pattern at control")
          }
        0x61 => ClassSingle(0x07)
        0x65 => ClassSingle(0x1B)
        0x66 => ClassSingle(0x0C)
        0x6E => ClassSingle(0x0A)
        0x72 => ClassSingle(0x0D)
        0x74 => ClassSingle(0x09)
        0x76 => ClassSingle(0x0B)
        c if c >= 0x30 && c <= 0x37 => {
          let mut value = c - 0x30
          let mut count = 1
          while count < 3 {
            match self.peek() {
              Some(ch) =>
                match octal_value(ch) {
                  Some(digit) => {
                    value = value * 8 + digit
                    count += 1
                    self.pos += 1
                  }
                  None => break
                }
              None => break
            }
          }
          ClassSingle(value)
        }
        _ => ClassSingle(code)
      }
    }
    Some(_) =>
      match self.advance() {
        Some(ch) => ClassSingle(ch.to_int())
        None => raise self.error("premature end of char-class")
      }
    None => raise self.error("premature end of char-class")
  }
}

///|
fn Parser::has_closing_bracket_after(self : Parser, pos : Int32) -> Bool {
  let mut i = pos + 1
  while i < self.chars.length() {
    if self.chars[i].to_int() == 0x5D {
      return true
    }
    i += 1
  }
  false
}

///|
fn Parser::parse_class(self : Parser) -> Node raise RegexError {
  guard self.consume_code(0x5B) else {
    raise self.error("Invalid character class")
  }
  let negate = self.consume_code(0x5E)
  let mut set = RecharSet::empty()
  let mut first = true
  while true {
    let is_close = match self.peek() {
      None => false
      Some(ch) if ch.to_int() == 0x5D =>
        !(first && self.has_closing_bracket_after(self.pos))
      _ => false
    }
    if is_close {
      if first && set.is_empty() {
        raise self.error("empty char-class")
      }
      self.pos += 1
      break
    }
    guard self.peek() is Some(_) else {
      raise self.error("premature end of char-class")
    }
    let left = self.parse_class_atom()
    let rest_set = match left {
      ClassSingle(c) => {
        let is_range = match self.peek() {
          Some(ch) if ch.to_int() == 0x2D =>
            match self.peek_at(1) {
              Some(next) if next.to_int() != 0x5D => true
              _ => false
            }
          _ => false
        }
        if is_range {
          self.pos += 1
          let right = self.parse_class_atom()
          match right {
            ClassSingle(c2) => {
              guard c <= c2 else {
                raise self.error("empty range in char class")
              }
              RecharSet::char_range(c, c2)
            }
            ClassSet(_) => raise self.error("Character class range over sets")
          }
        } else {
          RecharSet::char(c)
        }
      }
      ClassSet(s) => s
    }
    set = set + rest_set
    first = false
  }
  let set = if self.ignore_case {
    @regex_unicode.unicode_case_fold_set(set)
  } else {
    set
  }
  if negate {
    Char(self.profile.valid - set)
  } else {
    let expansions = if self.ignore_case {
      @regex_unicode.unicode_multi_fold_expansions_for_set(set)
    } else {
      []
    }
    if expansions.length() == 0 {
      Char(set)
    } else {
      let alternatives : Array[Node] = [Char(set)]
      for key in expansions {
        let parts : Array[Node] = []
        for code in key {
          parts.push(
            Char(@regex_unicode.unicode_case_fold_set(RecharSet::char(code))),
          )
        }
        alternatives.push(
          if parts.length() == 1 {
            parts[0]
          } else {
            Sequence(ReadOnlyArray::from_array(parts))
          },
        )
      }
      Alternation(ReadOnlyArray::from_array(alternatives))
    }
  }
}

///|
fn Parser::parse_group_body(self : Parser) -> Node raise RegexError {
  let saved_ic = self.ignore_case
  let saved_dot = self.dot_all
  let saved_line = self.line_anchors
  let saved_ext = self.extended
  self.depth += 1
  guard self.depth <= MAX_GROUP_DEPTH else {
    raise self.error("Group nesting too deep")
  }
  let body = self.parse_disjunction()
  match self.peek() {
    Some(ch) if ch.to_int() == 0x29 => self.pos += 1
    None => raise self.error("end pattern with unmatched parenthesis")
    _ => raise self.error("Unexpected character")
  }
  self.depth -= 1
  self.ignore_case = saved_ic
  self.dot_all = saved_dot
  self.line_anchors = saved_line
  self.extended = saved_ext
  body
}

///|
fn Parser::parse_inline_flags(self : Parser) -> Node raise RegexError {
  let saved_ic = self.ignore_case
  let saved_dot = self.dot_all
  let saved_line = self.line_anchors
  let saved_ext = self.extended
  let mut ic = saved_ic
  let mut dot = saved_dot
  let mut line = saved_line
  let mut ext = saved_ext
  let mut negate = false
  while true {
    match self.peek() {
      Some(ch) => {
        let code = ch.to_int()
        if code == 0x69 {
          ic = !negate
          self.pos += 1
        } else if code == 0x6D {
          line = !negate
          self.pos += 1
        } else if code == 0x73 {
          dot = !negate
          self.pos += 1
        } else if code == 0x78 {
          ext = !negate
          self.pos += 1
        } else if code == 0x2D {
          negate = true
          self.pos += 1
        } else if code == 0x3A {
          self.pos += 1
          self.ignore_case = ic
          self.dot_all = dot
          self.line_anchors = line
          self.extended = ext
          let body = self.parse_group_body()
          self.ignore_case = saved_ic
          self.dot_all = saved_dot
          self.line_anchors = saved_line
          self.extended = saved_ext
          return body
        } else if code == 0x29 {
          self.pos += 1
          self.ignore_case = ic
          self.dot_all = dot
          self.line_anchors = line
          self.extended = ext
          return Empty
        } else {
          raise self.error("Invalid group")
        }
      }
      None => raise self.error("end pattern in group")
    }
  }
  panic()
}

///|
fn Parser::parse_group_name(
  self : Parser,
  close_code : Int32,
) -> String raise RegexError {
  let buf = StringBuilder()
  while true {
    match self.advance() {
      Some(ch) if ch.to_int() == close_code => break
      Some(ch) if close_code != 0x29 && ch.to_int() == 0x29 =>
        raise self.error("Invalid group name <" + buf.to_string() + ">")
      Some(ch) => buf.write_char(ch)
      None => {
        let partial = buf.to_string()
        if partial.length() == 0 {
          raise self.error("Group name is empty")
        }
        raise self.error("Invalid group name <" + partial + ">")
      }
    }
  }
  let name = buf.to_string()
  guard name.length() > 0 else { raise self.error("Group name is empty") }
  name
}

///|
fn Parser::parse_callout_name(self : Parser) -> Node raise RegexError {
  let name_buf = StringBuilder()
  let mut terminator = 0
  while true {
    match self.peek() {
      Some(ch) => {
        let code = ch.to_int()
        if code == 0x29 || code == 0x5B || code == 0x7B {
          terminator = code
          break
        }
        name_buf.write_char(ch)
        self.pos += 1
      }
      None => raise self.error("end pattern in group")
    }
  }
  let name = name_buf.to_string()
  guard is_valid_callout_name(name) else {
    raise self.error("invalid callout name")
  }
  guard name == "FAIL" || name == "MISMATCH" else {
    raise self.error("undefined callout name")
  }
  if terminator == 0x5B {
    self.pos += 1
    let tag_buf = StringBuilder()
    while true {
      match self.advance() {
        Some(ch) if ch.to_int() == 0x5D => break
        Some(ch) => tag_buf.write_char(ch)
        None => raise self.error("end pattern in group")
      }
    }
    guard is_valid_callout_name(tag_buf.to_string()) else {
      raise self.error("invalid callout tag name")
    }
    match self.peek() {
      Some(ch) => {
        let code = ch.to_int()
        if code == 0x29 || code == 0x7B {
          terminator = code
        } else {
          raise self.error("invalid callout pattern")
        }
      }
      None => raise self.error("end pattern in group")
    }
  }
  if terminator == 0x7B {
    self.pos += 1
    let args_buf = StringBuilder()
    while true {
      match self.advance() {
        Some(ch) if ch.to_int() == 0x7D => break
        Some(ch) => args_buf.write_char(ch)
        None => raise self.error("end pattern in group")
      }
    }
    guard args_buf.to_string().length() == 0 else {
      raise self.error("invalid callout arg")
    }
    match self.peek() {
      Some(ch) if ch.to_int() == 0x29 => terminator = 0x29
      Some(_) => raise self.error("invalid callout pattern")
      None => raise self.error("end pattern in group")
    }
  }
  guard terminator == 0x29 else { raise self.error("invalid callout pattern") }
  self.pos += 1
  Fail
}

///|
fn Parser::parse_callout_contents(self : Parser) -> Node raise RegexError {
  let mut brace_nest = 0
  while self.consume_code(0x7B) {
    brace_nest += 1
  }
  guard brace_nest > 0 else { raise self.error("invalid callout pattern") }
  let mut remaining = brace_nest
  while true {
    match self.advance() {
      Some(ch) if ch.to_int() == 0x7D => {
        remaining -= 1
        if remaining == 0 {
          break
        }
      }
      Some(_) => ()
      None => raise self.error("invalid callout pattern")
    }
  }
  if self.consume_code(0x5B) {
    let tag_buf = StringBuilder()
    while true {
      match self.advance() {
        Some(ch) if ch.to_int() == 0x5D => break
        Some(ch) => tag_buf.write_char(ch)
        None => raise self.error("end pattern in group")
      }
    }
    guard is_valid_callout_name(tag_buf.to_string()) else {
      raise self.error("invalid callout tag name")
    }
  }
  match self.peek() {
    Some(ch) => {
      let code = ch.to_int()
      if code == 0x58 || code == 0x3C || code == 0x3E {
        self.pos += 1
      }
    }
    _ => ()
  }
  guard self.consume_code(0x29) else {
    raise self.error("invalid callout pattern")
  }
  Empty
}

///|
fn Parser::parse_conditional_tail(
  self : Parser,
  condition_ref : ReadOnlyArray[Int32]?,
  condition_level : Int32?,
  condition_node : Node?,
) -> Node raise RegexError {
  if self.consume_code(0x29) {
    match condition_ref {
      Some(groups) =>
        match condition_level {
          Some(level) => return ConditionalRefLevel(groups, level, Empty, Fail)
          None => return ConditionalRef(groups, Empty, Fail)
        }
      None => raise self.error("invalid if-else syntax")
    }
  }
  let target = self.parse_group_body()
  let (then_node, else_node) = match target {
    Alternation(parts) if parts.length() >= 2 => {
      let else_parts : Array[Node] = []
      for i in 1..<parts.length() {
        else_parts.push(parts[i])
      }
      let else_node = if else_parts.length() == 1 {
        else_parts[0]
      } else {
        Alternation(ReadOnlyArray::from_array(else_parts))
      }
      (parts[0], else_node)
    }
    _ => (target, Empty)
  }
  match condition_ref {
    Some(groups) =>
      match condition_level {
        Some(level) => ConditionalRefLevel(groups, level, then_node, else_node)
        None => ConditionalRef(groups, then_node, else_node)
      }
    None =>
      match condition_node {
        Some(condition) => Conditional(condition, then_node, else_node)
        None => raise self.error("invalid if-else syntax")
      }
  }
}

///|
fn Parser::conditional_ref_from_target(
  self : Parser,
  target : String,
  level : Int32,
  exist_level : Bool,
) -> (ReadOnlyArray[Int32], Int32?) raise RegexError {
  match parse_number_text(target) {
    Some((relative, value)) => {
      let index = self.relative_group_index(relative, value)
      guard index >= 1 else { raise self.error("invalid backref number/name") }
      (
        ReadOnlyArray::from_array([index]),
        if exist_level {
          Some(level)
        } else {
          None
        },
      )
    }
    None => {
      if starts_with_digit(target) {
        raise self.error("Invalid group name <" + target + ">")
      }
      let indices : Array[Int32] = []
      for i in 1..<self.group_names.length() {
        match self.group_names[i] {
          Some(group_name) if group_name == target => indices.push(i)
          _ => ()
        }
      }
      guard indices.length() > 0 else {
        raise self.error("undefined name <" + target + "> reference")
      }
      (
        ReadOnlyArray::from_array(indices),
        if exist_level {
          Some(level)
        } else {
          None
        },
      )
    }
  }
}

///|
fn Parser::parse_conditional_enclosed_name(
  self : Parser,
  close_code : Int32,
) -> (String, Bool) raise RegexError {
  let buf = StringBuilder()
  while true {
    match self.advance() {
      Some(ch) if ch.to_int() == close_code => return (buf.to_string(), false)
      Some(ch) if ch.to_int() == 0x29 => return (buf.to_string(), true)
      Some(ch) => buf.write_char(ch)
      None => raise self.error("end pattern in group")
    }
  }
  ("", false)
}

///|
fn Parser::parse_conditional(self : Parser) -> Node raise RegexError {
  guard self.consume_code(0x28) else { raise self.error("Invalid group") }
  match self.peek() {
    Some(ch) if ch.to_int() == 0x3C || ch.to_int() == 0x27 => {
      let close_code = if ch.to_int() == 0x3C { 0x3E } else { 0x27 }
      self.pos += 1
      let (text, consumed_paren) = self.parse_conditional_enclosed_name(
        close_code,
      )
      guard parse_backref_target(text) is Some((target, level, exist_level)) else {
        raise self.error("Invalid group name <" + text + ">")
      }
      let (groups, condition_level) = self.conditional_ref_from_target(
        target, level, exist_level,
      )
      if !consumed_paren {
        guard self.consume_code(0x29) else {
          raise self.error("end pattern in group")
        }
      }
      self.parse_conditional_tail(Some(groups), condition_level, None)
    }
    Some(ch) if (ch.to_int() >= 0x30 && ch.to_int() <= 0x39) ||
      ch.to_int() == 0x2D ||
      ch.to_int() == 0x2B => {
      let buf = StringBuilder()
      while true {
        match self.peek() {
          Some(c) if c.to_int() == 0x29 => {
            self.pos += 1
            break
          }
          Some(c) => {
            buf.write_char(c)
            self.pos += 1
          }
          None => raise self.error("invalid backref number/name")
        }
      }
      guard parse_backref_target(buf.to_string())
        is Some((target, level, exist_level)) else {
        raise self.error("invalid backref number/name")
      }
      let (groups, condition_level) = self.conditional_ref_from_target(
        target, level, exist_level,
      )
      self.parse_conditional_tail(Some(groups), condition_level, None)
    }
    Some(ch) if ch.to_int() == 0x3F &&
      self.peek_at(1) is Some(next) &&
      next.to_int() == 0x7B => {
      self.pos += 1
      let condition = self.parse_callout_contents()
      self.parse_conditional_tail(None, None, Some(condition))
    }
    _ => {
      let condition = self.parse_group_body()
      self.parse_conditional_tail(None, None, Some(condition))
    }
  }
}

///|
fn Parser::parse_group(self : Parser) -> Node raise RegexError {
  guard self.consume_code(0x28) else { raise self.error("Invalid group") }
  if self.consume_code(0x2A) {
    return self.parse_callout_name()
  }
  if !self.consume_code(0x3F) {
    let group_index = self.group_names.length()
    self.group_names.push(None)
    let body = self.parse_group_body()
    return Capture(group_index, None, body)
  }
  match self.peek() {
    Some(ch) if ch.to_int() == 0x3A => {
      self.pos += 1
      self.parse_group_body()
    }
    Some(ch) if ch.to_int() == 0x3D => {
      self.pos += 1
      Lookahead(false, self.parse_group_body())
    }
    Some(ch) if ch.to_int() == 0x21 => {
      self.pos += 1
      Lookahead(true, self.parse_group_body())
    }
    Some(ch) if ch.to_int() == 0x3E => {
      self.pos += 1
      Atomic(self.parse_group_body())
    }
    Some(ch) if ch.to_int() == 0x23 => {
      self.pos += 1
      while true {
        match self.advance() {
          Some(c) if c.to_int() == 0x29 => break
          Some(_) => ()
          None => raise self.error("end pattern in group")
        }
      }
      Empty
    }
    Some(ch) if ch.to_int() == 0x3C => {
      self.pos += 1
      match self.peek() {
        Some(c) if c.to_int() == 0x3D => {
          self.pos += 1
          Lookbehind(false, self.parse_group_body())
        }
        Some(c) if c.to_int() == 0x21 => {
          self.pos += 1
          Lookbehind(true, self.parse_group_body())
        }
        _ => {
          let name = self.parse_group_name(0x3E)
          guard !starts_with_digit(name) else {
            raise self.error("Invalid group name <" + name + ">")
          }
          let group_index = self.group_names.length()
          self.group_names.push(Some(name))
          let body = self.parse_group_body()
          Capture(group_index, Some(name), body)
        }
      }
    }
    Some(ch) if ch.to_int() == 0x27 => {
      self.pos += 1
      let name = self.parse_group_name(0x27)
      guard !starts_with_digit(name) else {
        raise self.error("Invalid group name <" + name + ">")
      }
      let group_index = self.group_names.length()
      self.group_names.push(Some(name))
      let body = self.parse_group_body()
      Capture(group_index, Some(name), body)
    }
    Some(ch) if ch.to_int() == 0x28 => self.parse_conditional()
    Some(ch) if ch.to_int() == 0x7B => self.parse_callout_contents()
    Some(ch) if ch.to_int() == 0x7E => {
      self.pos += 1
      if self.consume_code(0x7C) {
        if self.consume_code(0x29) {
          RangeClear
        } else {
          let node = self.parse_group_body()
          match node {
            Alternation(parts) if parts.length() >= 2 => {
              let absent = parts[0]
              let expr_parts : Array[Node] = []
              for i in 1..<parts.length() {
                expr_parts.push(parts[i])
              }
              let expr = if expr_parts.length() == 1 {
                expr_parts[0]
              } else {
                Alternation(ReadOnlyArray::from_array(expr_parts))
              }
              AbsentExpr(absent, expr)
            }
            _ => AbsentStopper(node)
          }
        }
      } else {
        Absent(self.parse_group_body())
      }
    }
    Some(ch) if ch.to_int() == 0x26 => {
      self.pos += 1
      let name = self.parse_group_name(0x29)
      SubroutineName(name)
    }
    Some(ch) if ch.to_int() == 0x52 => {
      self.pos += 1
      if self.consume_code(0x29) {
        raise self.error("unmatched close parenthesis")
      } else {
        raise self.error("undefined group option")
      }
    }
    Some(ch) if ch.to_int() >= 0x30 && ch.to_int() <= 0x39 =>
      self.parse_numeric_subroutine()
    Some(ch) if ch.to_int() == 0x2D =>
      match self.peek_at(1) {
        Some(next) if next.to_int() >= 0x30 && next.to_int() <= 0x39 =>
          self.parse_numeric_subroutine()
        _ => self.parse_inline_flags()
      }
    Some(ch) if ch.to_int() == 0x2B =>
      match self.peek_at(1) {
        Some(next) if next.to_int() >= 0x30 && next.to_int() <= 0x39 =>
          self.parse_numeric_subroutine()
        _ => raise self.error("undefined group option")
      }
    Some(ch) => {
      let code = ch.to_int()
      if code == 0x69 || code == 0x6D || code == 0x73 || code == 0x78 {
        self.parse_inline_flags()
      } else {
        raise self.error("undefined group option")
      }
    }
    None => raise self.error("end pattern in group")
  }
}

///|
fn Parser::parse_atom(self : Parser) -> Node raise RegexError {
  self.skip_extended()
  guard self.peek() is Some(ch) else {
    raise self.error("Unexpected end of pattern")
  }
  let code = ch.to_int()
  if code == 0x28 {
    self.parse_group()
  } else if code == 0x5B {
    self.parse_class()
  } else if code == 0x2E {
    self.pos += 1
    let set = if self.dot_all {
      self.profile.valid
    } else {
      self.profile.valid - RecharSet::char(0x0A)
    }
    Char(set)
  } else if code == 0x5E {
    self.pos += 1
    Assertion(if self.line_anchors { StartOfLine } else { StartOfInput })
  } else if code == 0x24 {
    self.pos += 1
    Assertion(
      if self.line_anchors {
        EndOfLine
      } else {
        EndOfInputOrFinalNewline
      },
    )
  } else if code == 0x5C {
    self.parse_escape_outside()
  } else if code == 0x29 {
    raise self.error("unmatched close parenthesis")
  } else if code == 0x2A || code == 0x2B || code == 0x3F {
    raise self.error("target of repeat operator is not specified")
  } else {
    self.pos += 1
    self.literal_char(ch)
  }
}

///|
fn parse_quant_int(digits : String, at : Int32) -> Int32 raise RegexError {
  let mut value = 0
  for ch in digits {
    value = value * 10 + (ch.to_int() - 0x30)
    guard value <= MAX_QUANT else {
      raise RegexError(at~, hint="too big number for repeat range")
    }
  }
  value
}

///|
fn Parser::try_parse_quantifier(self : Parser) -> Quantifier? raise RegexError {
  let start = self.pos
  let (min, max) = match self.peek() {
    Some(ch) if ch.to_int() == 0x2A => {
      self.pos += 1
      (0, None)
    }
    Some(ch) if ch.to_int() == 0x2B => {
      self.pos += 1
      (1, None)
    }
    Some(ch) if ch.to_int() == 0x3F => {
      self.pos += 1
      (0, Some(1))
    }
    Some(ch) if ch.to_int() == 0x7B => {
      self.pos += 1
      let min_buf = StringBuilder()
      let mut min_digits = 0
      while true {
        match self.peek() {
          Some(c) if c.to_int() >= 0x30 && c.to_int() <= 0x39 => {
            min_buf.write_char(c)
            min_digits += 1
            self.pos += 1
          }
          _ => break
        }
      }
      if min_digits == 0 {
        self.pos = start
        return None
      }
      let min = parse_quant_int(min_buf.to_string(), self.pos)
      match self.peek() {
        Some(c) if c.to_int() == 0x7D => {
          self.pos += 1
          (min, Some(min))
        }
        Some(c) if c.to_int() == 0x2C => {
          self.pos += 1
          match self.peek() {
            Some(c2) if c2.to_int() == 0x7D => {
              self.pos += 1
              (min, None)
            }
            _ => {
              let max_buf = StringBuilder()
              let mut max_digits = 0
              while true {
                match self.peek() {
                  Some(c2) if c2.to_int() >= 0x30 && c2.to_int() <= 0x39 => {
                    max_buf.write_char(c2)
                    max_digits += 1
                    self.pos += 1
                  }
                  _ => break
                }
              }
              if max_digits == 0 {
                self.pos = start
                return None
              }
              guard self.consume_code(0x7D) else {
                self.pos = start
                return None
              }
              let max = parse_quant_int(max_buf.to_string(), self.pos)
              guard min <= max else {
                raise self.error("upper is smaller than lower in repeat range")
              }
              (min, Some(max))
            }
          }
        }
        _ => {
          self.pos = start
          return None
        }
      }
    }
    _ => return None
  }
  let mode = match self.peek() {
    Some(ch) if ch.to_int() == 0x3F => {
      self.pos += 1
      NonGreedy
    }
    Some(ch) if ch.to_int() == 0x2B => {
      self.pos += 1
      Possessive
    }
    _ => Greedy
  }
  Some({ min, max, mode, })
}

///|
fn Parser::parse_term(self : Parser) -> Node raise RegexError {
  let mut node = self.parse_atom()
  self.skip_extended()
  while true {
    match self.try_parse_quantifier() {
      Some(q) => {
        node = Quantifier(q, node)
        self.skip_extended()
      }
      None => break
    }
  }
  node
}

///|
fn Parser::parse_alternative(self : Parser) -> Node raise RegexError {
  let parts : Array[Node] = []
  while true {
    self.skip_extended()
    match self.peek() {
      None => break
      Some(ch) if ch.to_int() == 0x7C || ch.to_int() == 0x29 => break
      _ => parts.push(self.parse_term())
    }
  }
  if parts.length() == 0 {
    Empty
  } else if parts.length() == 1 {
    parts[0]
  } else {
    Sequence(ReadOnlyArray::from_array(parts))
  }
}

///|
fn Parser::parse_disjunction(self : Parser) -> Node raise RegexError {
  let branches : Array[Node] = [self.parse_alternative()]
  while self.consume_code(0x7C) {
    branches.push(self.parse_alternative())
  }
  if branches.length() == 1 {
    branches[0]
  } else {
    Alternation(ReadOnlyArray::from_array(branches))
  }
}

///|
fn resolve_node(
  node : Node,
  group_names : ReadOnlyArray[String?],
) -> Node raise RegexError {
  match node {
    Empty => Empty
    Fail => Fail
    Char(_)
    | Literal(_, _)
    | Assertion(_)
    | GraphemeCluster
    | Keep
    | Backref(_, _)
    | RangeClear => node
    Subroutine(index) => Subroutine(index)
    SubroutineNumber(index, raw) =>
      if index == 0 {
        Subroutine(0)
      } else if index >= 1 && index < group_names.length() {
        Subroutine(index)
      } else {
        raise RegexError(at=0, hint="undefined group <" + raw + "> reference")
      }
    SubroutineName(name) => {
      let indices : Array[Int32] = []
      for i in 1..<group_names.length() {
        match group_names[i] {
          Some(group_name) if group_name == name => indices.push(i)
          _ => ()
        }
      }
      if indices.length() == 0 {
        raise RegexError(at=0, hint="undefined name <" + name + "> reference")
      } else if indices.length() > 1 {
        raise RegexError(
          at=0,
          hint="multiplex definition name <" + name + "> call",
        )
      } else {
        Subroutine(indices[0])
      }
    }
    Sequence(parts) => {
      let out : Array[Node] = []
      for part in parts {
        out.push(resolve_node(part, group_names))
      }
      Sequence(ReadOnlyArray::from_array(out))
    }
    Alternation(parts) => {
      let out : Array[Node] = []
      for part in parts {
        out.push(resolve_node(part, group_names))
      }
      Alternation(ReadOnlyArray::from_array(out))
    }
    Quantifier(q, inner) => Quantifier(q, resolve_node(inner, group_names))
    Capture(index, name, inner) =>
      Capture(index, name, resolve_node(inner, group_names))
    ConditionalRefLevel(groups, level, then_node, else_node) => {
      for group in groups {
        guard group >= 1 && group < group_names.length() else {
          raise RegexError(at=0, hint="invalid backref number/name")
        }
      }
      ConditionalRefLevel(
        groups,
        level,
        resolve_node(then_node, group_names),
        resolve_node(else_node, group_names),
      )
    }
    ConditionalRef(groups, then_node, else_node) => {
      for group in groups {
        guard group >= 1 && group < group_names.length() else {
          raise RegexError(at=0, hint="invalid backref number/name")
        }
      }
      ConditionalRef(
        groups,
        resolve_node(then_node, group_names),
        resolve_node(else_node, group_names),
      )
    }
    Conditional(condition, then_node, else_node) =>
      Conditional(
        resolve_node(condition, group_names),
        resolve_node(then_node, group_names),
        resolve_node(else_node, group_names),
      )
    Absent(inner) => Absent(resolve_node(inner, group_names))
    AbsentExpr(absent, expr) =>
      AbsentExpr(
        resolve_node(absent, group_names),
        resolve_node(expr, group_names),
      )
    AbsentStopper(absent) => AbsentStopper(resolve_node(absent, group_names))
    Lookahead(neg, inner) => Lookahead(neg, resolve_node(inner, group_names))
    Lookbehind(neg, inner) => Lookbehind(neg, resolve_node(inner, group_names))
    Atomic(inner) => Atomic(resolve_node(inner, group_names))
    BackrefNumber(index, raw, caseless) =>
      if index >= 1 && index < group_names.length() {
        Backref(ReadOnlyArray::from_array([index]), caseless)
      } else if raw.length() > 1 {
        let mut value = 0
        for ch in raw {
          guard octal_value(ch) is Some(digit) else {
            raise RegexError(at=0, hint="invalid backref number/name")
          }
          value = value * 8 + digit
        }
        let set = RecharSet::char(value)
        let set = if caseless {
          @regex_unicode.unicode_case_fold_set(set)
        } else {
          set
        }
        Literal(set, caseless)
      } else {
        raise RegexError(at=0, hint="invalid backref number/name")
      }
    BackrefLevel(groups, level, caseless) => {
      for group in groups {
        guard group >= 1 && group < group_names.length() else {
          raise RegexError(at=0, hint="invalid backref number/name")
        }
      }
      BackrefLevel(groups, level, caseless)
    }
  }
}

///|
fn node_from_sequence(nodes : Array[Node]) -> Node {
  if nodes.length() == 0 {
    Empty
  } else if nodes.length() == 1 {
    nodes[0]
  } else {
    Sequence(ReadOnlyArray::from_array(nodes))
  }
}

///|
fn prepend_to_sequences(
  prefix : Array[Node],
  suffixes : Array[Array[Node]],
) -> Array[Array[Node]] {
  let out : Array[Array[Node]] = []
  for suffix in suffixes {
    let combined : Array[Node] = prefix.copy()
    for node in suffix {
      combined.push(node)
    }
    out.push(combined)
  }
  out
}

///|
fn expand_sequence_nodes(
  parts : Array[Node],
  start : Int32,
  limit : Int32,
) -> Array[Array[Node]] {
  if start >= parts.length() {
    return [[]]
  }
  let part = parts[start]
  let suffixes = expand_sequence_nodes(parts, start + 1, limit)
  let out : Array[Array[Node]] = []
  match part {
    Literal(set, true) => {
      let single : Array[Node] = [Literal(set, true)]
      for combined in prepend_to_sequences(single, suffixes) {
        if out.length() < limit {
          out.push(combined)
        }
      }
      let expansions = @regex_unicode.unicode_multi_fold_expansions_for_set(set)
      for key in expansions {
        let prefix : Array[Node] = []
        for code in key {
          prefix.push(
            Char(@regex_unicode.unicode_case_fold_set(RecharSet::char(code))),
          )
        }
        for combined in prepend_to_sequences(prefix, suffixes) {
          if out.length() < limit {
            out.push(combined)
          }
        }
      }
      let mut len = 2
      while len <= 3 {
        if start + len <= parts.length() {
          let sets : Array[RecharSet] = []
          let mut ok = true
          let mut j = 0
          while j < len {
            match parts[start + j] {
              Literal(s, caseless) if caseless => sets.push(s)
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
              Some(targets) => {
                let prefix : Array[Node] = [Char(targets)]
                let rest = expand_sequence_nodes(parts, start + len, limit)
                for combined in prepend_to_sequences(prefix, rest) {
                  if out.length() < limit {
                    out.push(combined)
                  }
                }
              }
              None => ()
            }
          }
        }
        len += 1
      }
    }
    _ => {
      let prefix : Array[Node] = [expand_case_folds(part)]
      for combined in prepend_to_sequences(prefix, suffixes) {
        if out.length() < limit {
          out.push(combined)
        }
      }
    }
  }
  out
}

///|
fn expand_case_folds(node : Node) -> Node {
  match node {
    Fail => Fail
    Literal(set, true) => {
      let expansions = @regex_unicode.unicode_multi_fold_expansions_for_set(set)
      if expansions.length() == 0 {
        Literal(set, true)
      } else {
        let alternatives : Array[Node] = [Literal(set, true)]
        for key in expansions {
          let parts : Array[Node] = []
          for code in key {
            parts.push(
              Char(@regex_unicode.unicode_case_fold_set(RecharSet::char(code))),
            )
          }
          alternatives.push(node_from_sequence(parts))
        }
        Alternation(ReadOnlyArray::from_array(alternatives))
      }
    }
    Sequence(parts) => {
      let expanded_parts : Array[Node] = []
      for part in parts {
        let expanded = match part {
          Literal(_, true) => part
          _ => expand_case_folds(part)
        }
        match expanded {
          Sequence(inner) =>
            for node in inner {
              expanded_parts.push(node)
            }
          _ => expanded_parts.push(expanded)
        }
      }
      let alternatives = expand_sequence_nodes(expanded_parts, 0, 64)
      if alternatives.length() == 1 {
        node_from_sequence(alternatives[0])
      } else {
        let out : Array[Node] = []
        for alternative in alternatives {
          out.push(node_from_sequence(alternative))
        }
        Alternation(ReadOnlyArray::from_array(out))
      }
    }
    Alternation(parts) => {
      let out : Array[Node] = []
      for part in parts {
        out.push(expand_case_folds(part))
      }
      Alternation(ReadOnlyArray::from_array(out))
    }
    Quantifier(q, inner) => Quantifier(q, expand_case_folds(inner))
    Capture(index, name, inner) =>
      Capture(index, name, expand_case_folds(inner))
    ConditionalRef(groups, then_node, else_node) =>
      ConditionalRef(
        groups,
        expand_case_folds(then_node),
        expand_case_folds(else_node),
      )
    ConditionalRefLevel(groups, level, then_node, else_node) =>
      ConditionalRefLevel(
        groups,
        level,
        expand_case_folds(then_node),
        expand_case_folds(else_node),
      )
    Conditional(condition, then_node, else_node) =>
      Conditional(
        expand_case_folds(condition),
        expand_case_folds(then_node),
        expand_case_folds(else_node),
      )
    Absent(inner) => Absent(expand_case_folds(inner))
    AbsentExpr(absent, expr) =>
      AbsentExpr(expand_case_folds(absent), expand_case_folds(expr))
    AbsentStopper(absent) => AbsentStopper(expand_case_folds(absent))
    RangeClear => RangeClear
    Lookahead(neg, inner) => Lookahead(neg, expand_case_folds(inner))
    Lookbehind(neg, inner) => Lookbehind(neg, expand_case_folds(inner))
    Atomic(inner) => Atomic(expand_case_folds(inner))
    _ => node
  }
}

///|
const LOOKBEHIND_MAX_LEN : Int32 = 1_000_000

///|
fn collect_parser_group_nodes(node : Node, groups : Array[Node?]) -> Unit {
  match node {
    Sequence(parts) | Alternation(parts) =>
      for part in parts {
        collect_parser_group_nodes(part, groups)
      }
    Quantifier(_, inner)
    | Lookahead(_, inner)
    | Lookbehind(_, inner)
    | Atomic(inner)
    | Absent(inner)
    | AbsentStopper(inner) => collect_parser_group_nodes(inner, groups)
    Capture(index, _, inner) => {
      if index >= 0 && index < groups.length() {
        groups[index] = Some(node)
      }
      collect_parser_group_nodes(inner, groups)
    }
    ConditionalRef(_, then_node, else_node) => {
      collect_parser_group_nodes(then_node, groups)
      collect_parser_group_nodes(else_node, groups)
    }
    ConditionalRefLevel(_, _, then_node, else_node) => {
      collect_parser_group_nodes(then_node, groups)
      collect_parser_group_nodes(else_node, groups)
    }
    Conditional(condition, then_node, else_node) => {
      collect_parser_group_nodes(condition, groups)
      collect_parser_group_nodes(then_node, groups)
      collect_parser_group_nodes(else_node, groups)
    }
    AbsentExpr(absent, expr) => {
      collect_parser_group_nodes(absent, groups)
      collect_parser_group_nodes(expr, groups)
    }
    _ => ()
  }
}

///|
fn is_reducible_lookbehind_body(node : Node) -> Bool {
  match node {
    Char(_) | Literal(_, _) | Backref(_, _) | BackrefLevel(_, _, _) => true
    _ => false
  }
}

///|
fn reduce_lookbehind_list(node : Node) -> (Node, Bool) {
  match node {
    Quantifier(q, inner) =>
      if is_reducible_lookbehind_body(inner) {
        if q.min == 0 {
          (Empty, false)
        } else {
          (
            Quantifier({ min: q.min, max: Some(q.min), mode: q.mode, }, inner),
            false,
          )
        }
      } else {
        (node, false)
      }
    Sequence(parts) => {
      let out : Array[Node] = []
      let mut index = 0
      let mut all_removed = true
      while index < parts.length() {
        match parts[index] {
          Quantifier(q, inner) if is_reducible_lookbehind_body(inner) =>
            if q.min == 0 {
              index += 1
              continue
            } else {
              out.push(
                Quantifier(
                  { min: q.min, max: Some(q.min), mode: q.mode, },
                  inner,
                ),
              )
              all_removed = false
              index += 1
              while index < parts.length() {
                out.push(parts[index])
                index += 1
              }
              break
            }
          _ => {
            all_removed = false
            while index < parts.length() {
              out.push(parts[index])
              index += 1
            }
            break
          }
        }
      }
      if all_removed {
        (Empty, true)
      } else {
        (node_from_sequence(out), false)
      }
    }
    _ => (node, false)
  }
}

///|
fn reduce_lookbehind_node(node : Node) -> Node {
  match node {
    Alternation(parts) => {
      let out : Array[Node] = []
      let mut stop = false
      let mut i = 0
      while i < parts.length() {
        if stop {
          out.push(parts[i])
        } else {
          let (reduced, all_removed) = reduce_lookbehind_list(parts[i])
          out.push(reduced)
          if all_removed {
            stop = true
          }
        }
        i += 1
      }
      Alternation(ReadOnlyArray::from_array(out))
    }
    _ => {
      let (reduced, _) = reduce_lookbehind_list(node)
      reduced
    }
  }
}

///|
fn len_min_add(a : Int32, b : Int32) -> Int32 {
  if a > LOOKBEHIND_MAX_LEN - b {
    LOOKBEHIND_MAX_LEN + 1
  } else {
    a + b
  }
}

///|
fn len_min_mul(n : Int32, a : Int32) -> Int32 {
  if n == 0 || a == 0 {
    0
  } else if a > LOOKBEHIND_MAX_LEN / n {
    LOOKBEHIND_MAX_LEN + 1
  } else {
    a * n
  }
}

///|
fn len_max_add(a : Int32?, b : Int32?) -> Int32? {
  match (a, b) {
    (Some(x), Some(y)) =>
      if x > LOOKBEHIND_MAX_LEN - y {
        None
      } else {
        Some(x + y)
      }
    _ => None
  }
}

///|
fn len_max_mul(n : Int32, a : Int32?) -> Int32? {
  match a {
    Some(x) =>
      if n == 0 || x == 0 {
        Some(0)
      } else if x > LOOKBEHIND_MAX_LEN / n {
        None
      } else {
        Some(x * n)
      }
    None => if n == 0 { Some(0) } else { None }
  }
}

///|
fn len_max_of(a : Int32?, b : Int32?) -> Int32? {
  match (a, b) {
    (None, _) | (_, None) => None
    (Some(x), Some(y)) => Some(if x > y { x } else { y })
  }
}

///|
fn int_array_contains(arr : Array[Int32], value : Int32) -> Bool {
  for item in arr {
    if item == value {
      return true
    }
  }
  false
}

///|
fn lookbehind_len(
  node : Node,
  groups : Array[Node?],
  active : Array[Int32],
) -> (Int32, Int32?, Bool) {
  match node {
    Empty | Fail | Keep => (0, Some(0), true)
    Assertion(_) | Lookahead(_, _) | Lookbehind(_, _) => (0, Some(0), false)
    Char(_) | Literal(_, _) | GraphemeCluster => (1, Some(1), true)
    Sequence(parts) => {
      let mut min = 0
      let mut max : Int32? = Some(0)
      let mut min_sure = true
      for part in parts {
        let (pmin, pmax, psure) = lookbehind_len(part, groups, active)
        min = len_min_add(min, pmin)
        max = len_max_add(max, pmax)
        min_sure = min_sure && psure
      }
      (min, max, min_sure)
    }
    Alternation(parts) =>
      if parts.length() == 0 {
        (0, Some(0), true)
      } else {
        let (first_min, first_max, first_sure) = lookbehind_len(
          parts[0],
          groups,
          active,
        )
        let mut min = first_min
        let mut max = first_max
        let mut min_sure = first_sure
        for i in 1..<parts.length() {
          let (pmin, pmax, psure) = lookbehind_len(parts[i], groups, active)
          if pmin < min {
            min = pmin
            min_sure = psure
          } else if pmin == min && psure {
            min_sure = true
          }
          max = len_max_of(max, pmax)
        }
        (min, max, min_sure)
      }
    Quantifier(q, inner) => {
      let (imin, imax, isure) = lookbehind_len(inner, groups, active)
      if q.min == 0 && q.max == Some(0) {
        (0, Some(0), true)
      } else {
        let min = len_min_mul(q.min, imin)
        let max = match q.max {
          Some(max_count) => len_max_mul(max_count, imax)
          None => if imax == Some(0) { Some(0) } else { None }
        }
        (min, max, isure)
      }
    }
    Capture(_, _, inner) => {
      let (min, max, _) = lookbehind_len(inner, groups, active)
      (min, max, false)
    }
    Backref(refs, _) | BackrefLevel(refs, _, _) => {
      let mut min = LOOKBEHIND_MAX_LEN + 1
      let mut max : Int32? = Some(0)
      let mut min_sure = false
      for group in refs {
        if group >= 0 && group < groups.length() {
          match groups[group] {
            Some(group_node) => {
              let (gmin, gmax, gsure) = lookbehind_len(
                group_node, groups, active,
              )
              if gmin < min {
                min = gmin
                min_sure = gsure
              } else if gmin == min && gsure {
                min_sure = true
              }
              max = len_max_of(max, gmax)
            }
            None => ()
          }
        }
      }
      if min > LOOKBEHIND_MAX_LEN {
        (0, None, false)
      } else {
        let fixed = max == Some(min)
        (min, max, if fixed { min_sure } else { false })
      }
    }
    Subroutine(index) =>
      if index >= 0 &&
        index < groups.length() &&
        !int_array_contains(active, index) {
        match groups[index] {
          Some(group_node) => {
            active.push(index)
            let result = lookbehind_len(group_node, groups, active)
            let _ = active.pop()
            result
          }
          None => (0, None, false)
        }
      } else {
        (0, None, false)
      }
    ConditionalRef(_, then_node, else_node)
    | ConditionalRefLevel(_, _, then_node, else_node) => {
      let (tmin, tmax, _) = lookbehind_len(then_node, groups, active)
      match else_node {
        Fail => (tmin, tmax, false)
        _ => {
          let (emin, emax, esure) = lookbehind_len(else_node, groups, active)
          if tmin < emin {
            (tmin, len_max_of(tmax, emax), false)
          } else if emin < tmin {
            (emin, len_max_of(tmax, emax), false)
          } else {
            (tmin, len_max_of(tmax, emax), esure)
          }
        }
      }
    }
    Conditional(condition, then_node, else_node) => {
      let (cmin, cmax, csure) = lookbehind_len(condition, groups, active)
      let (tmin, tmax, tsure) = lookbehind_len(then_node, groups, active)
      let then_min = len_min_add(cmin, tmin)
      let then_max = len_max_add(cmax, tmax)
      let then_sure = csure && tsure
      match else_node {
        Fail => (then_min, then_max, then_sure)
        _ => {
          let (emin, emax, esure) = lookbehind_len(else_node, groups, active)
          if then_min < emin {
            (then_min, len_max_of(then_max, emax), then_sure)
          } else if emin < then_min {
            (emin, len_max_of(then_max, emax), esure)
          } else {
            (then_min, len_max_of(then_max, emax), then_sure || esure)
          }
        }
      }
    }
    Absent(_) => (0, None, true)
    Atomic(inner) => lookbehind_len(inner, groups, active)
    _ => (0, None, false)
  }
}

///|
fn lookbehind_uses_capture(node : Node) -> Bool {
  match node {
    Backref(_, _)
    | BackrefLevel(_, _, _)
    | BackrefNumber(_, _, _)
    | Subroutine(_)
    | SubroutineNumber(_, _)
    | SubroutineName(_)
    | Keep => true
    Sequence(parts) | Alternation(parts) => {
      for part in parts {
        if lookbehind_uses_capture(part) {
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
    | Absent(inner) => lookbehind_uses_capture(inner)
    AbsentExpr(absent, expr) =>
      lookbehind_uses_capture(absent) || lookbehind_uses_capture(expr)
    AbsentStopper(absent) => lookbehind_uses_capture(absent)
    ConditionalRef(_, then_node, else_node) =>
      lookbehind_uses_capture(then_node) || lookbehind_uses_capture(else_node)
    ConditionalRefLevel(_, _, then_node, else_node) =>
      lookbehind_uses_capture(then_node) || lookbehind_uses_capture(else_node)
    Conditional(condition, then_node, else_node) =>
      lookbehind_uses_capture(condition) ||
      lookbehind_uses_capture(then_node) ||
      lookbehind_uses_capture(else_node)
    _ => false
  }
}

///|
fn check_lookbehind_allowed(
  node : Node,
  negative : Bool,
) -> Unit raise RegexError {
  match node {
    Empty
    | Fail
    | Char(_)
    | Literal(_, _)
    | GraphemeCluster
    | Backref(_, _)
    | BackrefLevel(_, _, _)
    | BackrefNumber(_, _, _)
    | Subroutine(_)
    | SubroutineNumber(_, _)
    | SubroutineName(_)
    | Keep => ()
    Sequence(parts) | Alternation(parts) =>
      for part in parts {
        check_lookbehind_allowed(part, negative)
      }
    Quantifier(_, inner) => check_lookbehind_allowed(inner, negative)
    Capture(_, _, inner) => {
      if negative {
        raise RegexError(at=0, hint="invalid pattern in look-behind")
      }
      check_lookbehind_allowed(inner, negative)
    }
    Assertion(kind) =>
      match kind {
        EndOfInput | EndOfInputOrFinalNewline =>
          raise RegexError(at=0, hint="invalid pattern in look-behind")
        _ => ()
      }
    Lookahead(_, _) =>
      raise RegexError(at=0, hint="invalid pattern in look-behind")
    Lookbehind(nested_negative, inner) => {
      if !negative && nested_negative {
        raise RegexError(at=0, hint="invalid pattern in look-behind")
      }
      check_lookbehind_allowed(inner, negative)
    }
    Atomic(inner) => check_lookbehind_allowed(inner, negative)
    ConditionalRef(_, then_node, else_node) => {
      check_lookbehind_allowed(then_node, negative)
      check_lookbehind_allowed(else_node, negative)
    }
    ConditionalRefLevel(_, _, then_node, else_node) => {
      check_lookbehind_allowed(then_node, negative)
      check_lookbehind_allowed(else_node, negative)
    }
    Conditional(condition, then_node, else_node) => {
      check_lookbehind_allowed(condition, negative)
      check_lookbehind_allowed(then_node, negative)
      check_lookbehind_allowed(else_node, negative)
    }
    Absent(inner) => check_lookbehind_allowed(inner, negative)
    AbsentExpr(_, _) | AbsentStopper(_) | RangeClear =>
      raise RegexError(at=0, hint="invalid pattern in look-behind")
  }
}

///|
fn validate_lookbehinds_allowed(node : Node) -> Unit raise RegexError {
  match node {
    Sequence(parts) | Alternation(parts) =>
      for part in parts {
        validate_lookbehinds_allowed(part)
      }
    Quantifier(_, inner)
    | Capture(_, _, inner)
    | Lookahead(_, inner)
    | Atomic(inner)
    | Absent(inner)
    | AbsentStopper(inner) => validate_lookbehinds_allowed(inner)
    AbsentExpr(absent, expr) => {
      validate_lookbehinds_allowed(absent)
      validate_lookbehinds_allowed(expr)
    }
    ConditionalRef(_, then_node, else_node) => {
      validate_lookbehinds_allowed(then_node)
      validate_lookbehinds_allowed(else_node)
    }
    ConditionalRefLevel(_, _, then_node, else_node) => {
      validate_lookbehinds_allowed(then_node)
      validate_lookbehinds_allowed(else_node)
    }
    Conditional(condition, then_node, else_node) => {
      validate_lookbehinds_allowed(condition)
      validate_lookbehinds_allowed(then_node)
      validate_lookbehinds_allowed(else_node)
    }
    Lookbehind(negative, inner) => {
      check_lookbehind_allowed(inner, negative)
      validate_lookbehinds_allowed(inner)
    }
    _ => ()
  }
}

///|
fn validate_lookbehinds_width(
  node : Node,
  groups : Array[Node?],
) -> Unit raise RegexError {
  match node {
    Sequence(parts) | Alternation(parts) =>
      for part in parts {
        validate_lookbehinds_width(part, groups)
      }
    Quantifier(_, inner)
    | Capture(_, _, inner)
    | Lookahead(_, inner)
    | Atomic(inner)
    | Absent(inner)
    | AbsentStopper(inner) => validate_lookbehinds_width(inner, groups)
    AbsentExpr(absent, expr) => {
      validate_lookbehinds_width(absent, groups)
      validate_lookbehinds_width(expr, groups)
    }
    ConditionalRef(_, then_node, else_node) => {
      validate_lookbehinds_width(then_node, groups)
      validate_lookbehinds_width(else_node, groups)
    }
    ConditionalRefLevel(_, _, then_node, else_node) => {
      validate_lookbehinds_width(then_node, groups)
      validate_lookbehinds_width(else_node, groups)
    }
    Conditional(condition, then_node, else_node) => {
      validate_lookbehinds_width(condition, groups)
      validate_lookbehinds_width(then_node, groups)
      validate_lookbehinds_width(else_node, groups)
    }
    Lookbehind(_, inner) => {
      let reduced = reduce_lookbehind_node(inner)
      let (min, max, min_sure) = lookbehind_len(reduced, groups, [])
      let used = lookbehind_uses_capture(inner)
      let reset_to_empty = min == 0 && min_sure && !used
      guard reset_to_empty ||
        (max is Some(width) && min == width && min <= LOOKBEHIND_MAX_LEN) else {
        raise RegexError(at=0, hint="invalid pattern in look-behind")
      }
      validate_lookbehinds_width(inner, groups)
    }
    _ => ()
  }
}

///|
pub fn parse(
  profile~ : Profile,
  pattern : String,
  caseless~ : Bool,
  dot_all~ : Bool,
  extended~ : Bool,
) -> (Node, ReadOnlyArray[String?]) raise RegexError {
  let chars = string_chars(pattern)
  let parser = Parser::new(chars, profile, caseless, dot_all, extended)
  let node = parser.parse_disjunction()
  parser.skip_extended()
  if parser.pos < chars.length() {
    match parser.peek() {
      Some(ch) if ch.to_int() == 0x29 =>
        raise parser.error("unmatched close parenthesis")
      _ => raise parser.error("Unexpected character")
    }
  }
  let names = ReadOnlyArray::from_array(parser.group_names)
  let resolved = resolve_node(node, names)
  validate_lookbehinds_allowed(resolved)
  let expanded = expand_case_folds(resolved)
  let groups : Array[Node?] = Array::make(names.length(), None)
  collect_parser_group_nodes(expanded, groups)
  validate_lookbehinds_width(expanded, groups)
  (expanded, names)
}
