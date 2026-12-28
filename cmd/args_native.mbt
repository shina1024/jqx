///|
extern "c" fn c_windows_utf8_argc() -> Int32 = "jqx_windows_utf8_argc"

///|
extern "c" fn c_windows_utf8_arg_len(index : Int32) -> Int32 = "jqx_windows_utf8_arg_len"

///|
#borrow(out_ptr)
extern "c" fn c_windows_utf8_arg_copy(
  index : Int32,
  out_ptr : Bytes,
  out_len : Int32,
) -> Int32 = "jqx_windows_utf8_arg_copy"

///|
extern "c" fn c_isatty(fd : Int32) -> Int32 = "jqx_isatty"

///|
fn cli_stdin_is_tty() -> Bool {
  c_isatty(0) != 0
}

///|
fn cli_stdout_is_tty() -> Bool {
  c_isatty(1) != 0
}

///|
fn utf8_decode_bytes_lossy_prefix(bytes : Bytes, len : Int32) -> String {
  let ints = []
  for i in 0..<len {
    ints.push(bytes[i].to_int())
  }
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
fn read_cli_args_internal() -> Array[String] {
  let fallback = @env.args()
  let argc = c_windows_utf8_argc()
  if argc <= 0 {
    return fallback
  }
  let out = []
  for i in 0..<argc {
    let len = c_windows_utf8_arg_len(i)
    if len < 0 {
      return fallback
    }
    let buf = Bytes::make(len + 1, b'\x00')
    let copied = c_windows_utf8_arg_copy(i, buf, buf.length())
    if copied != len {
      return fallback
    }
    out.push(utf8_decode_bytes_lossy_prefix(buf, len))
  }
  if out.length() == 0 {
    fallback
  } else {
    out
  }
}
