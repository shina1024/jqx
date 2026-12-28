///|
fn repeat_ascii_char(ch : Char, count : Int32) -> String {
  let buf = StringBuilder()
  let n = if count > 0 { count } else { 0 }
  for _ in 0..<n {
    buf.write_char(ch)
  }
  buf.to_string()
}

///|
fn source_line_at(source : String, line : Int32) -> String? {
  if line < 1 {
    return None
  }
  let len = source.length()
  let mut current = 1
  let mut start = 0
  let mut i = 0
  while i <= len {
    if current == line {
      let mut end = i
      while end < len && source.unsafe_get(end) != '\n' {
        end += 1
      }
      let mut text_end = end
      if text_end > start && source.unsafe_get(text_end - 1) == '\r' {
        text_end -= 1
      }
      return Some(source.exact_view(start~, end=text_end).to_owned())
    }
    if i >= len {
      break
    }
    if source.unsafe_get(i) == '\n' {
      current += 1
      start = i + 1
    }
    i += 1
  }
  None
}

///|
fn error_format_utf8_byte_length(s : String) -> Int32 {
  let mut total = 0
  for ch in s {
    let code = ch.to_int()
    total += if code <= 0x7f {
      1
    } else if code <= 0x7ff {
      2
    } else if code <= 0xffff {
      3
    } else {
      4
    }
  }
  total
}

///|
fn rest_of_line_caret_length(line_text : String, column : Int32) -> Int32 {
  let start = if column > 1 { column - 1 } else { 0 }
  let len = error_format_utf8_byte_length(line_text)
  if len > start {
    len - start
  } else {
    1
  }
}

///|
fn render_compile_diagnostic_block(
  out : Array[String],
  message : String,
  line : Int32,
  column : Int32,
  caret_length : Int32,
  source : String,
  source_name? : String,
  source_line? : String,
) -> Unit {
  let location = match source_name {
    Some(name) => name
    None => "<top-level>"
  }
  out.push(
    "jqx: error: " +
    message +
    " at " +
    location +
    ", line " +
    line.to_string() +
    ", column " +
    column.to_string() +
    ":",
  )
  let line_text = match source_line {
    Some(text) => Some(text)
    None => source_line_at(source, line)
  }
  match line_text {
    Some(line_text) => {
      out.push("    " + line_text)
      let spaces = if column > 1 { column - 1 } else { 0 }
      out.push(
        "    " +
        repeat_ascii_char(' ', spaces) +
        repeat_ascii_char('^', caret_length),
      )
    }
    None => ()
  }
}

///|
fn render_compile_error(
  err : @lib.FilterError,
  source : String,
) -> Array[String] {
  let out = []
  let mut error_count = 0
  match err {
    InvalidChar({ line, column, }, _) => {
      error_count = 1
      render_compile_diagnostic_block(
        out, "syntax error, unexpected INVALID_CHARACTER", line, column, 1, source,
      )
    }
    InvalidEof({ line, column, }) => {
      error_count = 1
      let line_text = match source_line_at(source, line) {
        Some(text) => text
        None => ""
      }
      let caret_length = rest_of_line_caret_length(line_text, column)
      render_compile_diagnostic_block(
        out, "syntax error, unexpected end of file", line, column, caret_length,
        source,
      )
    }
    InvalidNumber({ line, column, }, text) => {
      error_count = 1
      render_compile_diagnostic_block(
        out,
        "Invalid number " + text,
        line,
        column,
        text.length(),
        source,
      )
    }
    Diagnostics(diagnostics) =>
      for diag in diagnostics {
        if diag.message.length() == 0 {
          continue
        }
        error_count += 1
        if diag.line > 0 {
          render_compile_diagnostic_block(
            out,
            diag.message,
            diag.line,
            diag.column,
            diag.caret_length,
            source,
            source_name?=diag.source_name,
            source_line?=diag.source_line,
          )
        } else if diag.message.has_prefix("error loading data file ") {
          out.push("jqx: " + diag.message)
          out.push("")
        } else if diag.message.has_prefix("jq: error: library should only") {
          out.push("jqx: error: " + diag.message)
        } else {
          out.push("jqx: error: " + diag.message)
          if !diag.message.has_prefix("Top-level program not given") {
            out.push("")
          }
        }
      }
  }
  if error_count == 0 {
    out.push("jqx: error: " + err.to_string())
    error_count = 1
  }
  let suffix = if error_count == 1 {
    " compile error"
  } else {
    " compile errors"
  }
  out.push("jqx: " + error_count.to_string() + suffix)
  out
}

///|
fn render_parse_error(message : String) -> String {
  "jqx: parse error: " + message
}

///|
fn runtime_origin_location(filename : @lib.Value, line : Int32) -> String {
  match filename {
    String(name) => " (at " + name + ":" + line.to_string() + ")"
    _ => " (at <unknown>)"
  }
}

///|
fn render_runtime_error(
  message : String,
  location : String,
  not_a_string~ : Bool = false,
) -> String {
  if not_a_string {
    "jqx: error" + location + " (not a string): " + message
  } else {
    "jqx: error" + location + ": " + message
  }
}
