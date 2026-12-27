///|
pub impl Show for Value with fn output(self, logger) {
  logger.write_string(@debug.to_string(self))
}

///|
fn format_finite_number_without_repr(n : Double) -> String {
  let mut raw = n.to_string()
  if raw.contains("e") || raw.contains("E") {
    match decimal_expand_positive_exponent(raw) {
      Some(expanded) => raw = expanded
      None => return raw
    }
  } else if raw.contains(".") {
    return raw
  }
  let negative = raw.has_prefix("-")
  let digits = if negative {
    raw.exact_view(start=1, end=raw.length()).to_owned()
  } else {
    raw
  }
  if digits.length() <= 16 {
    return raw
  }
  if digits.unsafe_get(0).to_int().unsafe_to_char() != '1' {
    return raw
  }
  for i in 1..<digits.length() {
    if digits.unsafe_get(i).to_int().unsafe_to_char() != '0' {
      return raw
    }
  }
  let sign = if negative { "-" } else { "" }
  sign + "1e+" + (digits.length() - 1).to_string()
}

///|
pub struct JsonColorPalette {
  null_color : String
  false_color : String
  true_color : String
  number_color : String
  string_color : String
  array_color : String
  object_color : String
  object_key_color : String
}

///|
pub fn JsonColorPalette::default() -> JsonColorPalette {
  {
    null_color: "0;90",
    false_color: "0;39",
    true_color: "0;39",
    number_color: "0;39",
    string_color: "0;32",
    array_color: "1;39",
    object_color: "1;39",
    object_key_color: "1;34",
  }
}

///|
pub fn JsonColorPalette::new(
  null_color~ : String = "0;90",
  false_color~ : String = "0;39",
  true_color~ : String = "0;39",
  number_color~ : String = "0;39",
  string_color~ : String = "0;32",
  array_color~ : String = "1;39",
  object_color~ : String = "1;39",
  object_key_color~ : String = "1;34",
) -> JsonColorPalette {
  {
    null_color,
    false_color,
    true_color,
    number_color,
    string_color,
    array_color,
    object_color,
    object_key_color,
  }
}

///|
pub struct JsonFormatOptions {
  pretty : Bool
  indent : Int32 // -1 = tab, 0..7 = spaces per level
  sort_keys : Bool
  ascii_only : Bool
  color : Bool
  color_palette : JsonColorPalette?
}

///|
pub fn JsonFormatOptions::new(
  pretty~ : Bool = true,
  indent~ : Int32 = 2,
  sort_keys~ : Bool = false,
  ascii_only~ : Bool = false,
  color~ : Bool = false,
  color_palette~ : JsonColorPalette? = None,
) -> JsonFormatOptions {
  { pretty, indent, sort_keys, ascii_only, color, color_palette, }
}

///|
priv enum JsonFormatFrame {
  WriteJsonValue(Value, Int32)
  WriteJsonText(String)
  WritePunct(String, String)
  WriteStringToken(String, String)
  WriteIndent(Int32)
}

///|
pub fn Value::write_json_chunks(
  self : Value,
  pretty : Bool,
  write : (String) -> Unit,
) -> Unit {
  self.write_json_chunks_with_options(JsonFormatOptions::new(pretty~), write)
}

///|
pub fn Value::write_json_chunks_with_options(
  self : Value,
  options : JsonFormatOptions,
  write : (String) -> Unit,
) -> Unit {
  // jq 1.8.2 uses MAX_PRINT_DEPTH=10000 in src/jv_print.c and emits
  // "<skipped: too deep>" once printing recurses past that depth.
  let max_depth = MAX_PRINT_DEPTH
  let pretty = options.pretty
  let color = options.color
  let palette = match options.color_palette {
    Some(palette) => palette
    None => JsonColorPalette::default()
  }
  fn write_colored(text : String, code : String) {
    if color {
      write("\u{001B}[")
      write(code)
      write("m")
      write(text)
      write("\u{001B}[0m")
    } else {
      write(text)
    }
  }

  fn write_nan() {
    if color {
      write("\u{001B}[")
      write(palette.number_color)
      write("m")
      write_colored("null", palette.null_color)
      write("\u{001B}[0m")
    } else {
      write("null")
    }
  }

  fn write_indent(depth : Int32) {
    write("\n")
    if options.indent < 0 {
      for _ in 0..<depth {
        write("\t")
      }
    } else if options.indent > 0 {
      let spaces = "                                                                "
      let mut remaining = depth * options.indent
      while remaining >= spaces.length() {
        write(spaces)
        remaining -= spaces.length()
      }
      if remaining > 0 {
        write(spaces.exact_view(end=remaining).to_owned())
      }
    }
  }

  fn escape_string(s : String) -> String {
    let buf = StringBuilder()
    buf.write_char('"')
    for ch in s {
      match ch {
        '"' => buf.write_string("\\\"")
        '\\' => buf.write_string("\\\\")
        '\b' => buf.write_string("\\b")
        '\u{0C}' => buf.write_string("\\f")
        '\n' => buf.write_string("\\n")
        '\r' => buf.write_string("\\r")
        '\t' => buf.write_string("\\t")
        _ =>
          if ch.to_int() < 32 ||
            ch.to_int() == 0x7F ||
            (options.ascii_only && ch.to_int() > 0x7F) {
            fn hex(d : Int32) -> Char {
              if d < 10 {
                (d + '0'.to_int()).unsafe_to_char()
              } else {
                (d - 10 + 'a'.to_int()).unsafe_to_char()
              }
            }
            fn write_u16(out : StringBuilder, code : Int32) {
              out.write_string("\\u")
              out.write_char(hex((code >> 12) & 0xF))
              out.write_char(hex((code >> 8) & 0xF))
              out.write_char(hex((code >> 4) & 0xF))
              out.write_char(hex(code & 0xF))
            }
            let code = ch.to_int()
            if code > 0xFFFF {
              let value = code - 0x10000
              write_u16(buf, 0xD800 + (value >> 10))
              write_u16(buf, 0xDC00 + (value & 0x3FF))
            } else {
              write_u16(buf, code)
            }
          } else {
            buf.write_char(ch)
          }
      }
    }
    buf.write_char('"')
    buf.to_string()
  }

  let pending = [WriteJsonValue(self, 0)]
  while pending.length() > 0 {
    match pending.pop().unwrap() {
      WriteJsonText(text) => write(text)
      WritePunct(text, code) => write_colored(text, code)
      WriteStringToken(text, code) => write_colored(escape_string(text), code)
      WriteIndent(depth) => write_indent(depth)
      WriteJsonValue(j, depth) => {
        if depth > max_depth {
          write("<skipped: too deep>")
          continue
        }
        match j {
          JNull => write_colored("null", palette.null_color)
          JTrue => write_colored("true", palette.true_color)
          JFalse => write_colored("false", palette.false_color)
          Number(n, repr) =>
            match repr {
              Some(s) =>
                match decimal_canonical_repr(s) {
                  Some(canonical) =>
                    write_colored(canonical, palette.number_color)
                  None => write_colored(s, palette.number_color)
                }
              None =>
                if n != n {
                  write_nan()
                } else if n == @double.infinity {
                  write_colored("1.7976931348623157e+308", palette.number_color)
                } else if n == @double.neg_infinity {
                  write_colored(
                    "-1.7976931348623157e+308",
                    palette.number_color,
                  )
                } else {
                  write_colored(
                    format_finite_number_without_repr(n),
                    palette.number_color,
                  )
                }
            }
          String(s) => write_colored(escape_string(s), palette.string_color)
          Array(values) => {
            if values.length() == 0 {
              write_colored("[]", palette.array_color)
              continue
            }
            write_colored("[", palette.array_color)
            pending.push(WritePunct("]", palette.array_color))
            if pretty {
              pending.push(WriteIndent(depth))
            }
            let mut i = values.length() - 1
            while i >= 0 {
              pending.push(WriteJsonValue(values[i], depth + 1))
              if pretty {
                pending.push(WriteIndent(depth + 1))
              }
              if i > 0 {
                pending.push(WritePunct(",", palette.array_color))
              }
              i -= 1
            }
          }
          Object(object) => {
            let entries = if options.sort_keys {
              let sorted = []
              for key in object_keys_lex_sorted(object) {
                match object.get(key) {
                  Some(value) => sorted.push((key, value))
                  None => ()
                }
              }
              sorted
            } else {
              object_entries_in_order(object)
            }
            if entries.length() == 0 {
              write_colored("{}", palette.object_color)
              continue
            }
            write_colored("{", palette.object_color)
            pending.push(WritePunct("}", palette.object_color))
            if pretty {
              pending.push(WriteIndent(depth))
            }
            let mut i = entries.length() - 1
            while i >= 0 {
              let entry = entries[i]
              pending.push(WriteJsonValue(entry.1, depth + 1))
              if pretty {
                pending.push(WriteJsonText(" "))
              }
              pending.push(WritePunct(":", palette.object_color))
              pending.push(WriteStringToken(entry.0, palette.object_key_color))
              if pretty {
                pending.push(WriteIndent(depth + 1))
              }
              if i > 0 {
                pending.push(WritePunct(",", palette.object_color))
              }
              i -= 1
            }
          }
        }
      }
    }
  }
}

///|
fn Value::to_json_string_with_layout(self : Value, pretty : Bool) -> String {
  let buf = StringBuilder()
  self.write_json_chunks(pretty, fn(chunk) { buf.write_string(chunk) })
  buf.to_string()
}

///|
pub fn Value::to_json_string_with_options(
  self : Value,
  options : JsonFormatOptions,
) -> String {
  let buf = StringBuilder()
  self.write_json_chunks_with_options(options, fn(chunk) {
    buf.write_string(chunk)
  })
  buf.to_string()
}

///|
/// Encode Value as a compact JSON string (jq-style output).
pub fn Value::to_json_string(self : Value) -> String {
  self.to_json_string_with_layout(false)
}

///|
/// Encode Value as an indented JSON string (jq-style output).
pub fn Value::to_json_string_pretty(self : Value) -> String {
  self.to_json_string_with_layout(true)
}
