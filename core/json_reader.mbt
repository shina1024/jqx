///|
/// Incremental JSON reader shared by CLI `--stream` / `--stream-errors` /
/// `--seq` and the public pull-input APIs.

///|
pub(all) enum JsonReadMode {
  Values
  Events
  Errors
}

///|
pub(all) enum JsonReadItem {
  Value(Value)
  Warning(String)
  Fatal(String)
}

///|
priv enum JsonReadLexState {
  LexNormal
  LexBare
  LexString
  LexEscaped
  LexSeekRecord
  LexSkipLine
}

///|
priv enum JsonReadSlot {
  Index(Int32)
  Key
  Field(String)
  ValueSlot(String)
}

///|
priv enum JsonReadPhase {
  ReadPhaseEmpty
  ReadPhaseExpectingItem
  ReadPhaseValueComplete
}

///|
priv enum JsonStreamLastSeen {
  StreamNone
  StreamValue
  StreamOpenArray
  StreamOpenObject
  StreamComma
  StreamColon
}

///|
priv struct JsonReadLevel {
  path : Array[Value]
  is_array : Bool
  mut slot : JsonReadSlot
  mut phase : JsonReadPhase
  mut last_child_path : Array[Value]
  keys : Array[String]
  values : Array[Value]
}

///|
struct JsonReader {
  mode : JsonReadMode
  seq : Bool
  max_depth : Int32
  mut strip_bom : Bool
  mut strict_parse : Bool
  mut text : String
  mut offset : Int32
  mut line : Int32
  mut col : Int32
  mut eof : Bool
  mut done : Bool
  mut fatal : String?
  mut last_parse_error : ParseError?
  mut lex_state : JsonReadLexState
  mut token : StringBuilder
  mut levels : Array[JsonReadLevel]
  mut pending : Array[(JsonReadItem, Int32)]
  mut pending_index : Int32
  mut last_line : Int32
  mut counted_through : Int32
  mut newline_count : Int32
  mut token_end : Int32
  mut token_start_line : Int32
  mut start_checked : Bool
  mut seq_skipping_error : Bool
  mut pending_high_surrogate : Bool
  mut stream_last_seen : JsonStreamLastSeen
  mut stream_next : Value?
  mut stream_path : Array[Value]
  mut step_failed : Bool
}

///|
pub fn JsonReader::new(
  mode~ : JsonReadMode,
  seq~ : Bool = false,
  max_depth~ : Int32 = MAX_PARSE_DEPTH,
) -> JsonReader {
  {
    mode,
    seq,
    max_depth,
    strip_bom: true,
    strict_parse: false,
    text: "",
    offset: 0,
    line: 1,
    col: 0,
    eof: false,
    done: false,
    fatal: None,
    last_parse_error: None,
    lex_state: if seq {
      LexSeekRecord
    } else {
      LexNormal
    },
    token: StringBuilder(),
    levels: [],
    pending: [],
    pending_index: 0,
    last_line: 0,
    counted_through: 0,
    newline_count: 0,
    token_end: 0,
    token_start_line: 1,
    start_checked: false,
    seq_skipping_error: false,
    pending_high_surrogate: false,
    stream_last_seen: StreamNone,
    stream_next: None,
    stream_path: [],
    step_failed: false,
  }
}

///|
fn JsonReader::new_parse(max_depth : Int32) -> JsonReader {
  let reader = JsonReader::new(mode=Values, max_depth~)
  reader.strip_bom = false
  reader.strict_parse = true
  reader
}

///|
pub fn JsonReader::feed(self : JsonReader, chunk : StringView) -> Unit {
  let len = self.text.length()
  if len == 0 {
    self.text = chunk.to_owned()
    return
  }
  if self.offset >= len {
    ignore(self.line_for_position(self.offset))
    self.text = chunk.to_owned()
    self.offset = 0
    self.counted_through = 0
    self.token_end = 0
    return
  }
  self.text = self.text + chunk.to_owned()
}

///|
pub fn JsonReader::finish(self : JsonReader) -> Unit {
  self.eof = true
}

///|
pub fn JsonReader::last_line(self : JsonReader) -> Int32 {
  self.last_line
}

///|
/// Returns the line where the token currently being parsed started. This is
/// used to report the input origin of runtime parse errors, matching jq.
pub fn JsonReader::token_start_line(self : JsonReader) -> Int32 {
  self.token_start_line
}

///|
fn JsonReader::count_unit_for_col(self : JsonReader, unit : Int32) -> Unit {
  if unit >= 0xDC00 && unit <= 0xDFFF && self.pending_high_surrogate {
    self.col += 1
    self.pending_high_surrogate = false
    return
  }
  self.pending_high_surrogate = false
  if unit >= 0xD800 && unit <= 0xDBFF {
    self.col += 3
    self.pending_high_surrogate = true
  } else if unit >= 0xDC00 && unit <= 0xDFFF {
    self.col += 3
  } else if unit <= 0x7F {
    self.col += 1
  } else if unit <= 0x7FF {
    self.col += 2
  } else {
    self.col += 3
  }
}

///|
fn JsonReader::line_for_position(self : JsonReader, pos : Int32) -> Int32 {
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
fn JsonReader::clear_state(self : JsonReader) -> Unit {
  self.token = StringBuilder()
  self.levels = []
  self.stream_last_seen = StreamNone
  self.stream_next = None
  self.stream_path = []
}

///|
fn JsonReader::reset_record(self : JsonReader) -> Unit {
  self.clear_state()
  self.lex_state = LexNormal
}

///|
fn JsonReader::reset_after_error(self : JsonReader) -> Unit {
  self.clear_state()
  if self.seq {
    self.lex_state = LexSeekRecord
    self.seq_skipping_error = true
  } else {
    self.lex_state = LexSkipLine
  }
}

///|
fn JsonReader::current_path(self : JsonReader) -> Array[Value] {
  if self.levels.length() == 0 {
    return []
  }
  let top = self.levels[self.levels.length() - 1]
  let path = top.path.copy()
  match top.slot {
    Index(i) => path.push(Value::number(i.to_double()))
    Key => path.push(Value::null())
    Field(name) | ValueSlot(name) => path.push(Value::string(name))
  }
  path
}

///|
fn JsonReader::error_path(self : JsonReader) -> Array[Value] {
  if self.mode is Values {
    self.current_path()
  } else {
    self.stream_path.copy()
  }
}

///|
fn JsonReader::error_at(
  self : JsonReader,
  message : String,
  path : Array[Value],
  need_rs~ : Bool = true,
) -> Unit {
  if self.strict_parse {
    self.fail_parse(
      InvalidJson({ line: self.line, column: self.col, }, message),
    )
    return
  }
  self.step_failed = true
  let mut full = message +
    " at line " +
    self.line.to_string() +
    ", column " +
    self.col.to_string()
  if self.seq && need_rs {
    full = full + " (need RS to resync)"
  }
  match self.mode {
    Errors => {
      self.pending.push(
        (
          Value(Value::array([Value::string(full), Value::array(path)])),
          self.line,
        ),
      )
      self.reset_after_error()
    }
    Values | Events =>
      if self.seq {
        self.pending.push((Warning(full), self.line))
        self.reset_after_error()
      } else {
        self.fatal = Some(full)
        self.done = true
      }
  }
}

///|
fn JsonReader::fail_parse(self : JsonReader, err : ParseError) -> Unit {
  self.last_parse_error = Some(err)
  self.fatal = Some(err.to_string())
  self.done = true
}

///|
fn JsonReader::take_parse_error(self : JsonReader) -> ParseError? {
  let err = self.last_parse_error
  self.last_parse_error = None
  err
}

///|
fn JsonReader::stream_emit_pair(self : JsonReader, value : Value) -> Unit {
  self.pending.push(
    (
      Value(Value::array([Value::array(self.stream_path.copy()), value])),
      self.line,
    ),
  )
}

///|
fn JsonReader::stream_emit_leaf(self : JsonReader, value : Value) -> Unit {
  let path = Value::array(self.stream_path.copy())
  self.pending.push((Value(Value::array([path, value])), self.line))
  self.pending.push((Value(Value::array([path])), self.line))
}

///|
fn JsonReader::stream_emit_end_marker(self : JsonReader) -> Unit {
  self.pending.push(
    (Value(Value::array([Value::array(self.stream_path.copy())])), self.line),
  )
}

///|
fn JsonReader::stream_emit_empty(self : JsonReader, value : Value) -> Unit {
  self.pending.push(
    (
      Value(Value::array([Value::array(self.stream_path.copy()), value])),
      self.line,
    ),
  )
}

///|
fn JsonReader::stream_value(self : JsonReader, value : Value) -> Unit {
  if self.stream_next is Some(_) || self.stream_last_seen is StreamValue {
    self.error_at("Expected separator between values", self.stream_path.copy())
    return
  }
  self.stream_next = Some(value)
  if self.stream_path.length() > 0 {
    self.stream_last_seen = StreamValue
  } else {
    self.stream_last_seen = StreamNone
    match self.stream_next {
      Some(top_value) => {
        let line = self.line_for_position(self.token_end)
        self.pending.push(
          (
            Value(
              Value::array([Value::array(self.stream_path.copy()), top_value]),
            ),
            line,
          ),
        )
        self.stream_next = None
      }
      None => ()
    }
  }
}

///|
fn JsonReader::stream_open_container(self : JsonReader, array : Bool) -> Unit {
  if self.stream_path.length() >= self.max_depth {
    self.error_at("Exceeds depth limit for parsing", self.stream_path.copy())
    return
  }
  if array {
    if self.stream_next is Some(_) {
      self.error_at(
        "Expected a separator between values",
        self.stream_path.copy(),
      )
      return
    }
    if self.stream_last_seen is StreamOpenObject {
      self.error_at(
        "Expected string key after '{', not '['",
        self.stream_path.copy(),
      )
      return
    }
    if self.stream_last_seen is StreamComma {
      let top = self.stream_path[self.stream_path.length() - 1]
      match top {
        Number(_, _) => ()
        _ => {
          self.error_at(
            "Expected string key after ',' in object, not '['",
            self.stream_path.copy(),
          )
          return
        }
      }
    }
    self.stream_path.push(Value::number(0.0))
    self.stream_last_seen = StreamOpenArray
  } else {
    if self.stream_last_seen is StreamValue {
      self.error_at(
        "Expected a separator between values",
        self.stream_path.copy(),
      )
      return
    }
    if self.stream_last_seen is StreamOpenObject {
      self.error_at(
        "Expected string key after '{', not '{'",
        self.stream_path.copy(),
      )
      return
    }
    if self.stream_last_seen is StreamComma {
      let top = self.stream_path[self.stream_path.length() - 1]
      match top {
        Number(_, _) => ()
        _ => {
          self.error_at(
            "Expected string key after ',' in object, not '{'",
            self.stream_path.copy(),
          )
          return
        }
      }
    }
    self.stream_path.push(Value::null())
    self.stream_last_seen = StreamOpenObject
  }
}

///|
fn JsonReader::stream_handle_colon(self : JsonReader) -> Unit {
  if self.stream_path.length() == 0 {
    self.error_at("':' not as part of an object", self.stream_path.copy())
    return
  }
  let index = self.stream_path.length() - 1
  match self.stream_path[index] {
    Number(_, _) => {
      self.error_at("':' not as part of an object", self.stream_path.copy())
      return
    }
    _ => ()
  }
  if self.stream_next is None || self.stream_last_seen is StreamNone {
    self.error_at("Expected string key before ':'", self.stream_path.copy())
    return
  }
  match self.stream_next {
    Some(String(name)) => {
      if !(self.stream_last_seen is StreamValue) {
        self.error_at("':' should follow a key", self.stream_path.copy())
        return
      }
      self.stream_last_seen = StreamColon
      self.stream_path[index] = Value::string(name)
      self.stream_next = None
    }
    _ => self.error_at("Object keys must be strings", self.stream_path.copy())
  }
}

///|
fn JsonReader::stream_handle_comma(self : JsonReader) -> Unit {
  if !(self.stream_last_seen is StreamValue) {
    self.error_at("Expected value before ','", self.stream_path.copy())
    return
  }
  if self.stream_path.length() == 0 {
    self.error_at(
      "',' not as part of an object or array",
      self.stream_path.copy(),
    )
    return
  }
  let index = self.stream_path.length() - 1
  match self.stream_path[index] {
    Number(i, _) => {
      match self.stream_next {
        Some(value) => {
          self.stream_emit_pair(value)
          self.stream_next = None
        }
        None => ()
      }
      self.stream_path[index] = Value::number(i + 1.0)
      self.stream_last_seen = StreamComma
    }
    String(_) => {
      match self.stream_next {
        Some(value) => {
          self.stream_emit_pair(value)
          self.stream_next = None
        }
        None => ()
      }
      self.stream_path[index] = Value::null()
      self.stream_last_seen = StreamComma
    }
    _ =>
      self.error_at(
        "Objects must consist of key:value pairs",
        self.stream_path.copy(),
      )
  }
}

///|
fn JsonReader::stream_close_array(self : JsonReader) -> Unit {
  if self.stream_path.length() == 0 {
    self.error_at("Unmatched ']' at the top-level", self.stream_path.copy())
    return
  }
  if self.stream_last_seen is StreamComma {
    self.error_at("Expected another array element", self.stream_path.copy())
    return
  }
  let top = self.stream_path[self.stream_path.length() - 1]
  let is_number = match top {
    Number(_, _) => true
    _ => false
  }
  if !is_number {
    self.error_at(
      "Unmatched ']' in the middle of an object",
      self.stream_path.copy(),
    )
    return
  }
  let last_seen = self.stream_last_seen
  match self.stream_next {
    Some(value) => {
      self.stream_next = None
      self.stream_emit_leaf(value)
    }
    None => if !(last_seen is StreamOpenArray) { self.stream_emit_end_marker() }
  }
  ignore(self.stream_path.pop())
  if last_seen is StreamOpenArray {
    self.stream_emit_empty(Value::array([]))
  }
  if self.stream_path.length() == 0 {
    self.stream_last_seen = StreamNone
  } else {
    self.stream_last_seen = StreamValue
  }
}

///|
fn JsonReader::stream_close_object(self : JsonReader) -> Unit {
  if self.stream_path.length() == 0 {
    self.error_at("Unmatched '}' at the top-level", self.stream_path.copy())
    return
  }
  if self.stream_last_seen is StreamComma {
    self.error_at("Expected another key:value pair", self.stream_path.copy())
    return
  }
  let top = self.stream_path[self.stream_path.length() - 1]
  match top {
    Number(_, _) => {
      self.error_at(
        "Unmatched '}' in the middle of an array",
        self.stream_path.copy(),
      )
      return
    }
    _ => ()
  }
  let last_seen = self.stream_last_seen
  match self.stream_next {
    Some(value) => {
      match top {
        String(_) => ()
        _ => {
          self.error_at(
            "Objects must consist of key:value pairs",
            self.stream_path.copy(),
          )
          return
        }
      }
      self.stream_next = None
      self.stream_emit_leaf(value)
    }
    None => {
      if last_seen is StreamColon {
        self.error_at(
          "Missing value in key:value pair",
          self.stream_path.copy(),
        )
        return
      }
      if last_seen is StreamOpenArray {
        self.error_at(
          "Unmatched '}' in the middle of an array",
          self.stream_path.copy(),
        )
        return
      }
      if !(last_seen is StreamValue) && !(last_seen is StreamOpenObject) {
        self.error_at("Unmatched '}'", self.stream_path.copy())
        return
      }
      if !(last_seen is StreamOpenObject) {
        self.stream_emit_end_marker()
      }
    }
  }
  ignore(self.stream_path.pop())
  if last_seen is StreamOpenObject {
    self.stream_emit_empty(Value::object(Map([])))
  }
  if self.stream_path.length() == 0 {
    self.stream_last_seen = StreamNone
  } else {
    self.stream_last_seen = StreamValue
  }
}

///|
fn JsonReader::stream_process_normal_char(self : JsonReader, ch : Char) -> Unit {
  if is_ascii_ws(ch) {
    return
  }
  self.token_start_line = self.line
  match ch {
    '{' => self.stream_open_container(false)
    '[' => self.stream_open_container(true)
    '}' => self.stream_close_object()
    ']' => self.stream_close_array()
    ':' => self.stream_handle_colon()
    ',' => self.stream_handle_comma()
    '"' => {
      self.lex_state = LexString
      self.token = StringBuilder()
      self.token.write_char('"')
    }
    _ => {
      self.lex_state = LexBare
      self.token = StringBuilder()
      self.token.write_char(ch)
    }
  }
}

///|
fn JsonReader::stream_finish_input(self : JsonReader) -> Unit {
  if self.seq && self.lex_state is LexSeekRecord {
    if !self.seq_skipping_error {
      self.error_at(
        "Unfinished abandoned text at EOF",
        self.stream_path.copy(),
        need_rs=false,
      )
    }
  } else if self.lex_state is LexBare {
    self.finish_atom(true)
    if self.fatal is None && self.stream_path.length() > 0 {
      self.error_at(
        "Unfinished JSON term at EOF",
        self.stream_path.copy(),
        need_rs=false,
      )
    }
  } else if (match self.lex_state {
      LexString | LexEscaped => true
      _ => false
    }) {
    self.error_at(
      "Unfinished string at EOF",
      self.stream_path.copy(),
      need_rs=false,
    )
  } else if self.stream_path.length() > 0 {
    self.error_at(
      "Unfinished JSON term at EOF",
      self.stream_path.copy(),
      need_rs=false,
    )
  }
  if self.fatal is None {
    self.done = true
  }
}

///|
fn JsonReader::emit_value(
  self : JsonReader,
  value : Value,
  path : Array[Value],
  top_level~ : Bool,
  line~ : Int32,
) -> Unit {
  if top_level {
    if self.mode is Values {
      self.pending.push((Value(value), line))
    } else {
      self.pending.push(
        (Value(Value::array([Value::array(path), value])), line),
      )
    }
  } else {
    self.pending.push((Value(Value::array([Value::array(path), value])), line))
  }
}

///|
fn JsonReader::attach_value(
  self : JsonReader,
  value : Value,
  value_path : Array[Value],
  line~ : Int32 = 0,
) -> Unit {
  if self.levels.length() == 0 {
    self.emit_value(value, [], top_level=true, line~)
    return
  }
  let top = self.levels[self.levels.length() - 1]
  match top.slot {
    Index(_) => if self.mode is Values { top.values.push(value) }
    ValueSlot(name) =>
      if self.mode is Values {
        top.keys.push(name)
        top.values.push(value)
      }
    Key | Field(_) => {
      self.error_at("Expected string key before ':'", self.current_path())
      return
    }
  }
  top.last_child_path = value_path
  top.phase = ReadPhaseValueComplete
  if !(self.mode is Values) {
    self.emit_value(value, value_path, top_level=false, line~)
  }
}

///|
fn JsonReader::finish_scalar(self : JsonReader, value : Value) -> Unit {
  if !(self.mode is Values) {
    self.stream_value(value)
    return
  }
  if self.levels.length() == 0 {
    let line = self.line_for_position(self.token_end)
    self.emit_value(value, [], top_level=true, line~)
    return
  }
  let top = self.levels[self.levels.length() - 1]
  if !top.is_array && top.slot is Key {
    match value {
      String(name) => {
        top.slot = Field(name)
        top.phase = ReadPhaseExpectingItem
      }
      _ => self.error_at("Object keys must be strings", self.current_path())
    }
    return
  }
  if top.phase is ReadPhaseValueComplete {
    self.error_at("Expected separator between values", self.current_path())
    return
  }
  match top.slot {
    Field(_) => {
      self.error_at("Expected separator between values", self.current_path())
      return
    }
    _ => ()
  }
  let path = self.current_path()
  let line = self.line_for_position(
    skip_ascii_ws_offset(self.text, self.token_end),
  )
  self.attach_value(value, path, line~)
}

///|
fn JsonReader::finish_atom(self : JsonReader, eof : Bool) -> Unit {
  self.token_end = if eof { self.offset } else { self.offset - 1 }
  let raw = self.token.to_string()
  self.token = StringBuilder()
  self.lex_state = LexNormal
  match parse_json_bare_token(raw) {
    Ok(value) =>
      if eof &&
        self.seq &&
        self.mode is Values &&
        self.levels.length() == 0 &&
        (match value {
          Number(_, _) => true
          _ => false
        }) {
        self.error_at(
          "Potentially truncated top-level numeric value at EOF",
          self.current_path(),
          need_rs=false,
        )
      } else if self.mode is Values {
        self.finish_scalar(value)
      } else {
        self.stream_value(value)
      }
    Err(err) =>
      if self.strict_parse {
        let pos = { line: self.line, column: self.col, }
        let parse_err = match err {
          JsonScalarError::InvalidNumericLiteral =>
            if eof {
              InvalidNumericLiteralAtEof(pos)
            } else {
              InvalidNumericLiteral(pos)
            }
          JsonScalarError::InvalidLiteral =>
            if eof {
              InvalidLiteralAtEof(pos)
            } else {
              InvalidLiteral(pos)
            }
          JsonScalarError::InvalidStringLiteral(_) =>
            if eof {
              InvalidStringLiteralAtEof(pos)
            } else {
              InvalidStringLiteral(pos)
            }
          JsonScalarError::InvalidEscape => ParseError::InvalidEscape(pos)
          JsonScalarError::InvalidUnicodeEscape =>
            ParseError::InvalidUnicodeEscape(pos)
          JsonScalarError::InvalidUnicodeEscapeCharacters =>
            ParseError::InvalidUnicodeEscapeCharacters(pos)
          JsonScalarError::InvalidSurrogateEscape =>
            ParseError::InvalidSurrogateEscape(pos)
          JsonScalarError::InvalidStringControl =>
            ParseError::InvalidStringControl(pos)
          JsonScalarError::UnfinishedString => ParseError::UnfinishedString(pos)
        }
        self.fail_parse(parse_err)
      } else {
        let mut message = json_scalar_error_message(err)
        if eof {
          message = message + " at EOF"
        }
        self.error_at(message, self.error_path(), need_rs=!eof)
      }
  }
}

///|
fn JsonReader::handle_colon(self : JsonReader) -> Unit {
  if self.levels.length() == 0 {
    self.error_at("Expected string key before ':'", [])
    return
  }
  let top = self.levels[self.levels.length() - 1]
  if top.is_array {
    if top.phase is ReadPhaseValueComplete {
      self.error_at("':' not as part of an object", self.current_path())
    } else {
      self.error_at("Expected string key before ':'", self.current_path())
    }
    return
  }
  match top.slot {
    Key => self.error_at("Expected string key before ':'", self.current_path())
    Field(name) => {
      top.slot = ValueSlot(name)
      top.phase = ReadPhaseExpectingItem
    }
    ValueSlot(_) =>
      if top.phase is ReadPhaseExpectingItem {
        self.error_at("Expected string key before ':'", self.current_path())
      } else {
        self.error_at("':' not as part of an object", self.current_path())
      }
    Index(_) => abort("unreachable")
  }
}

///|
fn JsonReader::handle_comma(self : JsonReader) -> Unit {
  if self.levels.length() == 0 {
    self.error_at("Expected value before ','", [])
    return
  }
  let top = self.levels[self.levels.length() - 1]
  if top.slot is Field(_) {
    self.error_at(
      "Objects must consist of key:value pairs",
      self.current_path(),
    )
    return
  }
  if !(top.phase is ReadPhaseValueComplete) {
    self.error_at("Expected value before ','", self.current_path())
    return
  }
  top.slot = match top.slot {
    Index(i) => Index(i + 1)
    ValueSlot(_) | Field(_) | Key => Key
  }
  top.phase = ReadPhaseExpectingItem
}

///|
fn JsonReader::open_container(self : JsonReader, array : Bool) -> Unit {
  if self.levels.length() >= self.max_depth {
    if self.strict_parse {
      self.fail_parse(DepthLimitExceeded)
    } else {
      self.error_at("Exceeds depth limit for parsing", self.current_path())
    }
    return
  }
  if self.levels.length() > 0 {
    let top = self.levels[self.levels.length() - 1]
    if top.phase is ReadPhaseValueComplete {
      self.error_at("Expected separator between values", self.current_path())
      return
    }
    if !top.is_array {
      match top.slot {
        Key => {
          self.error_at("Expected string key before ':'", self.current_path())
          return
        }
        Field(_) => {
          self.error_at(
            "Expected separator between values",
            self.current_path(),
          )
          return
        }
        _ => ()
      }
    }
  }
  let path = self.current_path()
  self.levels.push({
    path,
    is_array: array,
    slot: if array {
      Index(0)
    } else {
      Key
    },
    phase: ReadPhaseEmpty,
    last_child_path: path,
    keys: [],
    values: [],
  })
}

///|
fn JsonReader::pop_level(self : JsonReader) -> JsonReadLevel {
  let level = self.levels.pop().unwrap()
  if self.levels.length() > 0 {
    let parent = self.levels[self.levels.length() - 1]
    parent.last_child_path = level.path
    parent.phase = ReadPhaseValueComplete
  }
  level
}

///|
fn materialized_level(level : JsonReadLevel) -> Value {
  if level.is_array {
    Value::array(level.values)
  } else {
    let entries = []
    for i in 0..<level.keys.length() {
      entries.push((level.keys[i], level.values[i]))
    }
    Value::object_from_entries(entries)
  }
}

///|
fn JsonReader::close_container(self : JsonReader, array : Bool) -> Unit {
  if self.levels.length() == 0 {
    let message = if array { "Unmatched ']'" } else { "Unmatched '}'" }
    self.error_at(message, [])
    return
  }
  let top = self.levels[self.levels.length() - 1]
  if top.is_array != array {
    if array {
      self.error_at("Unmatched ']'", self.current_path())
    } else if top.phase is ReadPhaseValueComplete {
      self.error_at(
        "Objects must consist of key:value pairs",
        self.current_path(),
      )
    } else {
      self.error_at("Unmatched '}'", self.current_path())
    }
    return
  }
  if top.phase is ReadPhaseExpectingItem {
    if array {
      self.error_at("Expected another array element", self.current_path())
    } else {
      match top.slot {
        ValueSlot(_) => self.error_at("Unmatched '}'", self.current_path())
        Field(_) =>
          self.error_at(
            "Objects must consist of key:value pairs",
            self.current_path(),
          )
        Key =>
          self.error_at("Expected another key-value pair", self.current_path())
        Index(_) => abort("unreachable")
      }
    }
    return
  }
  let empty = top.phase is ReadPhaseEmpty
  if empty {
    let empty_value = if array {
      Value::array([])
    } else {
      Value::object(Map([]))
    }
    if !(self.mode is Values) {
      let line = self.line_for_position(self.offset - 1)
      self.pending.push(
        (Value(Value::array([Value::array(top.path), empty_value])), line),
      )
    }
    let level = self.pop_level()
    if self.mode is Values {
      if self.levels.length() == 0 {
        let line = self.line_for_position(self.offset)
        self.emit_value(empty_value, [], top_level=true, line~)
      } else {
        self.attach_value(empty_value, level.path)
      }
    }
    return
  }
  if !(self.mode is Values) {
    let line = self.line_for_position(self.offset - 1)
    self.pending.push(
      (Value(Value::array([Value::array(top.last_child_path)])), line),
    )
    ignore(self.pop_level())
    return
  }
  let value = materialized_level(top)
  let level = self.pop_level()
  if self.levels.length() == 0 {
    let line = self.line_for_position(self.offset)
    self.emit_value(value, [], top_level=true, line~)
  } else {
    self.attach_value(value, level.path)
  }
}

///|
fn JsonReader::process_normal_char(self : JsonReader, ch : Char) -> Unit {
  if !(self.mode is Values) {
    self.stream_process_normal_char(ch)
    return
  }
  if is_ascii_ws(ch) {
    return
  }
  self.token_start_line = self.line
  match ch {
    '{' => self.open_container(false)
    '[' => self.open_container(true)
    '}' => self.close_container(false)
    ']' => self.close_container(true)
    ':' => self.handle_colon()
    ',' => self.handle_comma()
    '"' => {
      self.lex_state = LexString
      self.token = StringBuilder()
      self.token.write_char('"')
    }
    _ => {
      self.lex_state = LexBare
      self.token = StringBuilder()
      self.token.write_char(ch)
    }
  }
}

///|
fn JsonReader::finish_input(self : JsonReader) -> Unit {
  if !(self.mode is Values) {
    self.stream_finish_input()
    return
  }
  if self.seq && self.lex_state is LexSeekRecord {
    if !self.seq_skipping_error {
      self.error_at(
        "Unfinished abandoned text at EOF",
        self.current_path(),
        need_rs=false,
      )
    }
  } else if self.lex_state is LexBare {
    self.finish_atom(true)
    if self.fatal is None && self.levels.length() > 0 {
      if self.strict_parse {
        self.fail_parse(
          UnfinishedJsonTermAtEof({ line: self.line, column: self.col, }),
        )
      } else {
        self.error_at(
          "Unfinished JSON term at EOF",
          self.current_path(),
          need_rs=false,
        )
      }
    }
  } else if (match self.lex_state {
      LexString | LexEscaped => true
      _ => false
    }) {
    if self.strict_parse {
      self.fail_parse(UnfinishedString({ line: self.line, column: self.col, }))
    } else {
      self.error_at(
        "Unfinished string at EOF",
        self.current_path(),
        need_rs=false,
      )
    }
  } else if self.levels.length() > 0 {
    if self.strict_parse {
      self.fail_parse(
        UnfinishedJsonTermAtEof({ line: self.line, column: self.col, }),
      )
    } else {
      self.error_at(
        "Unfinished JSON term at EOF",
        self.current_path(),
        need_rs=false,
      )
    }
  }
  if self.fatal is None {
    self.done = true
  }
}

///|
fn JsonReader::maybe_compact(self : JsonReader) -> Unit {
  if self.offset == 0 {
    return
  }
  if self.pending_index < self.pending.length() {
    return
  }
  match self.lex_state {
    LexBare | LexString | LexEscaped => return
    _ => ()
  }
  let len = self.text.length()
  if self.offset < JSON_BUFFER_COMPACT_THRESHOLD && self.offset < len {
    return
  }
  let consumed = self.offset
  ignore(self.line_for_position(consumed))
  if consumed >= len {
    self.text = ""
  } else {
    self.text = self.text.exact_view(start=consumed).to_owned()
  }
  self.offset = 0
  self.counted_through = if self.counted_through > consumed {
    self.counted_through - consumed
  } else {
    0
  }
  self.token_end = if self.token_end > consumed {
    self.token_end - consumed
  } else {
    0
  }
}

///|
pub fn JsonReader::next(self : JsonReader) -> JsonReadItem? {
  if self.fatal is Some(message) {
    self.fatal = None
    return Some(Fatal(message))
  }
  if !self.start_checked && self.text.length() > 0 {
    self.start_checked = true
    if self.strip_bom && self.text.unsafe_get(0) == '\u{FEFF}' {
      self.offset = 1
    }
  }
  self.maybe_compact()
  while self.pending_index >= self.pending.length() {
    if self.pending.length() > 0 {
      self.pending = []
      self.pending_index = 0
    }
    if self.done {
      if self.fatal is Some(message) {
        self.fatal = None
        return Some(Fatal(message))
      }
      return None
    }
    if self.offset >= self.text.length() {
      if self.eof {
        self.finish_input()
        if self.pending.length() == 0 {
          if self.fatal is Some(message) {
            self.fatal = None
            return Some(Fatal(message))
          }
          return None
        }
      } else {
        return None
      }
    }
    if self.offset >= self.text.length() {
      continue
    }
    let ch = self.text.unsafe_get(self.offset).to_int().unsafe_to_char()
    self.offset += 1
    self.step_failed = false
    if ch == '\n' {
      self.line += 1
      self.col = 0
      self.pending_high_surrogate = false
    } else {
      self.count_unit_for_col(ch.to_int())
    }
    if self.seq && ch == '\u{001E}' {
      if self.mode is Values {
        if self.levels.length() > 0 ||
          (match self.lex_state {
            LexString | LexEscaped => true
            _ => false
          }) {
          self.error_at("Truncated value", self.current_path(), need_rs=false)
        } else if self.lex_state is LexBare {
          let message = match parse_json_bare_token(self.token.to_string()) {
            Ok(Number(_, _)) => "Potentially truncated top-level numeric value"
            _ => "Truncated value"
          }
          self.error_at(message, self.current_path(), need_rs=false)
        }
      } else {
        let truncated = self.stream_path.length() > 0 ||
          (match self.stream_next {
            Some(Number(_, _)) | Some(JTrue) | Some(JFalse) | Some(JNull) =>
              true
            _ => false
          })
        if truncated {
          self.error_at(
            "Truncated value",
            self.stream_path.copy(),
            need_rs=false,
          )
        } else if !(self.lex_state is LexSeekRecord) &&
          !(self.lex_state is LexSkipLine) {
          let in_string = match self.lex_state {
            LexString | LexEscaped => true
            _ => false
          }
          let raw = self.token.to_string()
          if raw.length() > 0 {
            let literal = if in_string {
              raw.exact_view(start=1).to_owned()
            } else {
              raw
            }
            self.token = StringBuilder()
            self.lex_state = LexNormal
            match parse_json_bare_token(literal) {
              Ok(value) => if !in_string { self.stream_value(value) }
              Err(err) =>
                self.error_at(
                  json_scalar_error_message(err),
                  self.stream_path.copy(),
                  need_rs=false,
                )
            }
          }
        }
      }
      self.reset_record()
      self.seq_skipping_error = false
      continue
    }
    match self.lex_state {
      LexSeekRecord => continue
      LexSkipLine => {
        if ch == '\n' {
          self.lex_state = LexNormal
        }
        continue
      }
      LexString => {
        self.token.write_char(ch)
        if ch == '\\' {
          self.lex_state = LexEscaped
        } else if ch == '"' {
          self.token_end = self.offset
          let raw = self.token.to_string()
          self.token = StringBuilder()
          self.lex_state = LexNormal
          match parse_json_string_token(raw) {
            Ok(value) => self.finish_scalar(Value::string(value))
            Err(err) =>
              if self.strict_parse {
                let pos = { line: self.line, column: self.col, }
                let parse_err = match err {
                  JsonScalarError::InvalidEscape =>
                    ParseError::InvalidEscape(pos)
                  JsonScalarError::InvalidUnicodeEscape =>
                    ParseError::InvalidUnicodeEscape(pos)
                  JsonScalarError::InvalidUnicodeEscapeCharacters =>
                    ParseError::InvalidUnicodeEscapeCharacters(pos)
                  JsonScalarError::InvalidSurrogateEscape =>
                    ParseError::InvalidSurrogateEscape(pos)
                  JsonScalarError::InvalidStringControl =>
                    ParseError::InvalidStringControl(pos)
                  JsonScalarError::InvalidStringLiteral(at_eof) =>
                    if at_eof {
                      InvalidStringLiteralAtEof(pos)
                    } else {
                      InvalidStringLiteral(pos)
                    }
                  JsonScalarError::InvalidNumericLiteral
                  | JsonScalarError::InvalidLiteral => InvalidStringLiteral(pos)
                  JsonScalarError::UnfinishedString =>
                    ParseError::UnfinishedString(pos)
                }
                self.fail_parse(parse_err)
              } else {
                self.error_at(json_scalar_error_message(err), self.error_path())
              }
          }
        }
        continue
      }
      LexEscaped => {
        self.token.write_char(ch)
        self.lex_state = LexString
        continue
      }
      LexBare =>
        if is_reader_delimiter(ch) {
          let pending_before = self.pending.length()
          self.finish_atom(false)
          let emitted_in_step = !self.step_failed &&
            self.pending.length() > pending_before
          if self.lex_state is LexNormal && self.fatal is None && !self.done {
            self.process_normal_char(ch)
          }
          if self.mode is Values {
            if self.fatal is Some(_) &&
              self.levels.length() == 0 &&
              (ch == ',' || ch == ']' || ch == '}' || ch == ':') &&
              self.pending.length() > 0 {
              match self.pending[self.pending.length() - 1].0 {
                Value(_) => ignore(self.pending.pop())
                _ => ()
              }
            }
          } else if self.step_failed && emitted_in_step {
            let last = self.pending.pop().unwrap()
            if self.pending.length() > pending_before {
              ignore(self.pending.pop())
              self.pending.push(last)
            }
          }
        } else {
          self.token.write_char(ch)
        }
      LexNormal => self.process_normal_char(ch)
    }
  }
  if self.pending_index < self.pending.length() {
    let item = self.pending[self.pending_index]
    self.pending_index += 1
    if self.pending_index >= self.pending.length() {
      self.pending = []
      self.pending_index = 0
    }
    self.last_line = item.1
    return Some(item.0)
  }
  None
}

///|
fn is_reader_delimiter(ch : Char) -> Bool {
  is_ascii_ws(ch) ||
  ch == '{' ||
  ch == '}' ||
  ch == '[' ||
  ch == ']' ||
  ch == ':' ||
  ch == ',' ||
  ch == '"'
}
