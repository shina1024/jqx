///|
/// Pull-based CLI input feed. The command loop and the filter's `input` /
/// `inputs` share one cursor, so consuming a value in a subexpression advances
/// the outer command iteration as well.
priv struct CliInputFeed {
  cfg : CliArgs
  text : String
  mut start : Int32
  mut done : Bool
  mut slurp_loaded : Bool
  mut pending : Array[@lib.Value]
  mut pending_index : Int32
}

///|
fn CliInputFeed::make(cfg : CliArgs, stdin_text : String) -> CliInputFeed {
  let text = match cfg.input {
    Some(v) => v
    None => stdin_text
  }
  let start = if cfg.raw_input { 0 } else { leading_bom_end(text) }
  {
    cfg,
    text,
    start,
    done: false,
    slurp_loaded: false,
    pending: [],
    pending_index: 0,
  }
}

///|
fn CliInputFeed::next_value(
  self : CliInputFeed,
  explicit~ : Bool = false,
) -> @lib.Value? raise @lib.ParseError {
  while true {
    if self.pending_index < self.pending.length() {
      let value = self.pending[self.pending_index]
      self.pending_index += 1
      if self.pending_index >= self.pending.length() {
        self.pending = []
        self.pending_index = 0
      }
      return Some(value)
    }
    if self.done {
      return None
    }
    if self.cfg.slurp && !self.slurp_loaded {
      self.slurp_loaded = true
      self.done = true
      if self.cfg.raw_input {
        return Some(@lib.Value::string(self.text))
      }
      let docs = if self.cfg.seq {
        parse_seq_values(self.text)
      } else {
        parse_json_stream_values(self.text)
      }
      if self.cfg.stream {
        let events = []
        for doc in docs {
          for event in @lib.tostream(doc) {
            events.push(event)
          }
        }
        return Some(@lib.Value::array(events))
      }
      return Some(@lib.Value::array(docs))
    }
    let len = self.text.length()
    if self.cfg.raw_input {
      if self.start >= len {
        self.done = true
        return None
      }
      let mut end_ = self.start
      while end_ < len && self.text.unsafe_get(end_) != '\n' {
        end_ += 1
      }
      let line = if end_ < len {
        let value = self.text.exact_view(start=self.start, end=end_).to_owned()
        self.start = end_ + 1
        value
      } else {
        let value = self.text.exact_view(start=self.start).to_owned()
        self.start = len
        self.done = true
        value
      }
      return Some(@lib.Value::string(trim_single_trailing_cr(line)))
    }
    if self.cfg.seq {
      let len = self.text.length()
      let rs = next_record_separator(self.text, self.start)
      if rs >= len {
        self.done = true
        return None
      }
      let record_start = rs + 1
      let record_end = next_record_separator(self.text, record_start)
      self.start = record_end
      let record = self.text
        .exact_view(start=record_start, end=record_end)
        .to_owned()
      let parsed : Result[Array[@lib.Value], @lib.ParseError] = try
        parse_json_stream_values(record)
      catch {
        err => Err(err)
      } noraise {
        values => Ok(values)
      }
      match parsed {
        Ok(values) => {
          if values.length() == 0 {
            continue
          }
          if self.cfg.stream {
            let events = []
            for value in values {
              for event in @lib.tostream(value) {
                events.push(event)
              }
            }
            self.pending = events
          } else {
            self.pending = values
          }
          self.pending_index = 0
          continue
        }
        Err(err) => if explicit { raise err } else { continue }
      }
    }
    self.start = skip_ascii_ws_offset(self.text, self.start)
    if self.start >= len {
      self.done = true
      return None
    }
    let end_ = parse_json_value_end(self.text, self.start)
    let value = parse_json_piece(self.text, self.start, end_)
    self.start = end_
    if self.cfg.stream {
      self.pending = @lib.tostream(value)
      self.pending_index = 0
      continue
    }
    return Some(value)
  }
  None
}

///|
fn next_record_separator(text : String, start : Int32) -> Int32 {
  let len = text.length()
  let mut i = start
  while i < len && text.unsafe_get(i) != '\u{001E}' {
    i += 1
  }
  i
}

///|
fn parse_seq_values(text : String) -> Array[@lib.Value] {
  let out = []
  let len = text.length()
  let mut at = 0
  while true {
    let rs = next_record_separator(text, at)
    if rs >= len {
      return out
    }
    let record_start = rs + 1
    let record_end = next_record_separator(text, record_start)
    let record = text.exact_view(start=record_start, end=record_end).to_owned()
    at = record_end
    let values = try parse_json_stream_values(record) catch {
      _ => []
    } noraise {
      values => values
    }
    for value in values {
      out.push(value)
    }
  }
  out
}

///|
fn leading_bom_end(text : String) -> Int32 {
  if text.length() > 0 && text.unsafe_get(0) == '\u{FEFF}' {
    1
  } else {
    0
  }
}

///|
fn parse_json_stream_values(
  text : String,
) -> Array[@lib.Value] raise @lib.ParseError {
  let values = []
  let len = text.length()
  let mut start = leading_bom_end(text)
  while start < len {
    start = skip_ascii_ws_offset(text, start)
    if start >= len {
      return values
    }
    let end_ = parse_json_value_end(text, start)
    values.push(parse_json_piece(text, start, end_))
    start = end_
  }
  values
}

///|
fn skip_ascii_ws_offset(text : String, start : Int32) -> Int32 {
  let mut i = start
  while i < text.length() {
    let ch = text.unsafe_get(i).to_int().unsafe_to_char()
    if is_ascii_ws(ch) {
      i += 1
    } else {
      return i
    }
  }
  i
}

///|
fn is_scalar_boundary(ch : Char) -> Bool {
  is_ascii_ws(ch) || ch == '{' || ch == '[' || ch == '"'
}

///|
fn parse_json_value_end(
  text : String,
  start : Int32,
) -> Int32 raise @lib.ParseError {
  let first = text.unsafe_get(start).to_int().unsafe_to_char()
  match first {
    '{' | '[' => parse_structured_value_end(text, start)
    '"' => parse_string_value_end(text, start)
    _ => parse_scalar_value_end(text, start)
  }
}

///|
fn parse_structured_value_end(
  text : String,
  start : Int32,
) -> Int32 raise @lib.ParseError {
  let stack = []
  let mut i = start
  let mut in_string = false
  let mut escaped = false
  while i < text.length() {
    let ch = text.unsafe_get(i).to_int().unsafe_to_char()
    if in_string {
      if escaped {
        escaped = false
      } else if ch == '\\' {
        escaped = true
      } else if ch == '"' {
        in_string = false
      }
      i += 1
      continue
    }
    if ch == '"' {
      in_string = true
    } else if ch == '{' {
      stack.push('}')
    } else if ch == '[' {
      stack.push(']')
    } else if ch == '}' || ch == ']' {
      if stack.length() == 0 || stack[stack.length() - 1] != ch {
        return raise_parse_error_end_from_offset(text, start)
      }
      ignore(stack.pop())
      if stack.length() == 0 {
        return i + 1
      }
    }
    i += 1
  }
  raise_parse_error_end_from_offset(text, start)
}

///|
fn parse_string_value_end(
  text : String,
  start : Int32,
) -> Int32 raise @lib.ParseError {
  let mut i = start + 1
  let mut escaped = false
  while i < text.length() {
    let ch = text.unsafe_get(i).to_int().unsafe_to_char()
    if escaped {
      escaped = false
    } else if ch == '\\' {
      escaped = true
    } else if ch == '"' {
      return i + 1
    }
    i += 1
  }
  raise_parse_error_end_from_offset(text, start)
}

///|
fn parse_scalar_value_end(text : String, start : Int32) -> Int32 {
  let mut i = start
  while i < text.length() {
    let ch = text.unsafe_get(i).to_int().unsafe_to_char()
    if i > start && is_scalar_boundary(ch) {
      return i
    }
    i += 1
  }
  i
}

///|
fn parse_json_piece(
  text : String,
  start_offset : Int32,
  end_ : Int32,
) -> @lib.Value raise @lib.ParseError {
  @lib.parse(text.exact_view(start=start_offset, end=end_).to_owned())
}

///|
fn raise_parse_error_end_from_offset(
  text : String,
  start : Int32,
) -> Int32 raise @lib.ParseError {
  let piece = text.exact_view(start~).to_owned()
  ignore(@lib.parse(piece))
  return start
}

///|
fn trim_single_trailing_cr(s : String) -> String {
  if s.length() > 0 && s.unsafe_get(s.length() - 1) == '\r' {
    s.exact_view(end=s.length() - 1).to_owned()
  } else {
    s
  }
}

///|
fn is_ascii_ws(ch : Char) -> Bool {
  ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}
