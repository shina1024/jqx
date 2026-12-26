///|
#borrow(path)
extern "c" fn cli_file_size_ffi(path : Bytes, path_len : Int32) -> Int32 = "jqx_cli_file_size_ffi"

///|
#borrow(path, out)
extern "c" fn cli_file_read_ffi(
  path : Bytes,
  path_len : Int32,
  out : Bytes,
  out_len : Int32,
) -> Int32 = "jqx_cli_file_read_ffi"

///|
extern "c" fn cli_set_binary_mode_ffi() -> Int32 = "jqx_cli_set_binary_mode_ffi"

///|
extern "c" fn cli_flush_stdout_ffi() -> Int32 = "jqx_cli_flush_stdout_ffi"

///|
fn cli_path_bytes(path : String) -> Bytes {
  let buf = Buffer(capacity=path.length() * 4)
  buf.write_string_utf8(path)
  buf.to_bytes()
}

///|
fn decode_cli_utf8_ints(ints : Array[Int32]) -> String {
  let buf = StringBuilder()
  let mut i = 0
  while i < ints.length() {
    match utf8_decode_next_strict(ints, i) {
      Some((code, width)) => {
        buf.write_char(code.unsafe_to_char())
        i += width
      }
      None => {
        buf.write_char('\u{fffd}')
        i += 1
      }
    }
  }
  buf.to_string()
}

///|
fn decode_cli_utf8_prefix(bytes : Bytes, len : Int32) -> String {
  let ints = []
  for i in 0..<len {
    ints.push(bytes[i].to_int())
  }
  decode_cli_utf8_ints(ints)
}

///|
fn decode_cli_utf8(bytes : Bytes) -> String {
  decode_cli_utf8_prefix(bytes, bytes.length())
}

///|
fn read_cli_file_internal(path : String) -> String? {
  let path_bytes = cli_path_bytes(path)
  let size = cli_file_size_ffi(path_bytes, path_bytes.length())
  if size < 0 {
    return None
  }
  let out = Bytes::make(size, b'\x00')
  let read_len = cli_file_read_ffi(path_bytes, path_bytes.length(), out, size)
  if read_len != size {
    return None
  }
  Some(decode_cli_utf8(out))
}

///|
fn cli_set_binary_mode_internal() -> Unit {
  ignore(cli_set_binary_mode_ffi())
}

///|
fn cli_flush_stdout_internal() -> Unit {
  ignore(cli_flush_stdout_ffi())
}
