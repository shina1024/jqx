///|
/// Source under test: `core/module_source_fs.mbt`, `core/parser_module.mbt`
fn filesystem_host() -> CompileHost {
  CompileHost::default().with_module_loader(filesystem_module_loader())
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
