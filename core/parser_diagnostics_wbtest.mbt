///|
// Source under test: core/parser_diagnostics.mbt

///|
fn has_no_compile_diagnostic(diag : CompileDiagnostic?) -> Bool {
  diag is None
}

///|
fn is_unknown_variable_diagnostic(
  diag : CompileDiagnostic?,
  name : String,
) -> Bool {
  diag is Some(UnknownVariable(found)) && found == name
}

///|
fn is_undefined_label_diagnostic(
  diag : CompileDiagnostic?,
  name : String,
) -> Bool {
  diag is Some(UndefinedLabel(found)) && found == name
}

///|
fn is_unknown_function_diagnostic(
  diag : CompileDiagnostic?,
  name : String,
  arity : Int32,
) -> Bool {
  diag is Some(UnknownFunction(found_name, found_arity)) &&
  found_name == name &&
  found_arity == arity
}

///|
test "compile first diagnostic handles unknown variables and labels" {
  guard is_unknown_variable_diagnostic(
    compile_first_diagnostic(Filter::var_("x"), [], []),
    "x",
  ) else {
    fail("expected unknown variable diagnostic for direct var")
  }
  guard has_no_compile_diagnostic(
    compile_first_diagnostic(Filter::var_("ENV"), [], []),
  ) else {
    fail("expected no diagnostic for $ENV")
  }
  guard has_no_compile_diagnostic(
    compile_first_diagnostic(Filter::var_("__loc__"), [], []),
  ) else {
    fail("expected no diagnostic for $__loc__")
  }
  guard is_undefined_label_diagnostic(
    compile_first_diagnostic(Filter::break_("outer"), [], []),
    "outer",
  ) else {
    fail("expected undefined label diagnostic")
  }
  guard has_no_compile_diagnostic(
    compile_first_diagnostic(Filter::break_("outer"), [], ["outer"]),
  ) else {
    fail("expected no diagnostic for bound label")
  }
}

///|
test "compile first diagnostic respects binding scopes" {
  let reduce_filter = Filter::reduce(
    Filter::iter(),
    "x",
    Filter::literal(Value::number(0.0)),
    Filter::add(Filter::identity(), Filter::var_("x")),
  )
  let foreach_filter = Filter::foreach(
    Filter::iter(),
    "x",
    Filter::literal(Value::number(0.0)),
    Filter::add(Filter::identity(), Filter::var_("x")),
    Filter::var_("x"),
  )
  let as_filter = Filter::as_(
    Filter::identity(),
    "v",
    Filter::add(Filter::var_("v"), Filter::literal(Value::number(1.0))),
  )
  guard has_no_compile_diagnostic(
    compile_first_diagnostic(reduce_filter, [], []),
  ) else {
    fail("expected reduce binding to resolve")
  }
  guard has_no_compile_diagnostic(
    compile_first_diagnostic(foreach_filter, [], []),
  ) else {
    fail("expected foreach binding to resolve")
  }
  guard has_no_compile_diagnostic(compile_first_diagnostic(as_filter, [], [])) else {
    fail("expected as-binding to resolve")
  }
}

///|
test "compile first diagnostic handles long flat filters" {
  let mut filter = Filter::identity()
  for _ in 0..<20000 {
    filter = Filter::pipe(filter, Filter::identity())
  }
  guard has_no_compile_diagnostic(compile_first_diagnostic(filter, [], [])) else {
    fail("expected long flat filter diagnostic traversal to complete")
  }
}

///|
test "compile signatures and offsets helpers" {
  let defs : Array[(String, Array[String], Filter)] = [
    ("f", [], Filter::identity()),
    ("g", ["x", "y"], Filter::add(Filter::var_("x"), Filter::var_("y"))),
  ]
  @debug.assert_eq(compile_scope_signatures(defs), [("f", 0), ("g", 2)])
  guard compile_find_variable_offset("$x + $y", "y") is Some(5) else {
    fail("expected variable offset lookup to return Some(5)")
  }
  guard compile_find_variable_offset("$x + $y", "z") is None else {
    fail("expected missing variable offset lookup to return None")
  }
  guard compile_find_function_offset("def f($x): x; f(1)", "x", 0) is Some(11) else {
    fail("expected function offset lookup to skip the value parameter")
  }
  guard compile_find_function_offset("def g(y): y; g(1;2)", "g", 2) is Some(13) else {
    fail("expected function offset lookup to skip the definition name")
  }
  guard compile_find_label_offset(". as $foo | break $foo", "foo") is Some(12) else {
    fail("expected label offset lookup to point at break")
  }
  @debug.assert_eq(compile_has_signature([("f", 0), ("g", 1)], "g", 1), true)
  @debug.assert_eq(compile_has_signature([("f", 0), ("g", 1)], "g", 0), false)
}

///|
test "compile first diagnostic resolves functions and scopes" {
  let defs_forward : Array[(String, Array[String], Filter)] = [
    ("f", [], Filter::builtin("g")),
    ("g", [], Filter::identity()),
  ]
  let defs_ordered : Array[(String, Array[String], Filter)] = [
    ("g", [], Filter::identity()),
    ("f", [], Filter::builtin("g")),
  ]
  let defs_arity : Array[(String, Array[String], Filter)] = [
    ("f", ["x"], Filter::call("g", [Filter::var_("x")])),
    ("g", ["y"], Filter::var_("y")),
  ]
  guard is_unknown_function_diagnostic(
    compile_first_diagnostic(
      Filter::scope(defs_forward, Filter::builtin("f")),
      [],
      [],
    ),
    "g",
    0,
  ) else {
    fail("expected forward reference diagnostic for g/0")
  }
  guard has_no_compile_diagnostic(
    compile_first_diagnostic(
      Filter::scope(defs_ordered, Filter::builtin("f")),
      [],
      [],
    ),
  ) else {
    fail("expected ordered definitions to resolve")
  }
  guard is_unknown_function_diagnostic(
    compile_first_diagnostic(
      Filter::scope(
        defs_arity,
        Filter::call("f", [Filter::literal(Value::number(1.0))]),
      ),
      [],
      [],
    ),
    "g",
    1,
  ) else {
    fail("expected forward reference diagnostic for g/1")
  }
  let builtin_before_local : Array[(String, Array[String], Filter)] = [
    ("f", [], Filter::call("map", [Filter::literal(Value::number(1.0))])),
    ("map", ["x"], Filter::var_("x")),
  ]
  guard has_no_compile_diagnostic(
    compile_first_diagnostic(
      Filter::scope(builtin_before_local, Filter::builtin("f")),
      [],
      [],
    ),
  ) else {
    fail("expected visible builtin to resolve before a later local def")
  }
  let filter_param : Array[(String, Array[String], Filter)] = [
    ("f", ["g"], Filter::builtin("g")),
  ]
  guard has_no_compile_diagnostic(
    compile_first_diagnostic(
      Filter::scope(filter_param, Filter::call("f", [Filter::identity()])),
      [],
      [],
    ),
  ) else {
    fail("expected filter parameter g/0 to resolve")
  }
  let filter_param_call : Array[(String, Array[String], Filter)] = [
    ("f", ["g"], Filter::call("g", [Filter::identity()])),
  ]
  guard is_unknown_function_diagnostic(
    compile_first_diagnostic(
      Filter::scope(filter_param_call, Filter::call("f", [Filter::identity()])),
      [],
      [],
    ),
    "g",
    1,
  ) else {
    fail("expected filter parameter call g/1 to be rejected")
  }
  let value_param : Array[(String, Array[String], Filter)] = [
    ("f", ["$x"], Filter::builtin("x")),
  ]
  guard is_unknown_function_diagnostic(
    compile_first_diagnostic(
      Filter::scope(
        value_param,
        Filter::call("f", [Filter::literal(Value::number(1.0))]),
      ),
      [],
      [],
    ),
    "x",
    0,
  ) else {
    fail("expected value parameter not to bind bare x")
  }
}

///|
test "validate diagnostics reports unknown variable and label" {
  guard (try
    validate_filter_compile_diagnostics(Filter::var_("x"), "$x")
  catch {
    Diagnostics(lines) =>
      lines.length() == 1 && lines[0].contains("$x is not defined")
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected unknown variable diagnostic")
  }
  guard (try
    validate_filter_compile_diagnostics(Filter::break_("loop"), "break $loop")
  catch {
    Diagnostics(lines) =>
      lines.length() == 1 && lines[0].contains("$*label-loop is not defined")
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected undefined label diagnostic")
  }
}

///|
test "validate diagnostics reports forward references from compile()" {
  guard (try compile("def f: g; def g: .; f") catch {
    Diagnostics(lines) =>
      lines.length() == 1 && lines[0].contains("g/0 is not defined")
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected forward-reference diagnostic")
  }
  guard (try compile("def g: .; def f: g; f") catch {
    _ => false
  } noraise {
    _ => true
  }) else {
    fail("expected ordered definitions to compile")
  }
}

///|
test "compile reports unknown functions and respects builtin shadowing" {
  guard (try compile("nosuchfn") catch {
    Diagnostics(lines) =>
      lines.length() == 1 &&
      lines[0].contains(
        "nosuchfn/0 is not defined at <top-level>, line 1, column 1:",
      )
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected unknown function diagnostic")
  }
  guard (try compile("def f($x): x; f(1)") catch {
    Diagnostics(lines) =>
      lines.length() == 1 &&
      lines[0].contains("x/0 is not defined at <top-level>, line 1, column 12:")
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected value parameter bare reference to fail like the fixture")
  }
  guard (try compile("def f: map(1); def map(x): x; f") catch {
    _ => false
  } noraise {
    _ => true
  }) else {
    fail("expected visible builtin to compile before a later local def")
  }
  guard (try compile("def f(g): g; f(.+1)") catch {
    _ => false
  } noraise {
    _ => true
  }) else {
    fail("expected filter parameter to compile")
  }
}

///|
test "compile reports blank top-level filters like jq" {
  guard (try compile("") catch {
    Diagnostics(lines) =>
      lines.length() == 1 &&
      lines[0] == "Top-level program not given (try \".\")"
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected blank filter diagnostic")
  }
}
