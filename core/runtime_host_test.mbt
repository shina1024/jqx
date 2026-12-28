///|
// Source under test: core/runtime_host.mbt

///|
test "runtime host supplies env, ENV, ARGS, and initial variables" {
  let env : Map[String, String] = { "PAGER": "less", "MODE": "test" }
  let host = RuntimeHost::default()
    .with_env(env)
    .with_initial_var("x", Value::string("bound"))
  let out = execute_with_host(
    compile_with_initial_vars("[$ENV.PAGER, env.MODE, $ARGS, $x]", ["x"]),
    Value::null(),
    host,
  ) catch {
    err => fail("execute_with_host failed: " + err.to_string())
  }
  @debug.assert_eq(out, [
    Value::array([
      Value::string("less"),
      Value::string("test"),
      Value::object_from_entries([
        ("positional", Value::array([])),
        ("named", Value::object(Map([]))),
      ]),
      Value::string("bound"),
    ]),
  ])
}

///|
test "runtime host keeps $ENV independent from initial variables" {
  let host = RuntimeHost::default()
    .with_env({ "PAGER": "less" })
    .with_initial_var("ENV", Value::string("shadow"))
  let out = execute_with_host(compile("$ENV.PAGER"), Value::null(), host) catch {
    err => fail("execute_with_host failed: " + err.to_string())
  }
  @debug.assert_eq(out, [Value::string("less")])
}

///|
test "runtime host supplies clock and local datetime" {
  let host = RuntimeHost::default()
    .with_now_millis(fn() { 1500UL })
    .with_local_datetime(fn(_seconds) {
      Some(
        LocalDateTime::new(
          year=2024,
          month=3,
          day=4,
          hour=5,
          minute=6,
          second=7.0,
          day_of_week=1,
          day_of_year=64,
        ),
      )
    })
  let out = execute_with_host(
    compile("[now, localtime]"),
    Value::number(0.0),
    host,
  ) catch {
    err => fail("execute_with_host failed: " + err.to_string())
  }
  @debug.assert_eq(out, [
    Value::array([
      Value::number(1.5),
      Value::array([
        Value::number(2024.0),
        Value::number(2.0),
        Value::number(4.0),
        Value::number(5.0),
        Value::number(6.0),
        Value::number(7.0),
        Value::number(1.0),
        Value::number(64.0),
      ]),
    ]),
  ])
}

///|
test "runtime host limits non-tail call depth" {
  let host = RuntimeHost::default().with_limits(
    max_call_depth=1,
    max_value_depth=10000,
  )
  guard (try
    execute_with_host(compile("def f: 1 + f; f"), Value::null(), host)
  catch {
    err => err.to_string() == "Function call depth exceeded"
  } noraise {
    _ => false
  }) else {
    fail("expected configured call depth error")
  }
}

///|
test "runtime host limits tail call steps" {
  let host = RuntimeHost::default().with_limits(
    max_call_depth=64,
    max_value_depth=10000,
    max_tail_call_steps=100,
  )
  guard (try
    execute_with_host(compile("def f: f; f"), Value::null(), host)
  catch {
    err => err.to_string() == "Function call depth exceeded"
  } noraise {
    _ => false
  }) else {
    fail("expected configured tail call step error")
  }
}

///|
test "runtime host limits value depth" {
  let host = RuntimeHost::default().with_limits(
    max_call_depth=64,
    max_value_depth=0,
  )
  guard (try
    execute_with_host(compile("[[1]] == [[1]]"), Value::null(), host)
  catch {
    err => err.to_string() == "Equality check too deep"
  } noraise {
    _ => false
  }) else {
    fail("expected configured value depth error")
  }
}

///|
test "runtime host exposes module origins and search list" {
  let host = RuntimeHost::default()
    .with_jq_origin("C:\\bin")
    .with_prog_origin("C:\\work\\filters")
    .with_search_list(["~/.jq", "$ORIGIN/../lib/jq"])
  let out = execute_with_host(
    compile("[get_jq_origin, get_prog_origin, get_search_list]"),
    Value::null(),
    host,
  ) catch {
    err => fail("execute_with_host failed: " + err.to_string())
  }
  @debug.assert_eq(out, [
    Value::array([
      Value::string("C:\\bin"),
      Value::string("C:\\work\\filters"),
      Value::array([Value::string("~/.jq"), Value::string("$ORIGIN/../lib/jq")]),
    ]),
  ])
}

///|
test "runtime host writes stderr chunks" {
  let chunks = []
  let host = RuntimeHost::default().with_stderr(fn(chunk) { chunks.push(chunk) })
  let out = execute_with_host(compile("\"hi\" | stderr"), Value::null(), host) catch {
    err => fail("execute_with_host failed: " + err.to_string())
  }
  @debug.assert_eq(out, [Value::string("hi")])
  @debug.assert_eq(chunks, ["hi"])
}

///|
test "runtime host applies debug format options" {
  let chunks = []
  let host = RuntimeHost::default()
    .with_stderr(fn(chunk) { chunks.push(chunk) })
    .with_debug_format(
      @core.JsonFormatOptions::new(
        pretty=false,
        sort_keys=true,
        ascii_only=true,
      ),
    )
  let out = execute_with_host(
    compile("{b:1,a:\"é\"}|debug"),
    Value::null(),
    host,
  ) catch {
    err => fail("execute_with_host failed: " + err.to_string())
  }
  @debug.assert_eq(out.length(), 1)
  @debug.assert_eq(chunks, ["[\"DEBUG:\",{\"a\":\"\\u00e9\",\"b\":1}]\n"])
}
