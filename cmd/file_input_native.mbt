///|
#borrow(path)
extern "c" fn cli_file_size_ffi(
  path : Bytes,
  path_len : Int32,
  load_file : Int32,
) -> Int32 = "jqx_cli_file_size_ffi"

///|
#borrow(path, out)
extern "c" fn cli_file_read_ffi(
  path : Bytes,
  path_len : Int32,
  out : Bytes,
  out_len : Int32,
) -> Int32 = "jqx_cli_file_read_ffi"

///|
extern "c" fn cli_file_error_len_ffi() -> Int32 = "jqx_cli_file_error_len_ffi"

///|
#borrow(out)
extern "c" fn cli_file_error_copy_ffi(out : Bytes, out_len : Int32) -> Int32 = "jqx_cli_file_error_copy_ffi"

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
fn cli_file_last_error() -> String {
  let len = cli_file_error_len_ffi()
  if len <= 0 {
    return "Unknown error"
  }
  let out = Bytes::make(len, b'\x00')
  let copied = cli_file_error_copy_ffi(out, len)
  if copied <= 0 {
    return "Unknown error"
  }
  decode_cli_utf8_prefix(out, copied)
}

///|
fn read_cli_file_internal(
  path : String,
  load_file~ : Bool = false,
) -> Result[String, String] {
  let path_bytes = cli_path_bytes(path)
  let size = cli_file_size_ffi(
    path_bytes,
    path_bytes.length(),
    if load_file {
      1
    } else {
      0
    },
  )
  if size < 0 {
    return Err(cli_file_last_error())
  }
  let out = Bytes::make(size, b'\x00')
  let read_len = cli_file_read_ffi(path_bytes, path_bytes.length(), out, size)
  if read_len < 0 || read_len > size {
    return Err(cli_file_last_error())
  }
  Ok(decode_cli_utf8_prefix(out, read_len))
}

///|
fn cli_set_binary_mode_internal() -> Unit {
  ignore(cli_set_binary_mode_ffi())
}

///|
fn cli_flush_stdout_internal() -> Unit {
  ignore(cli_flush_stdout_ffi())
}
