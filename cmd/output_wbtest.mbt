///|
// Source under test: cmd/output.mbt

///|
test "format output raw" {
  let v = @lib.Value::string("hi")
  @debug.assert_eq(format_output(true, false, v), "hi")
  @debug.assert_eq(format_output(false, false, v), "\"hi\"")
}

///|
test "parse jq colors handles default, partial, and empty fields" {
  match parse_jq_colors("") {
    (None, true) => ()
    _ => fail("expected default palette for empty JQ_COLORS")
  }
  match parse_jq_colors("0;31") {
    (Some(palette), true) => {
      @debug.assert_eq(palette.null_color, "0;31")
      @debug.assert_eq(palette.false_color, "0;39")
      @debug.assert_eq(palette.object_key_color, "1;34")
    }
    _ => fail("expected partial palette")
  }
  match parse_jq_colors("0;31::1;32") {
    (Some(palette), true) => {
      @debug.assert_eq(palette.null_color, "0;31")
      @debug.assert_eq(palette.false_color, "")
      @debug.assert_eq(palette.true_color, "1;32")
      @debug.assert_eq(palette.number_color, "0;39")
    }
    _ => fail("expected empty middle color field")
  }
}

///|
test "parse jq colors matches jq field limit and trailing rules" {
  match parse_jq_colors("0;31:") {
    (Some(palette), true) => @debug.assert_eq(palette.false_color, "0;39")
    _ => fail("expected trailing empty field to be ignored")
  }
  match parse_jq_colors("1:2:3:4:5:6:7:") {
    (Some(palette), true) => {
      @debug.assert_eq(palette.object_color, "7")
      @debug.assert_eq(palette.object_key_color, "1;34")
    }
    _ => fail("expected eighth empty field to be ignored")
  }
  match parse_jq_colors("1:2:3:4:5:6:7:x") {
    (Some(palette), true) => {
      @debug.assert_eq(palette.object_color, "7")
      @debug.assert_eq(palette.object_key_color, "1;34")
    }
    _ => fail("expected invalid eighth field to be ignored")
  }
  match parse_jq_colors("1:2:3:4:5:6:7:8:x") {
    (Some(palette), true) => {
      @debug.assert_eq(palette.object_color, "7")
      @debug.assert_eq(palette.object_key_color, "8")
    }
    _ => fail("expected ninth field to be ignored")
  }
  match parse_jq_colors("x") {
    (None, false) => ()
    _ => fail("expected invalid first field")
  }
  match parse_jq_colors("1:x") {
    (None, false) => ()
    _ => fail("expected invalid second field")
  }
}

///|
test "cli format options pass color palette" {
  let palette = @lib.JsonColorPalette::new(null_color="9")
  let options = cli_format_options({
    ..CliArgs::default(),
    color_output: true,
    color_palette: Some(palette),
  })
  @debug.assert_eq(options.color, true)
  match options.color_palette {
    Some(palette) => @debug.assert_eq(palette.null_color, "9")
    None => fail("expected color palette to be passed through")
  }
}

///|
test "cli color selection honors explicit flags, NO_COLOR, and tty" {
  let base = CliArgs::default()
  @debug.assert_eq(cli_color_enabled(base, false, false), false)
  @debug.assert_eq(cli_color_enabled(base, true, false), true)
  @debug.assert_eq(cli_color_enabled(base, true, true), false)
  let forced = { ..CliArgs::default(), color_output: true, }
  @debug.assert_eq(cli_color_enabled(forced, false, true), true)
  let monochrome = {
    ..CliArgs::default(),
    color_output: true,
    monochrome_output: true,
  }
  @debug.assert_eq(cli_color_enabled(monochrome, true, false), false)
}
