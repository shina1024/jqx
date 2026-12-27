///|
// Source under test: core/json_reader.mbt

///|
test "json reader compacts large consumed prefixes" {
  let reader = JsonReader::new(mode=Values)
  let input = StringBuilder()
  input.write_char('"')
  for _ in 0..<40000 {
    input.write_char('a')
  }
  input.write_char('"')
  input.write_char('\n')
  input.write_char('2')
  input.write_char('\n')
  reader.feed(input.to_string())
  match reader.next() {
    Some(Value(String(value))) => @debug.assert_eq(value.length(), 40000)
    _ => fail("expected large string value")
  }
  @debug.assert_eq(reader.last_line(), 1)
  reader.maybe_compact()
  @debug.assert_eq(reader.text.length(), 3)
  match reader.next() {
    Some(Value(Number(number, _))) => @debug.assert_eq(number, 2.0)
    _ => fail("expected trailing number after compaction")
  }
  @debug.assert_eq(reader.last_line(), 2)
}

///|
test "json reader only strips BOM at stream start" {
  let reader = JsonReader::new(mode=Values)
  reader.feed("\u{FEFF}1\n")
  match reader.next() {
    Some(Value(Number(number, _))) => @debug.assert_eq(number, 1.0)
    _ => fail("expected value after leading BOM")
  }
  match reader.next() {
    None => ()
    _ => fail("expected end of current chunk")
  }
  reader.feed("\u{FEFF}2\n")
  reader.finish()
  match reader.next() {
    Some(Fatal(_)) => ()
    _ => fail("expected mid-stream BOM to be rejected")
  }
}

///|
test "json reader accepts values split across chunks" {
  let reader = JsonReader::new(mode=Values)
  reader.feed("{\"a\":")
  match reader.next() {
    None => ()
    _ => fail("expected incomplete object to need more input")
  }
  reader.feed("1}\n")
  match reader.next() {
    Some(Value(Object(object))) =>
      match object.get("a") {
        Some(Number(number, _)) => @debug.assert_eq(number, 1.0)
        _ => fail("expected object field a")
      }
    _ => fail("expected object after completing chunk")
  }
}

///|
test "json reader feed drops fully consumed text and keeps line numbers" {
  let reader = JsonReader::new(mode=Values)
  for i in 0..<1000 {
    reader.feed("1\n")
    match reader.next() {
      Some(Value(Number(number, _))) => @debug.assert_eq(number, 1.0)
      _ => fail("expected number")
    }
    @debug.assert_eq(reader.last_line(), i + 1)
    @debug.assert_eq(reader.text.length(), 2)
  }
  match reader.next() {
    None => ()
    _ => fail("expected end of current chunk")
  }
}
