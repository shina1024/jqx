///|
/// Source under test: `core/module_source_fs.mbt`, `core/parser_module.mbt`
using @core {filesystem_data_loader}

///|
fn filesystem_host() -> CompileHost {
  CompileHost::default()
  .with_module_loader(filesystem_module_loader())
  .with_data_loader(filesystem_data_loader())
}

///|
test "execute import/include filesystem module resolution" {
  clear_module_sources()
  clear_module_search_paths()
  set_module_search_paths(["third_party/jq-tests/tests/modules"])

  @debug.assert_eq(
    must_execute(
      compile_with_host("import \"a\" as foo; foo::a", filesystem_host()),
      must_parse("null"),
    ),
    [Value::string("a")],
  )
  @debug.assert_eq(
    must_execute(
      compile_with_host(
        "import \"b\" as bar; [bar::a, bar::b]",
        filesystem_host(),
      ),
      must_parse("null"),
    ),
    [Value::array([Value::string("b"), Value::string("c")])],
  )
  @debug.assert_eq(
    must_execute(
      compile_with_host("include \"shadow1\"; e", filesystem_host()),
      must_parse("null"),
    ),
    [Value::number(2.0)],
  )

  clear_module_search_paths()
  clear_module_sources()
}

///|
test "execute import/include filesystem module resolution preserves non-BMP codepoints" {
  clear_module_sources()
  clear_module_search_paths()
  set_module_search_paths(["core/testdata/native_modules"])

  let expected = must_parse("\"\\ud83d\\ude00\"")
  @debug.assert_eq(
    must_execute(
      compile_with_host("import \"emoji\" as e; e::v", filesystem_host()),
      must_parse("null"),
    ),
    [expected],
  )
  @debug.assert_eq(
    must_execute(
      compile_with_host("include \"emoji\"; v", filesystem_host()),
      must_parse("null"),
    ),
    [expected],
  )

  clear_module_search_paths()
  clear_module_sources()
}

///|
test "execute filesystem data imports includes and modulemeta" {
  clear_module_sources()
  clear_module_search_paths()
  set_module_search_paths(["third_party/jq-tests/tests/modules"])
  let host = filesystem_host()
  @debug.assert_eq(
    must_execute(
      compile_with_host(
        "import \"data\" as $e; import \"data\" as $d; [$d[].this,$e[].that,$d::d[].this,$e::e[].that]|join(\";\")",
        host,
      ),
      must_parse("null"),
    ),
    [Value::string("is a test;is too;is a test;is too")],
  )
  @debug.assert_eq(
    must_execute(
      compile_with_host("include \"c\"; [a, c]", host),
      must_parse("null"),
    ),
    [must_parse("[0,\"acmehbah\"]")],
  )
  @debug.assert_eq(
    must_execute(
      compile_with_host(
        "import \"shadow1\" as f; import \"shadow2\" as f; import \"shadow1\" as e; [e::e, f::e]",
        host,
      ),
      must_parse("null"),
    ),
    [must_parse("[2,3]")],
  )
  let meta_host = RuntimeHost::default()
    .with_module_loader(filesystem_module_loader())
    .with_search_list(["third_party/jq-tests/tests/modules"])
  let meta_filter = compile_with_host("modulemeta", CompileHost::default())
  @debug.assert_eq(
    execute_with_host(meta_filter, must_parse("\"c\""), meta_host),
    [
      must_parse(
        "{\"whatever\":null,\"deps\":[{\"as\":\"foo\",\"is_data\":false,\"relpath\":\"a\"},{\"search\":\"./\",\"as\":\"d\",\"is_data\":false,\"relpath\":\"d\"},{\"search\":\"./\",\"as\":\"d2\",\"is_data\":false,\"relpath\":\"d\"},{\"search\":\"./../lib/jq\",\"as\":\"e\",\"is_data\":false,\"relpath\":\"e\"},{\"search\":\"./../lib/jq\",\"as\":\"f\",\"is_data\":false,\"relpath\":\"f\"},{\"as\":\"d\",\"is_data\":true,\"relpath\":\"data\"}],\"defs\":[\"a/0\",\"c/0\"]}",
      ),
    ],
  )
  clear_module_search_paths()
  clear_module_sources()
}

///|
test "execute filesystem module resolution matches jq path validation" {
  clear_module_sources()
  clear_module_search_paths()
  set_module_search_paths(["third_party/jq-tests/tests/modules"])
  let host = filesystem_host()
  let cases = [
    ("import \"a.jq\" as foo; foo::a", "module not found: a.jq"),
    ("import \"data.json\" as $d; $d", "module not found: data.json"),
    (
      "import \"../a\" as foo; 1", "Relative paths to modules may not traverse to parent directories (../a)",
    ),
    (
      "import \"b/b\" as foo; 1", "module names must not have equal consecutive components: b/b",
    ),
  ]
  for case in cases {
    let message = try {
      ignore(compile_with_host(case.0, host))
      ""
    } catch {
      err => err.to_string()
    }
    @debug.assert_eq(message, case.1)
  }
  let cycle_message = try {
    ignore(compile_with_host("import \"cycle_self\" as s; s::f", host))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(cycle_message.has_prefix("circular import of "), true)
  @debug.assert_eq(cycle_message.has_suffix("cycle_self.jq"), true)
  clear_module_search_paths()
  clear_module_sources()
}
