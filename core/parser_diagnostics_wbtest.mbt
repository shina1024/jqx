///|
// Source under test: core/parser_diagnostics.mbt

///|
fn first_compile_diagnostic(
  filter : Filter,
  vars : Array[String],
  labels : Array[String],
) -> CompileDiagnostic? {
  let entries = compile_collect_entries(filter, vars, labels, [], [], 0, 0)
  if entries.length() > 0 {
    Some(entries[0].diagnostic)
  } else {
    None
  }
}

///|
fn has_no_compile_diagnostic(diag : CompileDiagnostic?) -> Bool {
  diag is None
}

///|
fn compile_diagnostic_lines(source : String) -> Array[String]? {
  try compile(source) catch {
    Diagnostics(lines) => Some(lines.map(fn(diag) { diag.text() }))
    _ => None
  } noraise {
    _ => None
  }
}

///|
fn compile_diagnostics_match(
  source : String,
  expected_count : Int32,
  first_message : String,
  hint_column : Int32,
) -> Bool {
  match compile_diagnostic_lines(source) {
    Some(lines) =>
      lines.length() == expected_count &&
      lines[0].contains(first_message) &&
      (
        expected_count == 1 ||
        lines[1] ==
        "May need parentheses around object key expression at <top-level>, line 1, column " +
        hint_column.to_string() +
        ":"
      )
    None => false
  }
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
    first_compile_diagnostic(Filter::var_("x"), [], []),
    "x",
  ) else {
    fail("expected unknown variable diagnostic for direct var")
  }
  guard has_no_compile_diagnostic(
    first_compile_diagnostic(Filter::var_("ENV"), [], []),
  ) else {
    fail("expected no diagnostic for $ENV")
  }
  guard has_no_compile_diagnostic(
    first_compile_diagnostic(Filter::var_("__loc__"), [], []),
  ) else {
    fail("expected no diagnostic for $__loc__")
  }
  guard is_undefined_label_diagnostic(
    first_compile_diagnostic(Filter::break_("outer"), [], []),
    "outer",
  ) else {
    fail("expected undefined label diagnostic")
  }
  guard has_no_compile_diagnostic(
    first_compile_diagnostic(Filter::break_("outer"), [], ["outer"]),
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
    first_compile_diagnostic(reduce_filter, [], []),
  ) else {
    fail("expected reduce binding to resolve")
  }
  guard has_no_compile_diagnostic(
    first_compile_diagnostic(foreach_filter, [], []),
  ) else {
    fail("expected foreach binding to resolve")
  }
  guard has_no_compile_diagnostic(first_compile_diagnostic(as_filter, [], [])) else {
    fail("expected as-binding to resolve")
  }
}

///|
test "compile first diagnostic handles long flat filters" {
  let mut filter = Filter::identity()
  for _ in 0..<20000 {
    filter = Filter::pipe(filter, Filter::identity())
  }
  guard has_no_compile_diagnostic(first_compile_diagnostic(filter, [], [])) else {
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
  let variable_offsets = compile_find_variable_offsets("$x + $y", "y")
  guard variable_offsets.length() == 1 && variable_offsets[0] == 5 else {
    fail("expected variable offset lookup to return 5")
  }
  guard compile_find_variable_offsets("$x + $y", "z").is_empty() else {
    fail("expected missing variable offset lookup to return empty")
  }
  let value_param_offsets = compile_find_function_offsets(
    "def f($x): x; f(1)", "x", 0,
  )
  guard value_param_offsets.length() == 1 && value_param_offsets[0] == 11 else {
    fail("expected function offset lookup to skip the value parameter")
  }
  let function_offsets = compile_find_function_offsets(
    "def g(y): y; g(1;2)", "g", 2,
  )
  guard function_offsets.length() == 1 && function_offsets[0] == 13 else {
    fail("expected function offset lookup to skip the definition name")
  }
  let label_offsets = compile_find_label_offsets(
    ". as $foo | break $foo", "foo",
  )
  guard label_offsets.length() == 1 && label_offsets[0] == 12 else {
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
    first_compile_diagnostic(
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
    first_compile_diagnostic(
      Filter::scope(defs_ordered, Filter::builtin("f")),
      [],
      [],
    ),
  ) else {
    fail("expected ordered definitions to resolve")
  }
  guard is_unknown_function_diagnostic(
    first_compile_diagnostic(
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
    first_compile_diagnostic(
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
    first_compile_diagnostic(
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
    first_compile_diagnostic(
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
    first_compile_diagnostic(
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
      lines.length() == 1 && lines[0].text().contains("$x is not defined")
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
      lines.length() == 1 &&
      lines[0].text().contains("$*label-loop is not defined")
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
      lines.length() == 1 && lines[0].text().contains("g/0 is not defined")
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
test "compile diagnostics keep definition bodies lexically scoped" {
  guard (try compile("def g: . + $y; def f: 1 as $y | g; f") catch {
    Diagnostics(lines) =>
      lines.length() == 1 &&
      lines[0]
      .text()
      .contains("$y is not defined at <top-level>, line 1, column 12:")
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected definition body variable to stay outside call-site binding")
  }
  guard (try compile("def g: $y; def f: 1 as $y | g; f") catch {
    Diagnostics(lines) =>
      lines.length() == 1 &&
      lines[0]
      .text()
      .contains("$y is not defined at <top-level>, line 1, column 8:")
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected undefined variable diagnostic for definition body")
  }
}

///|
test "compile reports unknown functions and respects builtin shadowing" {
  guard (try compile("nosuchfn") catch {
    Diagnostics(lines) =>
      lines.length() == 1 &&
      lines[0]
      .text()
      .contains("nosuchfn/0 is not defined at <top-level>, line 1, column 1:")
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected unknown function diagnostic")
  }
  guard (try compile("def f($x): x; f(1)") catch {
    Diagnostics(lines) =>
      lines.length() == 1 &&
      lines[0]
      .text()
      .contains("x/0 is not defined at <top-level>, line 1, column 12:")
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
      lines[0].text() == "Top-level program not given (try \".\")"
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected blank filter diagnostic")
  }
}

///|
test "compile reports multiple string EOF diagnostics" {
  guard (try compile("\"abc\\u12") catch {
    Diagnostics(lines) =>
      lines.length() == 2 &&
      lines[0].text().contains("Invalid \\uXXXX escape") &&
      lines[1]
      .text()
      .contains(
        "syntax error, unexpected end of file, expecting QQSTRING_TEXT or QQSTRING_INTERP_START or QQSTRING_END",
      )
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected invalid escape and string EOF diagnostics")
  }
  guard (try compile("\"abc") catch {
    Diagnostics(lines) =>
      lines.length() == 1 &&
      lines[0]
      .text()
      .contains(
        "syntax error, unexpected end of file, expecting QQSTRING_TEXT or QQSTRING_INTERP_START or QQSTRING_END",
      )
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected unterminated string EOF diagnostic")
  }
}

///|
test "compile reports try, reduce, not, and operator recovery diagnostics" {
  guard (try compile("try . catch") catch {
    Diagnostics(lines) =>
      lines.length() == 2 &&
      lines[0].text().contains("syntax error, unexpected end of file") &&
      lines[1].text().contains("Possibly unterminated 'try' statement")
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected unterminated try diagnostics")
  }
  guard (try compile("reduce .[] as $x (0)") catch {
    Diagnostics(lines) =>
      lines.length() == 1 &&
      lines[0].text().contains("unexpected ')', expecting '|' or ',' or ';'")
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected reduce separator diagnostic")
  }
  guard (try compile("not (true,false)") catch {
    Diagnostics(lines) =>
      lines.length() == 1 && lines[0].text().contains("not/1 is not defined")
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected not/1 unknown function diagnostic")
  }
  guard (try compile("1 + * 2") catch {
    Diagnostics(lines) =>
      lines.length() == 1 && lines[0].text().contains("unexpected '*'")
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected operator token diagnostic")
  }
  guard (try compile("...") catch {
    Diagnostics(lines) =>
      lines.length() == 1 &&
      lines[0]
      .text()
      .contains(
        "unexpected end of file, expecting FORMAT or QQSTRING_START or '['",
      )
    _ => false
  } noraise {
    _ => false
  }) else {
    fail("expected invalid dot suffix diagnostic")
  }
}

///|
test "compile accepts bracket multi slices" {
  guard (try compile(".[1:2,3]") catch {
    _ => false
  } noraise {
    _ => true
  }) else {
    fail("expected multi slice bracket parse")
  }
  guard (try compile(".[1,2:]") catch {
    _ => false
  } noraise {
    _ => true
  }) else {
    fail("expected leading slice in multi bracket parse")
  }
  guard (try compile(".[1,2:3]") catch {
    _ => false
  } noraise {
    _ => true
  }) else {
    fail("expected mixed key and slice bracket parse")
  }
}

///|
test "compile reports object key recovery hints" {
  let cases : Array[(String, Int32, String, Int32)] = [
    ("{\"a\"::1}", 2, "unexpected ':'", 2),
    ("{\"a\":1:2}", 2, "unexpected ':', expecting '}'", 2),
    ("{\"a\":1, \"b\": 2:3}", 2, "unexpected ':', expecting '}'", 2),
    ("{\"a\": 1, \"b\"::2}", 2, "unexpected ':'", 10),
    ("{\"a\":1, \"b\":2:, \"c\":3}", 2, "unexpected ':', expecting '}'", 2),
    ("{a:1:, b:2}", 2, "unexpected ':', expecting '}'", 2),
    ("{:1}", 2, "unexpected ':'", 2),
    ("{a b:1}", 2, "unexpected IDENT, expecting '}'", 2),
    ("{a + b:1}", 2, "unexpected '+', expecting '}'", 2),
    ("{a[0]:1}", 2, "unexpected '[', expecting '}'", 2),
    ("{(a b):1}", 2, "unexpected IDENT, expecting '|' or ',' or ')'", 2),
    (
      "{(\"a\" \"b\"):1}", 2, "unexpected QQSTRING_START, expecting '|' or ',' or ')'",
      2,
    ),
    ("{\"a\": f(1:2)}", 2, "unexpected ':', expecting ';' or ')'", 2),
    ("{\"a\": @:1}", 2, "unexpected INVALID_CHARACTER", 2),
    ("{..:2}", 2, "unexpected ..", 2),
    ("{\"a\": {b::1}}", 2, "unexpected ':'", 8),
    ("{\"a\": [1:2]}", 1, "expecting '|' or ',' or ']'", 0),
    ("{\"a\": (1:2)}", 1, "expecting '|' or ',' or ')'", 0),
    ("{a:1:}", 1, "unexpected ':', expecting '}'", 0),
    ("{1}", 1, "unexpected LITERAL", 0),
    ("{\"a\" 1}", 1, "unexpected LITERAL, expecting '}'", 0),
    ("{a:1,,}", 1, "unexpected ','", 0),
    ("{(0):1}", 1, "Cannot use number (0) as object key", 0),
    ("{\"a\": \"b\\q\"}", 1, "Invalid escape", 0),
  ]
  for case in cases {
    if !compile_diagnostics_match(case.0, case.1, case.2, case.3) {
      fail("unexpected object key diagnostics for " + case.0)
    }
  }
}

///|
test "compile reports dot-dot recovery diagnostics" {
  guard (match compile_diagnostic_lines(". ..") {
    Some(lines) =>
      lines.length() == 2 &&
      lines[0] ==
      "syntax error, unexpected .. at <top-level>, line 1, column 3:" &&
      lines[1] ==
      "try .[\"field\"] instead of .field for unusually named fields at <top-level>, line 1, column 1:"
    None => false
  }) else {
    fail("expected dot-dot recovery diagnostics")
  }
  guard (match compile_diagnostic_lines(". ...") {
    Some(lines) =>
      lines.length() == 2 &&
      lines[0] ==
      "syntax error, unexpected .. at <top-level>, line 1, column 3:" &&
      lines[1] ==
      "try .[\"field\"] instead of .field for unusually named fields at <top-level>, line 1, column 1:"
    None => false
  }) else {
    fail("expected dot-dot ellipsis recovery diagnostics")
  }
  guard (match compile_diagnostic_lines("map(. ..)") {
    Some(lines) =>
      lines.length() == 2 &&
      lines[0] ==
      "syntax error, unexpected .. at <top-level>, line 1, column 7:" &&
      lines[1] ==
      "try .[\"field\"] instead of .field for unusually named fields at <top-level>, line 1, column 5:"
    None => false
  }) else {
    fail("expected nested dot-dot recovery diagnostics")
  }
  guard (match compile_diagnostic_lines(".a . ..") {
    Some(lines) =>
      lines.length() == 1 &&
      lines[0] ==
      "syntax error, unexpected .., expecting FORMAT or QQSTRING_START or '[' at <top-level>, line 1, column 6:"
    None => false
  }) else {
    fail("expected postfix dot-dot diagnostic")
  }
  guard (match compile_diagnostic_lines(".a ..") {
    Some(lines) =>
      lines.length() == 1 &&
      lines[0] ==
      "syntax error, unexpected .., expecting end of file at <top-level>, line 1, column 4:"
    None => false
  }) else {
    fail("expected postfix double-dot diagnostic")
  }
  guard (match compile_diagnostic_lines(".\n..") {
    Some(lines) =>
      lines.length() == 2 &&
      lines[0] ==
      "syntax error, unexpected .. at <top-level>, line 2, column 1:" &&
      lines[1] ==
      "try .[\"field\"] instead of .field for unusually named fields at <top-level>, line 1, column 1:"
    None => false
  }) else {
    fail("expected multiline dot-dot recovery diagnostics")
  }
}

///|
fn compile_diagnostics(source : String) -> Array[Diagnostic] {
  try {
    ignore(compile(source))
    []
  } catch {
    Diagnostics(lines) => lines
    err => filter_error_to_diagnostics(source.exact_view(), err).unwrap_or([])
  }
}

///|
test "compile reports invalid escape newline coordinates" {
  let diagnostics = compile_diagnostics("\"\\\n\"")
  @debug.assert_eq(diagnostics.length(), 1)
  @debug.assert_eq(
    diagnostics[0].message.has_prefix("Invalid escape at line 2, column 1"),
    true,
  )
  @debug.assert_eq(diagnostics[0].line, 1)
  @debug.assert_eq(diagnostics[0].column, 2)
  @debug.assert_eq(diagnostics[0].caret_length, 1)
}

///|
test "compile reports unterminated if and try recovery diagnostics" {
  let if_diagnostics = compile_diagnostics("if true then 1")
  @debug.assert_eq(if_diagnostics.length(), 2)
  @debug.assert_eq(
    if_diagnostics[0].message,
    "syntax error, unexpected end of file",
  )
  @debug.assert_eq(if_diagnostics[0].line, 1)
  @debug.assert_eq(if_diagnostics[0].column, 14)
  @debug.assert_eq(if_diagnostics[0].caret_length, 1)
  @debug.assert_eq(
    if_diagnostics[1].message,
    "Possibly unterminated 'if' statement",
  )
  @debug.assert_eq(if_diagnostics[1].column, 1)
  @debug.assert_eq(if_diagnostics[1].caret_length, 14)

  let try_diagnostics = compile_diagnostics("try . catch +")
  @debug.assert_eq(try_diagnostics.length(), 2)
  @debug.assert_eq(try_diagnostics[0].message, "syntax error, unexpected '+'")
  @debug.assert_eq(try_diagnostics[0].column, 13)
  @debug.assert_eq(
    try_diagnostics[1].message,
    "Possibly unterminated 'try' statement",
  )
  @debug.assert_eq(try_diagnostics[1].column, 1)
  @debug.assert_eq(try_diagnostics[1].caret_length, 13)

  let no_hint = compile_diagnostics("try . catch 1 +")
  @debug.assert_eq(no_hint.length(), 1)
  @debug.assert_eq(no_hint[0].message, "syntax error, unexpected end of file")
  @debug.assert_eq(no_hint[0].column, 15)
}

///|
test "compile reports as-pattern recovery diagnostics" {
  let nested = compile_diagnostics(". as {a:$x ?// {a:$x}} | $x")
  @debug.assert_eq(nested.length(), 3)
  @debug.assert_eq(
    nested[0].message,
    "syntax error, unexpected ?//, expecting ',' or '}'",
  )
  @debug.assert_eq(nested[0].column, 12)
  @debug.assert_eq(nested[0].caret_length, 3)
  @debug.assert_eq(
    nested[1].message,
    "May need parentheses around object key expression",
  )
  @debug.assert_eq(nested[1].column, 7)
  @debug.assert_eq(nested[1].caret_length, 14)
  @debug.assert_eq(
    nested[2].message,
    "syntax error, unexpected '}', expecting '|'",
  )
  @debug.assert_eq(nested[2].column, 22)

  let after_comma = compile_diagnostics(". as {a:$x, ?// b:$x} | $x")
  @debug.assert_eq(after_comma.length(), 2)
  @debug.assert_eq(after_comma[0].message, "syntax error, unexpected ?//")
  @debug.assert_eq(after_comma[0].column, 13)
  @debug.assert_eq(after_comma[1].column, 13)
  @debug.assert_eq(after_comma[1].caret_length, 8)

  let key_colon = compile_diagnostics(". as {a:$x ?// b:$y, c ?// d:$z} | $x")
  @debug.assert_eq(key_colon.length(), 4)
  @debug.assert_eq(
    key_colon[2].message,
    "syntax error, unexpected ?//, expecting ':'",
  )
  @debug.assert_eq(key_colon[2].column, 24)
  @debug.assert_eq(key_colon[3].column, 22)
  @debug.assert_eq(key_colon[3].caret_length, 10)
}

///|
test "compile rejects slices after term dot bracket" {
  let diagnostics = compile_diagnostics("[10,20].[0:1]")
  @debug.assert_eq(diagnostics.length(), 1)
  @debug.assert_eq(
    diagnostics[0].message,
    "syntax error, unexpected ':', expecting '|' or ',' or ']'",
  )
  @debug.assert_eq(diagnostics[0].column, 11)
  ignore(compile("[10,20].[.]"))
  ignore(compile("[10,20].[0,1]"))
  ignore(compile("[10,20].[]"))
}

///|
test "compile requires colon after computed object key" {
  let close = compile_diagnostics("{(\"a\")}")
  @debug.assert_eq(close.length(), 1)
  @debug.assert_eq(
    close[0].message,
    "syntax error, unexpected '}', expecting ':'",
  )
  @debug.assert_eq(close[0].column, 7)

  let literal = compile_diagnostics("{(\"a\") 1}")
  @debug.assert_eq(literal.length(), 1)
  @debug.assert_eq(
    literal[0].message,
    "syntax error, unexpected LITERAL, expecting ':'",
  )
  @debug.assert_eq(literal[0].column, 8)
}

///|
test "compile accepts ?// as try plus fallback outside destructuring patterns" {
  let diagnostics = compile_diagnostics("1 ?// 2")
  @debug.assert_eq(diagnostics.length(), 0)
  ignore(compile("1? // 2"))
  ignore(compile("error(0) ?// 1"))
}

///|
test "compile reports invalid char and if expectations like jq" {
  let top = compile_diagnostics("1 ! 2")
  @debug.assert_eq(top.length(), 1)
  @debug.assert_eq(
    top[0].message,
    "syntax error, unexpected INVALID_CHARACTER, expecting end of file",
  )
  @debug.assert_eq(top[0].column, 3)

  let array = compile_diagnostics("[1 ! 2]")
  @debug.assert_eq(array.length(), 1)
  @debug.assert_eq(
    array[0].message,
    "syntax error, unexpected INVALID_CHARACTER, expecting '|' or ',' or ']'",
  )
  @debug.assert_eq(array[0].column, 4)

  let cond = compile_diagnostics("if 1 ! 2 then 3 end")
  @debug.assert_eq(cond.length(), 1)
  @debug.assert_eq(
    cond[0].message,
    "syntax error, unexpected INVALID_CHARACTER, expecting then or '|' or ','",
  )
  @debug.assert_eq(cond[0].column, 6)

  let missing_then = compile_diagnostics("if 1")
  @debug.assert_eq(missing_then.length(), 1)
  @debug.assert_eq(
    missing_then[0].message,
    "syntax error, unexpected end of file, expecting then or '|' or ','",
  )
  @debug.assert_eq(missing_then[0].column, 4)
}
