///|
/// Pull-based CLI input feed. The command loop and the filter's `input` /
/// `inputs` share one cursor, so consuming a value in a subexpression advances
/// the outer command iteration as well.
priv enum CliInputSpec {
  Stdin
  File(String)
}

///|
suberror CliInputError {
  ParseMessage(String)
}

///|
priv struct CliStdinSource {
  next_chunk : () -> String?
}

///|
fn CliStdinSource::from_chunks(chunks : Array[String]) -> CliStdinSource {
  let queue = chunks.copy()
  let index = [0]
  {
    next_chunk: fn() -> String? {
      if index[0] < queue.length() {
        let chunk = queue[index[0]]
        index[0] += 1
        Some(chunk)
      } else {
        None
      }
    },
  }
}

///|
fn CliStdinSource::buffered(text : String) -> CliStdinSource {
  if text.length() == 0 {
    CliStdinSource::from_chunks([])
  } else {
    CliStdinSource::from_chunks([text])
  }
}

///|
fn CliStdinSource::live() -> CliStdinSource {
  { next_chunk: fn() { read_stdin_chunk() }, }
}

///|
priv struct CliInputFeed {
  cfg : CliArgs
  stdin_source : CliStdinSource
  specs : Array[CliInputSpec]
  mut spec_index : Int32
  mut text : String
  mut start : Int32
  mut source_done : Bool
  mut source_newlines : Int32
  mut source_line_base : Int32
  mut total_newlines : Int32
  mut done : Bool
  mut slurp_loaded : Bool
  reader : @lib.JsonReader?
  mut json_finished : Bool
  mut raw_pending : StringBuilder
  mut raw_line_started : Bool
  mut last_line : Int32
  mut last_filename : String?
  mut last_error_origin_line : Int32
  mut active_filename : String
  mut open_errors : Array[String]
  mut warnings : Array[String]
  mut had_open_error : Bool
}

///|
fn CliInputFeed::make(
  cfg : CliArgs,
  stdin_text : String,
  stream_stdin~ : Bool = false,
) -> CliInputFeed {
  let source = if stream_stdin {
    CliStdinSource::live()
  } else {
    CliStdinSource::buffered(stdin_text)
  }
  CliInputFeed::make_with_source(cfg, source)
}

///|
fn CliInputFeed::make_with_source(
  cfg : CliArgs,
  stdin_source : CliStdinSource,
) -> CliInputFeed {
  let specs = []
  if cfg.inputs.length() == 0 {
    specs.push(Stdin)
  } else {
    for path in cfg.inputs {
      if path == "-" {
        specs.push(Stdin)
      } else {
        specs.push(File(path))
      }
    }
  }
  let reader = if cfg.raw_input {
    None
  } else {
    let mode = if cfg.stream_errors {
      @lib.JsonReadMode::Errors
    } else if cfg.stream {
      @lib.JsonReadMode::Events
    } else {
      @lib.JsonReadMode::Values
    }
    Some(
      @lib.JsonReader::new(mode~, seq=cfg.seq, max_depth=@lib.MAX_PARSE_DEPTH),
    )
  }
  {
    cfg,
    stdin_source,
    specs,
    spec_index: 0,
    text: "",
    start: 0,
    source_done: true,
    source_newlines: 0,
    source_line_base: 0,
    total_newlines: 0,
    done: true,
    slurp_loaded: false,
    reader,
    json_finished: false,
    raw_pending: StringBuilder(),
    raw_line_started: false,
    last_line: 0,
    last_filename: None,
    last_error_origin_line: 0,
    active_filename: "<stdin>",
    open_errors: [],
    warnings: [],
    had_open_error: false,
  }
}

///|
fn count_newlines(text : String) -> Int32 {
  let mut count = 0
  for i in 0..<text.length() {
    if text.unsafe_get(i) == '\n' {
      count += 1
    }
  }
  count
}

///|
fn CliInputFeed::next_stdin_chunk(self : CliInputFeed) -> String? {
  while !self.source_done {
    match (self.stdin_source.next_chunk)() {
      Some(chunk) => if chunk.length() > 0 { return Some(chunk) }
      None => {
        self.source_done = true
        return None
      }
    }
  }
  None
}

///|
fn CliInputFeed::load_next_source(self : CliInputFeed) -> Bool {
  while self.spec_index < self.specs.length() {
    let spec = self.specs[self.spec_index]
    self.spec_index += 1
    match spec {
      Stdin => {
        self.text = ""
        self.active_filename = "<stdin>"
        self.start = 0
        self.source_done = false
        self.source_newlines = 0
        self.source_line_base = self.total_newlines
        self.done = false
        return true
      }
      File(path) =>
        match read_cli_file(path) {
          Ok(input) => {
            self.active_filename = path
            self.start = 0
            self.source_done = true
            self.source_newlines = 0
            self.source_line_base = self.total_newlines
            self.done = false
            if self.cfg.raw_input {
              self.text = input
            } else {
              self.text = ""
              match self.reader {
                Some(reader) => {
                  let newlines = count_newlines(input)
                  self.source_newlines = newlines
                  self.total_newlines += newlines
                  reader.feed(input)
                }
                None => ()
              }
            }
            return true
          }
          Err(message) => {
            self.active_filename = path
            self.source_newlines = 0
            self.source_line_base = self.total_newlines
            self.last_filename = Some(path)
            self.last_line = 0
            self.open_errors.push(message)
            self.had_open_error = true
            continue
          }
        }
    }
  }
  false
}

///|
fn CliInputFeed::compact_raw_prefix(self : CliInputFeed) -> Unit {
  if self.start <= 0 {
    return
  }
  let len = self.text.length()
  if self.start < @lib.JSON_BUFFER_COMPACT_THRESHOLD && self.start < len {
    return
  }
  if self.start >= len {
    self.text = ""
  } else {
    self.text = self.text.exact_view(start=self.start).to_owned()
  }
  self.start = 0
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
fn CliInputFeed::last_error_origin_line(self : CliInputFeed) -> Int32 {
  self.last_error_origin_line
}

///|
fn CliInputFeed::had_open_error(self : CliInputFeed) -> Bool {
  self.had_open_error
}

///|
fn CliInputFeed::take_open_errors(self : CliInputFeed) -> Array[String] {
  let out = self.open_errors.copy()
  self.open_errors = []
  out
}

///|
fn CliInputFeed::take_warnings(self : CliInputFeed) -> Array[String] {
  let out = self.warnings.copy()
  self.warnings = []
  out
}

///|
fn CliInputFeed::next_raw_value(self : CliInputFeed) -> (@lib.Value, Int32)? {
  while true {
    let len = self.text.length()
    if self.start >= len {
      if !self.source_done {
        match self.next_stdin_chunk() {
          Some(chunk) => {
            self.text = self.text + chunk
            continue
          }
          None => continue
        }
      }
      if self.load_next_source() {
        continue
      }
      if self.raw_line_started {
        let value = self.raw_pending.to_string()
        self.raw_pending = StringBuilder()
        self.raw_line_started = false
        self.done = true
        return Some((@lib.Value::string(value), self.source_newlines))
      }
      self.done = true
      return None
    }
    let mut scan = self.start
    while scan < len && self.text.unsafe_get(scan) != '\n' {
      scan += 1
    }
    if scan < len {
      let chunk = self.text.exact_view(start=self.start, end=scan).to_owned()
      if chunk.length() > 0 {
        self.raw_pending.write_string(chunk)
        self.raw_line_started = true
      }
      let value = self.raw_pending.to_string()
      self.raw_pending = StringBuilder()
      self.raw_line_started = false
      self.start = scan + 1
      self.source_newlines += 1
      self.total_newlines += 1
      self.compact_raw_prefix()
      return Some((@lib.Value::string(value), self.source_newlines))
    } else {
      let chunk = self.text.exact_view(start=self.start).to_owned()
      if chunk.length() > 0 {
        self.raw_pending.write_string(chunk)
        self.raw_line_started = true
      }
      self.start = len
      self.compact_raw_prefix()
      continue
    }
  }
  None
}

///|
fn CliInputFeed::next_current_value(
  self : CliInputFeed,
  explicit~ : Bool = false,
) -> (@lib.Value, Int32)? raise CliInputError {
  if self.done {
    return None
  }
  if self.cfg.raw_input {
    return self.next_raw_value()
  }
  while true {
    let reader = match self.reader {
      Some(reader) => reader
      None => {
        self.done = true
        return None
      }
    }
    match reader.next() {
      Some(@lib.JsonReadItem::Value(value)) =>
        return Some(
          (value, (reader.last_line() - self.source_line_base).max(0)),
        )
      Some(@lib.JsonReadItem::Warning(message)) =>
        if explicit {
          self.last_error_origin_line = (reader.token_start_line() -
          self.source_line_base).max(0)
          raise ParseMessage(message)
        } else {
          self.warnings.push(message)
          continue
        }
      Some(@lib.JsonReadItem::Fatal(message)) => {
        self.last_error_origin_line = (reader.token_start_line() -
        self.source_line_base).max(0)
        raise ParseMessage(message)
      }
      None => {
        if self.source_done {
          if self.load_next_source() {
            continue
          }
          if !self.json_finished {
            self.json_finished = true
            reader.finish()
            continue
          }
          self.done = true
          return None
        }
        match self.next_stdin_chunk() {
          Some(chunk) => {
            let newlines = count_newlines(chunk)
            self.source_newlines += newlines
            self.total_newlines += newlines
            reader.feed(chunk)
            continue
          }
          None => continue
        }
      }
    }
  }
  None
}

///|
fn CliInputFeed::load_slurp(
  self : CliInputFeed,
) -> @lib.Value? raise CliInputError {
  if self.cfg.raw_input {
    let raw = StringBuilder()
    while self.load_next_source() {
      if self.source_done {
        let input = self.text
        self.text = ""
        self.start = 0
        self.source_newlines = count_newlines(input)
        raw.write_string(input)
      } else {
        while true {
          match self.next_stdin_chunk() {
            Some(chunk) => {
              raw.write_string(chunk)
              self.source_newlines += count_newlines(chunk)
            }
            None => break
          }
        }
      }
    }
    self.last_filename = Some(self.active_filename)
    self.last_line = self.source_newlines
    Some(@lib.Value::string(raw.to_string()))
  } else {
    let values = []
    if self.load_next_source() {
      while true {
        match self.next_current_value() {
          Some((value, _)) => values.push(value)
          None => break
        }
      }
    }
    self.last_filename = Some(self.active_filename)
    self.last_line = self.source_newlines
    Some(@lib.Value::array(values))
  }
}

///|
fn CliInputFeed::next_value(
  self : CliInputFeed,
  explicit~ : Bool = false,
) -> @lib.Value? raise CliInputError {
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
        if self.last_filename is None {
          self.last_filename = Some(self.active_filename)
          self.last_line = 0
        }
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
