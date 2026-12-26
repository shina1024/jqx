///|
/// Pull-based CLI input feed. The command loop and the filter's `input` /
/// `inputs` share one cursor, so consuming a value in a subexpression advances
/// the outer command iteration as well.
priv enum CliInputSpec {
  Stdin
  Direct(String)
  File(String)
}

///|
suberror CliInputError {
  ParseMessage(String)
}

///|
priv struct CliInputFeed {
  cfg : CliArgs
  stdin_text : String
  specs : Array[CliInputSpec]
  mut spec_index : Int32
  mut text : String
  mut start : Int32
  mut done : Bool
  mut slurp_loaded : Bool
  mut reader : @lib.JsonReader?
  mut counted_through : Int32
  mut newline_count : Int32
  mut last_line : Int32
  mut last_filename : String?
  mut active_filename : String
  mut open_error : String?
  mut warnings : Array[String]
}

///|
fn CliInputFeed::make(cfg : CliArgs, stdin_text : String) -> CliInputFeed {
  let specs = []
  if cfg.inputs.length() == 0 {
    specs.push(Stdin)
  } else if cfg.inputs.length() == 1 &&
    cfg.inputs[0] != "-" &&
    !cli_path_exists(cfg.inputs[0]) {
    specs.push(Direct(cfg.inputs[0]))
  } else {
    for path in cfg.inputs {
      if path == "-" {
        specs.push(Stdin)
      } else {
        specs.push(File(path))
      }
    }
  }
  {
    cfg,
    stdin_text,
    specs,
    spec_index: 0,
    text: "",
    start: 0,
    done: true,
    slurp_loaded: false,
    reader: None,
    counted_through: 0,
    newline_count: 0,
    last_line: 0,
    last_filename: None,
    active_filename: "<stdin>",
    open_error: None,
    warnings: [],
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
fn CliInputFeed::load_next_source(self : CliInputFeed) -> Bool {
  if self.open_error is Some(_) {
    return false
  }
  if self.spec_index >= self.specs.length() {
    return false
  }
  let spec = self.specs[self.spec_index]
  self.spec_index += 1
  let text = match spec {
    Stdin => self.stdin_text
    Direct(input) => input
    File(path) =>
      match read_cli_file(path) {
        Ok(input) => input
        Err(message) => {
          self.active_filename = path
          self.last_filename = Some(path)
          self.last_line = 0
          self.open_error = Some(message)
          return false
        }
      }
  }
  let filename = match spec {
    Stdin | Direct(_) => "<stdin>"
    File(path) => path
  }
  self.text = text
  self.active_filename = filename
  self.start = 0
  self.done = false
  self.reader = None
  if !self.cfg.raw_input {
    let mode = if self.cfg.stream_errors {
      @lib.JsonReadMode::Errors
    } else if self.cfg.stream {
      @lib.JsonReadMode::Events
    } else {
      @lib.JsonReadMode::Values
    }
    let reader = @lib.JsonReader::new(
      mode~,
      seq=self.cfg.seq,
      max_depth=@lib.MAX_PARSE_DEPTH,
    )
    reader.feed(text)
    reader.finish()
    self.reader = Some(reader)
  }
  self.counted_through = 0
  self.newline_count = 0
  true
}

///|
fn CliInputFeed::mark_value(self : CliInputFeed, line : Int32) -> Unit {
  self.last_filename = Some(self.active_filename)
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
fn CliInputFeed::current_filename(self : CliInputFeed) -> String {
  self.active_filename
}

///|
fn CliInputFeed::open_error_message(self : CliInputFeed) -> String? {
  self.open_error
}

///|
fn CliInputFeed::take_warnings(self : CliInputFeed) -> Array[String] {
  let out = self.warnings.copy()
  self.warnings = []
  out
}

///|
fn CliInputFeed::next_current_value(
  self : CliInputFeed,
  explicit~ : Bool = false,
) -> (@lib.Value, Int32)? raise CliInputError {
  while true {
    if self.done {
      return None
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
      return Some(
        (@lib.Value::string(trim_single_trailing_cr(line_text)), line_number),
      )
    }
    let reader = match self.reader {
      Some(reader) => reader
      None => {
        self.done = true
        return None
      }
    }
    match reader.next() {
      Some(@lib.JsonReadItem::Value(value)) =>
        return Some((value, reader.last_line()))
      Some(@lib.JsonReadItem::Warning(message)) =>
        if explicit {
          raise ParseMessage(message)
        } else {
          self.warnings.push(message)
          continue
        }
      Some(@lib.JsonReadItem::Fatal(message)) => raise ParseMessage(message)
      None => {
        self.done = true
        return None
      }
    }
  }
  None
}

///|
fn CliInputFeed::load_slurp(
  self : CliInputFeed,
) -> @lib.Value? raise CliInputError {
  let values = []
  let raw = StringBuilder()
  while self.load_next_source() {
    if self.cfg.raw_input {
      raw.write_string(self.text)
    } else {
      while true {
        match self.next_current_value() {
          Some((value, _)) => values.push(value)
          None => break
        }
      }
    }
    self.last_filename = Some(self.active_filename)
    self.last_line = self.line_for_position(self.text.length())
  }
  if self.cfg.raw_input {
    Some(@lib.Value::string(raw.to_string()))
  } else {
    Some(@lib.Value::array(values))
  }
}

///|
fn CliInputFeed::next_value(
  self : CliInputFeed,
  explicit~ : Bool = false,
) -> @lib.Value? raise CliInputError {
  if self.open_error is Some(_) {
    return None
  }
  if self.cfg.slurp {
    if self.slurp_loaded {
      return None
    }
    self.slurp_loaded = true
    return self.load_slurp()
  }
  while true {
    if self.done {
      if !self.load_next_source() {
        return None
      }
    }
    match self.next_current_value(explicit~) {
      Some((value, line)) => {
        self.mark_value(line)
        return Some(value)
      }
      None => continue
    }
  }
  None
}

///|

///|
fn trim_single_trailing_cr(s : String) -> String {
  if s.length() > 0 && s.unsafe_get(s.length() - 1) == '\r' {
    s.exact_view(end=s.length() - 1).to_owned()
  } else {
    s
  }
}
