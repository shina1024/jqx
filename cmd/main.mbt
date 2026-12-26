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
  mut pending_lines : Array[Int32]
  mut pending_index : Int32
  mut counted_through : Int32
  mut newline_count : Int32
  mut last_line : Int32
  mut last_filename : String?
}

///|
priv struct JsonValueSpan {
  value : @lib.Value
  start : Int32
  end : Int32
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
    pending_lines: [],
    pending_index: 0,
    counted_through: 0,
    newline_count: 0,
    last_line: 0,
    last_filename: None,
  }
}

///|
fn CliInputFeed::line_for_position(self : CliInputFeed, pos : Int32) -> Int32 {
  let len = self.text.length()
  let target = if pos > len { len } else { pos }
  if target < self.counted_through {
    return self.newline_count
  }
  if target > self.counted_through {
    let mut i = self.counted_through
    while i < target {
      if self.text.unsafe_get(i) == '\n' {
        self.newline_count += 1
      }
      i += 1
    }
    self.counted_through = target
  }
  if self.counted_through < len {
    let mut i = self.counted_through
    while i < len && self.text.unsafe_get(i) != '\n' {
      i += 1
    }
    if i < len {
      self.newline_count += 1
      self.counted_through = i + 1
    } else {
      self.counted_through = len
    }
  }
  self.newline_count
}

///|
fn CliInputFeed::mark_value(self : CliInputFeed, line : Int32) -> Unit {
  self.last_filename = Some("<stdin>")
  self.last_line = line
}

///|
fn CliInputFeed::input_origin(self : CliInputFeed) -> (@lib.Value, Int32) {
  match self.last_filename {
    Some(name) => (@lib.Value::string(name), self.last_line)
    None => (@lib.Value::null(), 0)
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
      let line = self.pending_lines[self.pending_index]
      self.pending_index += 1
      if self.pending_index >= self.pending.length() {
        self.pending = []
        self.pending_lines = []
        self.pending_index = 0
      }
      self.mark_value(line)
      return Some(value)
    }
    if self.done {
      return None
    }
    if self.cfg.slurp && !self.slurp_loaded {
      self.slurp_loaded = true
      self.done = true
      let line = self.line_for_position(self.text.length())
      self.mark_value(line)
      if self.cfg.raw_input {
        return Some(@lib.Value::string(self.text))
      }
      let spans = if self.cfg.seq {
        parse_seq_value_spans(self.text)
      } else {
        parse_json_stream_value_spans(self.text)
      }
      if self.cfg.stream {
        let events = []
        for span in spans {
          for
            entry in stream_events_with_positions(
              self.text,
              span.start,
              span.end,
            ) {
            events.push(entry.0)
          }
        }
        return Some(@lib.Value::array(events))
      }
      let docs = []
      for span in spans {
        docs.push(span.value)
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
      let line_number = self.line_for_position(end_)
      let line_text = if end_ < len {
        let value = self.text.exact_view(start=self.start, end=end_).to_owned()
        self.start = end_ + 1
        value
      } else {
        let value = self.text.exact_view(start=self.start).to_owned()
        self.start = len
        self.done = true
        value
      }
      self.mark_value(line_number)
      return Some(@lib.Value::string(trim_single_trailing_cr(line_text)))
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
      let parsed : Result[Array[JsonValueSpan], @lib.ParseError] = try
        parse_json_stream_value_spans(record)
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
            let lines = []
            for span in values {
              let abs_start = record_start + span.start
              let abs_end = record_start + span.end
              for
                entry in stream_events_with_positions(
                  self.text,
                  abs_start,
                  abs_end,
                ) {
                events.push(entry.0)
                lines.push(self.line_for_position(entry.1))
              }
            }
            self.pending = events
            self.pending_lines = lines
          } else {
            let out = []
            let lines = []
            for span in values {
              out.push(span.value)
              lines.push(self.line_for_position(record_start + span.end))
            }
            self.pending = out
            self.pending_lines = lines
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
    let value_start = self.start
    let end_ = parse_json_value_end(self.text, value_start)
    let value = parse_json_piece(self.text, value_start, end_)
    self.start = end_
    if self.cfg.stream {
      let events = []
      let lines = []
      for entry in stream_events_with_positions(self.text, value_start, end_) {
        events.push(entry.0)
        lines.push(self.line_for_position(entry.1))
      }
      self.pending = events
      self.pending_lines = lines
      self.pending_index = 0
      continue
    }
    let line = self.line_for_position(end_)
    self.mark_value(line)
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
fn parse_seq_value_spans(text : String) -> Array[JsonValueSpan] {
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
    let spans = try parse_json_stream_value_spans(record) catch {
      _ => []
    } noraise {
      spans => spans
    }
    for span in spans {
      out.push({
        value: span.value,
        start: record_start + span.start,
        end: record_start + span.end,
      })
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
fn parse_json_stream_value_spans(
  text : String,
) -> Array[JsonValueSpan] raise @lib.ParseError {
  let values = []
  let len = text.length()
  let mut start = leading_bom_end(text)
  while start < len {
    start = skip_ascii_ws_offset(text, start)
    if start >= len {
      return values
    }
    let end_ = parse_json_value_end(text, start)
    values.push({
      value: parse_json_piece(text, start, end_),
      start,
      end: end_,
    })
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
