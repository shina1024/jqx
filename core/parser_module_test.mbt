///|
// Source under test: core/parser_module.mbt, core/parser.mbt

///|
using @core {
  type CompileHost,
  type ModuleSource,
  clear_module_search_paths,
  compile_with_host,
  filesystem_module_loader,
  set_module_search_paths,
}

///|
test "compile_with_host resolves modules through the injected loader" {
  let requests : Array[(String, Array[String])] = []
  let loader = fn(name : String, dirs : Array[String]) -> ModuleSource? {
    requests.push((name, dirs.copy()))
    if name == "mem" {
      Some(ModuleSource::new(source="def answer: 42;"))
    } else {
      None
    }
  }
  let host = CompileHost::default().with_module_loader(loader)
  let filter = compile_with_host("import \"mem\" as m; m::answer", host)
  @debug.assert_eq(must_execute(filter, must_parse("null")), [
    Value::number(42.0),
  ])
  @debug.assert_eq(requests.length() > 0, true)
  @debug.assert_eq(requests[0].0, "mem")
}

///|
test "compile_without_host_does_not_read_the_filesystem" {
  clear_module_sources()
  clear_module_search_paths()
  set_module_search_paths(["third_party/jq-tests/tests/modules"])
  let filter = compile("import \"a\" as foo; foo::a")
  let message = try {
    ignore(execute(filter, must_parse("null")))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(message.contains("module not found: a"), true)
  clear_module_search_paths()
  clear_module_sources()
}

///|
test "filesystem module loader ignores missing modules" {
  let loader = filesystem_module_loader()
  let resolved = loader("definitely_missing_module_for_jqx_test", [])
  @debug.assert_eq(resolved is None, true)
}
