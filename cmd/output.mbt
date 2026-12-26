///|
fn write_output(
  raw : Bool,
  compact : Bool,
  v : @lib.Value,
  write : (String) -> Unit,
  seq~ : Bool = false,
) -> Unit {
  if raw && v is String(s) {
    write(s)
  } else {
    if seq {
      write("\u{001E}")
    }
    v.write_json_chunks(!compact, write)
  }
}
