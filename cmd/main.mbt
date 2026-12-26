///|
const CLI_INPUT_COMPACT_THRESHOLD : Int32 = 32768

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
  mut done : Bool
  mut slurp_loaded : Bool
  mut reader : @lib.JsonReader?
  mut counted_through : Int32
  mut newline_count : Int32
  mut last_line : Int32
  mut last_filename : String?
  mut last_error_origin_line : Int32
  mut active_filename : String
  mut open_error : String?
  mut warnings : Array[String]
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
  {
    cfg,
    stdin_source,
    specs,
    spec_index: 0,
    text: "",
    start: 0,
    source_done: true,
    source_newlines: 0,
    done: true,
    slurp_loaded: false,
    reader: None,
    counted_through: 0,
    newline_count: 0,
    last_line: 0,
    last_filename: None,
    last_error_origin_line: 0,
    active_filename: "<stdin>",
    open_error: None,
    warnings: [],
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
fn CliInputFeed::next_stdin_chunk(self : CliInputFeed) -> String? {
  while !self.source_done {
    match (self.stdin_source.next_chunk)() {
      Some(chunk) =>
        if chunk.length() > 0 {
          self.source_newlines += count_newlines(chunk)
          return Some(chunk)
        }
      None => {
        self.source_done = true
        return None
      }
    }
  }
  None
}

///|
fn CliInputFeed::init_reader(self : CliInputFeed) -> Unit {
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
    if self.source_done {
      reader.feed(self.text)
      reader.finish()
      self.text = ""
    }
    self.reader = Some(reader)
  }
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
  match spec {
    Stdin => {
      self.text = ""
      self.active_filename = "<stdin>"
      self.start = 0
      self.source_done = false
      self.source_newlines = 0
    }
    File(path) =>
      match read_cli_file(path) {
        Ok(input) => {
          self.text = input
          self.active_filename = path
          self.start = 0
          self.source_done = true
          self.source_newlines = count_newlines(input)
        }
        Err(message) => {
          self.active_filename = path
          self.last_filename = Some(path)
          self.last_line = 0
          self.open_error = Some(message)
          return false
        }
      }
  }
  self.done = false
  self.reader = None
  self.counted_through = 0
  self.newline_count = 0
  self.init_reader()
  true
}

///|
fn CliInputFeed::compact_consumed_prefix(
  self : CliInputFeed,
  consumed : Int32,
) -> Unit {
  if consumed <= 0 {
    return
  }
  let len = self.text.length()
  if consumed < CLI_INPUT_COMPACT_THRESHOLD && consumed < len {
    return
  }
  ignore(self.line_for_position(consumed))
  if consumed >= len {
    self.text = ""
  } else {
    self.text = self.text.exact_view(start=consumed).to_owned()
  }
  self.start = if self.start > consumed { self.start - consumed } else { 0 }
  self.counted_through = if self.counted_through > consumed {
    self.counted_through - consumed
  } else {
    0
  }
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
fn CliInputFeed::next_raw_value(self : CliInputFeed) -> (@lib.Value, Int32)? {
  let mut scan = self.start
  while true {
    let len = self.text.length()
    if scan >= len {
      if self.source_done {
        if self.start >= len {
          self.done = true
          return None
        }
        let line_number = self.line_for_position(scan)
        let line_text = self.text.exact_view(start=self.start).to_owned()
        self.start = len
        self.done = true
        return Some(
          (@lib.Value::string(trim_single_trailing_cr(line_text)), line_number),
        )
      }
      match self.next_stdin_chunk() {
        Some(chunk) => self.text = self.text + chunk
        None => ()
      }
      continue
    }
    if self.text.unsafe_get(scan) == '\n' {
      let line_number = self.line_for_position(scan)
      let line_text = self.text
        .exact_view(start=self.start, end=scan)
        .to_owned()
      self.start = scan + 1
      self.compact_consumed_prefix(self.start)
      return Some(
        (@lib.Value::string(trim_single_trailing_cr(line_text)), line_number),
      )
    }
    scan += 1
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
        return Some((value, reader.last_line()))
      Some(@lib.JsonReadItem::Warning(message)) =>
        if explicit {
          self.last_error_origin_line = reader.token_start_line()
          raise ParseMessage(message)
        } else {
          self.warnings.push(message)
          continue
        }
      Some(@lib.JsonReadItem::Fatal(message)) => {
        self.last_error_origin_line = reader.token_start_line()
        raise ParseMessage(message)
      }
      None => {
        if self.source_done {
          self.done = true
          return None
        }
        match self.next_stdin_chunk() {
          Some(chunk) => {
            reader.feed(chunk)
            continue
          }
          None => {
            reader.finish()
            continue
          }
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
  let values = []
  let raw = StringBuilder()
  while self.load_next_source() {
    if self.cfg.raw_input {
      if self.text.length() > self.start {
        raw.write_string(self.text.exact_view(start=self.start).to_owned())
      }
      self.text = ""
      self.start = 0
      while !self.source_done {
        match self.next_stdin_chunk() {
          Some(chunk) => raw.write_string(chunk)
          None => ()
        }
      }
    } else {
      while true {
        match self.next_current_value() {
          Some((value, _)) => values.push(value)
          None => break
        }
      }
    }
    self.last_filename = Some(self.active_filename)
    self.last_line = self.source_newlines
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

///|

///|
fn trim_single_trailing_cr(s : String) -> String {
  if s.length() > 0 && s.unsafe_get(s.length() - 1) == '\r' {
    s.exact_view(end=s.length() - 1).to_owned()
  } else {
    s
  }
}
