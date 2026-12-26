///|
fn cli_format_options(cfg : CliArgs) -> @lib.JsonFormatOptions {
  @lib.JsonFormatOptions::new(
    pretty=!cfg.compact,
    indent=cfg.indent,
    sort_keys=cfg.sort_keys,
    ascii_only=cfg.ascii_output,
    color=cfg.color_output && !cfg.monochrome_output,
  )
}

///|
fn write_output_with_options(
  cfg : CliArgs,
  v : @lib.Value,
  write : (String) -> Unit,
) -> Unit {
  if cfg.raw && v is String(s) {
    write(s)
  } else {
    if cfg.seq {
      write("\u{001E}")
    }
    v.write_json_chunks_with_options(cli_format_options(cfg), write)
  }
}

///|
fn output_separator(cfg : CliArgs) -> String {
  if cfg.raw_zero {
    "\u0000"
  } else if cfg.join_output {
    ""
  } else {
    "\n"
  }
}

///|
fn flush_output_if_unbuffered(cfg : CliArgs) -> Unit {
  if cfg.unbuffered {
    cli_flush_stdout()
  }
}
