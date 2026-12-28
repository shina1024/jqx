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
test "compile_with_host loads implicit home module" {
  let loader = fn(name : String, dirs : Array[String]) -> ModuleSource? {
    if name == "" && dirs.length() == 1 && dirs[0] == "/home/me" {
      Some(ModuleSource::new(source="def fg: \"home\";", path="/home/me/.jq"))
    } else {
      None
    }
  }
  let host = CompileHost::default()
    .with_module_loader(loader)
    .with_home_dir("/home/me")
  @debug.assert_eq(
    must_execute(compile_with_host("fg", host), must_parse("null")),
    [Value::string("home")],
  )
  @debug.assert_eq(
    must_execute(
      compile_with_host("def fg: \"main\"; fg", host),
      must_parse("null"),
    ),
    [Value::string("main")],
  )
}

///|
test "compile_with_host reports module source paths and rejects main expressions" {
  let loader = fn(name : String, _dirs : Array[String]) -> ModuleSource? {
    match name {
      "bad_syntax" =>
        Some(ModuleSource::new(source="wat;", path="/mods/bad_syntax.jq"))
      "main_expr" =>
        Some(ModuleSource::new(source="1", path="/mods/main_expr.jq"))
      _ => None
    }
  }
  let host = CompileHost::default().with_module_loader(loader)
  let syntax_error = try {
    ignore(compile_with_host("import \"bad_syntax\" as m; 1", host))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(
    syntax_error, "syntax error, unexpected ';', expecting end of file at /mods/bad_syntax.jq, line 1, column 4:",
  )
  let main_error = try {
    ignore(compile_with_host("import \"main_expr\" as m; 1", host))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(
    main_error, "jq: error: library should only have function definitions, not a main expression",
  )
}

///|
test "compile_without_host_does_not_read_the_filesystem" {
  clear_module_sources()
  clear_module_search_paths()
  set_module_search_paths(["third_party/jq-tests/tests/modules"])
  let message = try {
    ignore(compile("import \"a\" as foo; foo::a"))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(message, "module not found: a")
  clear_module_search_paths()
  clear_module_sources()
}

///|
test "filesystem module loader ignores missing modules" {
  let loader = filesystem_module_loader()
  let resolved = loader("definitely_missing_module_for_jqx_test", [])
  @debug.assert_eq(resolved is None, true)
}

///|
test "compile_with_host imports data modules and qualified bindings" {
  let data_source = "{\"a\":1}\n{\"a\":2}\n"
  let loader = fn(name : String, _dirs : Array[String]) -> ModuleSource? {
    match name {
      "data" => Some(ModuleSource::new(source=data_source))
      "bad" => Some(ModuleSource::new(source="{bad"))
      _ => None
    }
  }
  let host = CompileHost::default().with_data_loader(loader)
  @debug.assert_eq(
    must_execute(
      compile_with_host("import \"data\" as $d; [$d, $d::d]", host),
      must_parse("null"),
    ),
    [must_parse("[[{\"a\":1},{\"a\":2}],[{\"a\":1},{\"a\":2}]]")],
  )
  @debug.assert_eq(
    must_execute(
      compile_with_host("import \"data\" as $d {raw:true}; $d", host),
      must_parse("null"),
    ),
    [Value::string(data_source)],
  )
  @debug.assert_eq(
    must_execute(
      compile_with_host(
        "import \"data\" as $a; import \"data\" as $b; def f: {$a, $b}; f", host,
      ),
      must_parse("null"),
    ),
    [must_parse("{\"a\":[{\"a\":1},{\"a\":2}],\"b\":[{\"a\":1},{\"a\":2}]}")],
  )
  @debug.assert_eq(
    must_execute(
      compile_with_host("import \"missing\" as $d {optional:true}; 1", host),
      must_parse("null"),
    ),
    [Value::number(1.0)],
  )
  @debug.assert_eq(
    must_execute(
      compile_with_host("import \"bad\" as $d {optional:true}; 1", host),
      must_parse("null"),
    ),
    [Value::number(1.0)],
  )
  let optional_undefined = try {
    ignore(
      compile_with_host("import \"missing\" as $d {optional:true}; $d", host),
    )
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(optional_undefined.contains("$d"), true)
  let invalid_data = try {
    ignore(compile_with_host("import \"bad\" as $d; $d", host))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(invalid_data.contains("Invalid numeric literal"), true)
  let data_loader = fn(name : String, _dirs : Array[String]) -> ModuleSource? {
    if name == "bad" {
      Some(ModuleSource::new(source="{bad", path="/mods/bad.json"))
    } else {
      None
    }
  }
  let path_host = CompileHost::default().with_data_loader(data_loader)
  let path_error = try {
    ignore(compile_with_host("import \"bad\" as $d; $d", path_host))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(
    path_error.has_prefix("error loading data file /mods/bad.json: "),
    true,
  )
}

///|
test "module relpath validation matches jq" {
  let host = CompileHost::default()
  let cases = [
    (
      "import \"../a\" as foo; 1", "Relative paths to modules may not traverse to parent directories (../a)",
    ),
    (
      "import \"b/b\" as foo; 1", "module names must not have equal consecutive components: b/b",
    ),
    (
      "import \"a\\\\b\" as foo; 1", "Modules must be named by relative paths using '/', not '\\' (a\\b)",
    ),
    ("import \"a\\u0000b\" as foo; 1", "Module path contains a NUL byte"),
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
}

///|
test "module dependency search paths do not implicitly include module directory" {
  let requests : Array[(String, Array[String])] = []
  let loader = fn(name : String, dirs : Array[String]) -> ModuleSource? {
    requests.push((name, dirs.copy()))
    if name == "outer" {
      Some(
        ModuleSource::new(
          source="import \"inner\" as i; def f: i::x;",
          directory="/mods/outer",
        ),
      )
    } else if name == "outer_search" {
      Some(
        ModuleSource::new(
          source="import \"inner\" as i {search:\"./\"}; def f: i::x;",
          directory="/mods/outer",
        ),
      )
    } else {
      None
    }
  }
  set_module_search_paths(["/mods"])
  let host = CompileHost::default().with_module_loader(loader)
  let default_error = try {
    ignore(compile_with_host("import \"outer\" as o; o::f", host))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(default_error, "module not found: inner")
  @debug.assert_eq(requests[1].1, ["/mods"])
  let search_requests : Array[(String, Array[String])] = []
  let search_loader = fn(name : String, dirs : Array[String]) -> ModuleSource? {
    search_requests.push((name, dirs.copy()))
    if name == "outer_search" {
      Some(
        ModuleSource::new(
          source="import \"inner\" as i {search:\"./\"}; def f: i::x;",
          directory="/mods/outer",
        ),
      )
    } else {
      None
    }
  }
  let search_host = CompileHost::default().with_module_loader(search_loader)
  let search_error = try {
    ignore(compile_with_host("import \"outer_search\" as o; o::f", search_host))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(search_error, "module not found: inner")
  @debug.assert_eq(search_requests[1].1.contains("/mods/outer/./"), true)
  clear_module_search_paths()
}

///|
test "modulemeta returns metadata deps and defs" {
  let loader = fn(name : String, _dirs : Array[String]) -> ModuleSource? {
    if name == "meta" {
      Some(
        ModuleSource::new(
          source="module {version: 1}; import \"dep\" as d {search: \"./\"}; def a: 1; def a: 2; def b(x): x;",
        ),
      )
    } else {
      None
    }
  }
  let host = RuntimeHost::default()
    .with_module_loader(loader)
    .with_search_list(["mem"])
  let filter = compile_with_host("modulemeta", CompileHost::default())
  @debug.assert_eq(execute_with_host(filter, must_parse("\"meta\""), host), [
    must_parse(
      "{\"version\":1,\"deps\":[{\"search\":\"./\",\"as\":\"d\",\"is_data\":false,\"relpath\":\"dep\"}],\"defs\":[\"a/0\",\"b/1\"]}",
    ),
  ])
}

///|
test "modulemeta validates input and module names" {
  let host = RuntimeHost::default()
    .with_module_loader(fn(name : String, _dirs : Array[String]) {
      if name == "meta" {
        Some(ModuleSource::new(source="def a: 1;"))
      } else {
        None
      }
    })
    .with_search_list(["mem"])
  let filter = compile_with_host("modulemeta", CompileHost::default())
  let input_error = try {
    ignore(execute_with_host(filter, must_parse("1"), host))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(
    input_error.contains("modulemeta input module name must be a string"),
    true,
  )
  let missing_error = try {
    ignore(execute_with_host(filter, must_parse("\"missing\""), host))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(missing_error.contains("module not found: missing"), true)
  let invalid_error = try {
    ignore(execute_with_host(filter, must_parse("\"b/b\""), host))
    ""
  } catch {
    err => err.to_string()
  }
  @debug.assert_eq(
    invalid_error.contains(
      "module names must not have equal consecutive components: b/b",
    ),
    true,
  )
}
