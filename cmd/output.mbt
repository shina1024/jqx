///|
fn cli_format_options(cfg : CliArgs) -> @lib.JsonFormatOptions {
  @lib.JsonFormatOptions::new(
    pretty=!cfg.compact,
    indent=cfg.indent,
    sort_keys=cfg.sort_keys,
    ascii_only=cfg.ascii_output,
    color=cfg.color_output && !cfg.monochrome_output,
    color_palette=cfg.color_palette,
  )
}

///|
fn cli_color_enabled(
  cfg : CliArgs,
  stdout_is_tty : Bool,
  no_color_set : Bool,
) -> Bool {
  if cfg.monochrome_output {
    false
  } else if cfg.color_output {
    true
  } else if no_color_set {
    false
  } else {
    stdout_is_tty
  }
}

///|
fn cli_debug_format_options(cfg : CliArgs) -> @lib.JsonFormatOptions {
  @lib.JsonFormatOptions::new(
    pretty=false,
    sort_keys=cfg.sort_keys,
    ascii_only=cfg.ascii_output,
    color=cfg.color_output && !cfg.monochrome_output,
    color_palette=cfg.color_palette,
  )
}

///|
priv enum CliEmitStyle {
  CliEmitJson
  CliEmitRaw
  CliEmitJoin
}

///|
priv struct CliFormat {
  json : @lib.JsonFormatOptions
  style : CliEmitStyle
  zero : Bool
  seq : Bool
  unbuffered : Bool
}

///|
fn CliFormat::from_args(cfg : CliArgs) -> CliFormat {
  {
    json: cli_format_options(cfg),
    style: if cfg.join_output {
      CliEmitJoin
    } else if cfg.raw {
      CliEmitRaw
    } else {
      CliEmitJson
    },
    zero: cfg.raw_zero,
    seq: cfg.seq,
    unbuffered: cfg.unbuffered,
  }
}

///|
fn is_jq_color_char(ch : Char) -> Bool {
  (ch >= '0' && ch <= '9') || ch == ';'
}

///|
fn parse_jq_colors(raw : String) -> (@lib.JsonColorPalette?, Bool) {
  if raw.length() == 0 {
    return (None, true)
  }
  let starts : Array[Int32] = []
  let ends : Array[Int32] = []
  let mut pos = 0
  let mut num_colors = 0
  while true {
    let start = pos
    starts.push(start)
    while pos < raw.length() &&
          is_jq_color_char(raw.unsafe_get(pos).to_int().unsafe_to_char()) {
      pos += 1
    }
    ends.push(pos)
    if pos == raw.length() || num_colors + 1 >= 8 {
      break
    }
    if raw.unsafe_get(pos).to_int().unsafe_to_char() != ':' {
      return (None, false)
    }
    pos += 1
    num_colors += 1
  }
  if starts[starts.length() - 1] != pos {
    num_colors += 1
  }
  let defaults = @lib.JsonColorPalette::default()
  let colors : Array[String] = [
    defaults.null_color,
    defaults.false_color,
    defaults.true_color,
    defaults.number_color,
    defaults.string_color,
    defaults.array_color,
    defaults.object_color,
    defaults.object_key_color,
  ]
  for i in 0..<num_colors {
    colors[i] = raw.exact_view(start=starts[i], end=ends[i]).to_owned()
  }
  (
    Some(
      @lib.JsonColorPalette::new(
        null_color=colors[0],
        false_color=colors[1],
        true_color=colors[2],
        number_color=colors[3],
        string_color=colors[4],
        array_color=colors[5],
        object_color=colors[6],
        object_key_color=colors[7],
      ),
    ),
    true,
  )
}

///|
fn jq_colors_from_env() -> (@lib.JsonColorPalette?, Bool) {
  match @env.get_env_var("JQ_COLORS") {
    Some(raw) => parse_jq_colors(raw)
    None => (None, true)
  }
}

///|
fn write_cli_output(
  format : CliFormat,
  v : @lib.Value,
  write : (String) -> Unit,
) -> Unit {
  if !(format.style is CliEmitJson) && v is String(s) {
    write(s)
  } else {
    if format.seq {
      write("\u{001E}")
    }
    v.write_json_chunks_with_options(format.json, write)
  }
}

///|
fn cli_output_separator(format : CliFormat) -> String {
  if format.zero {
    "\u0000"
  } else if format.style is CliEmitJoin {
    ""
  } else {
    "\n"
  }
}

///|
fn flush_cli_output_if_unbuffered(format : CliFormat) -> Unit {
  if format.unbuffered {
    cli_flush_stdout()
  }
}
