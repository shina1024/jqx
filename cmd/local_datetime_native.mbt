///|
#borrow(out)
extern "c" fn cli_local_datetime_ffi(seconds : Double, out : Bytes) -> Int32 = "jqx_cli_local_datetime_ffi"

///|
fn cli_local_datetime_field(bytes : Bytes, index : Int32) -> Double {
  bytes.unsafe_read_uint64_le(index * 8).reinterpret_as_double()
}

///|
fn cli_local_datetime_zone_name(bytes : Bytes) -> String {
  let sb = StringBuilder()
  let mut i = 64
  while i < bytes.length() {
    let b = bytes[i].to_int()
    if b == 0 {
      break
    }
    if b >= 0x20 && b <= 0x7e {
      sb.write_char(b.unsafe_to_char())
    }
    i += 1
  }
  let name = sb.to_string()
  if name.length() == 0 {
    "GMT"
  } else {
    name
  }
}

///|
fn cli_local_datetime_internal(seconds : Double) -> @lib.LocalDateTime? {
  let out = Bytes::make(128, b'\x00')
  if cli_local_datetime_ffi(seconds, out) != 0 {
    return None
  }
  Some(
    @lib.LocalDateTime::new(
      year=cli_local_datetime_field(out, 0).to_int(),
      month=cli_local_datetime_field(out, 1).to_int(),
      day=cli_local_datetime_field(out, 2).to_int(),
      hour=cli_local_datetime_field(out, 3).to_int(),
      minute=cli_local_datetime_field(out, 4).to_int(),
      second=cli_local_datetime_field(out, 5),
      day_of_week=cli_local_datetime_field(out, 6).to_int(),
      day_of_year=cli_local_datetime_field(out, 7).to_int(),
      zone_name=cli_local_datetime_zone_name(out),
    ),
  )
}
