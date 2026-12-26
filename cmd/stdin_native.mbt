///|
#borrow(out)
extern "c" fn cli_stdin_read_ffi(out : Bytes, out_len : Int32) -> Int32 = "jqx_cli_stdin_read_ffi"

///|
fn utf8_is_continuation_byte(b : Int32) -> Bool {
  b >= 0x80 && b <= 0xBF
}

///|
fn utf8_decode_next_strict(bytes : Array[Int32], i : Int32) -> (Int32, Int32)? {
  guard i < bytes.length() else { return None }
  let b0 = bytes[i]
  if b0 <= 0x7F {
    return Some((b0, 1))
  }
  if b0 < 0xC2 || b0 > 0xF4 {
    return None
  }
  if b0 <= 0xDF {
    guard i + 1 < bytes.length() else { return None }
    let b1 = bytes[i + 1]
    guard utf8_is_continuation_byte(b1) else { return None }
    let code = ((b0 & 0x1F) << 6) | (b1 & 0x3F)
    return Some((code, 2))
  }
  if b0 <= 0xEF {
    guard i + 2 < bytes.length() else { return None }
    let b1 = bytes[i + 1]
    let b2 = bytes[i + 2]
    guard utf8_is_continuation_byte(b1) && utf8_is_continuation_byte(b2) else {
      return None
    }
    if b0 == 0xE0 && b1 < 0xA0 {
      return None
    }
    if b0 == 0xED && b1 > 0x9F {
      return None
    }
    let code = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F)
    return Some((code, 3))
  }
  guard i + 3 < bytes.length() else { return None }
  let b1 = bytes[i + 1]
  let b2 = bytes[i + 2]
  let b3 = bytes[i + 3]
  guard utf8_is_continuation_byte(b1) &&
    utf8_is_continuation_byte(b2) &&
    utf8_is_continuation_byte(b3) else {
    return None
  }
  if b0 == 0xF0 && b1 < 0x90 {
    return None
  }
  if b0 == 0xF4 && b1 > 0x8F {
    return None
  }
  let code = ((b0 & 0x07) << 18) |
    ((b1 & 0x3F) << 12) |
    ((b2 & 0x3F) << 6) |
    (b3 & 0x3F)
  Some((code, 4))
}

///|
fn utf8_expected_width(lead : Int32) -> Int32 {
  if lead <= 0x7F {
    1
  } else if lead >= 0xC2 && lead <= 0xDF {
    2
  } else if lead >= 0xE0 && lead <= 0xEF {
    3
  } else if lead >= 0xF0 && lead <= 0xF4 {
    4
  } else {
    0
  }
}

///|
fn stdin_utf8_tail_missing(bytes : Bytes, len : Int32) -> Int32 {
  if len <= 0 {
    return 0
  }
  let mut seq_start = len - 1
  while seq_start > 0 &&
        len - seq_start < 4 &&
        utf8_is_continuation_byte(bytes[seq_start].to_int()) {
    seq_start -= 1
  }
  let expected = utf8_expected_width(bytes[seq_start].to_int())
  let have = len - seq_start
  if expected > have {
    expected - have
  } else {
    0
  }
}

///|
fn read_stdin_chunk_internal() -> String? {
  let max_bytes = 65536
  let buf = Bytes::make(max_bytes + 4, b'\x00')
  let got = cli_stdin_read_ffi(buf, max_bytes)
  if got <= 0 {
    return None
  }
  let need = stdin_utf8_tail_missing(buf, got)
  if need == 0 {
    return Some(decode_cli_utf8_prefix(buf, got))
  }
  let ints = []
  for i in 0..<got {
    ints.push(buf[i].to_int())
  }
  let mut remaining = need
  while remaining > 0 {
    let extra = Bytes::make(remaining, b'\x00')
    let extra_got = cli_stdin_read_ffi(extra, remaining)
    if extra_got <= 0 {
      break
    }
    for i in 0..<extra_got {
      ints.push(extra[i].to_int())
    }
    remaining -= extra_got
  }
  Some(decode_cli_utf8_ints(ints))
}
