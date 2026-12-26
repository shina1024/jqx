///|
#borrow(out)
extern "c" fn cli_getcwd_ffi(out : Bytes, out_len : Int32) -> Int32 = "jqx_cli_getcwd_ffi"

///|
fn cli_cwd_internal() -> String {
  let buf = Bytes::make(4096, b'\x00')
  let len = cli_getcwd_ffi(buf, buf.length())
  if len <= 0 {
    "."
  } else {
    decode_cli_utf8_prefix(buf, len)
  }
}
