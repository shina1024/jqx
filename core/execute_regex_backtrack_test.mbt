///|
// Source under test: core/regex_ops.mbt, core/internal/regex_backtrack/*,
// core/internal/regex_unicode/*, core/internal/regex_parser/*

///|
test "execute regex backtracking lookaround and backreferences" {
  @debug.assert_eq(
    must_execute(compile("test(\"(?<=foo)\\\\d\")"), must_parse("\"foo1\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"(?<!bar)1\")"), must_parse("\"bar1\"")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"(?<!bar)1\")"), must_parse("\"foo1\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("test(\"(?<x>a)(?<x>b)\\\\k<x>\")"),
      must_parse("\"abb\""),
    ),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("test(\"(?<x>a)(?<x>b)?\\\\k<x>\")"),
      must_parse("\"aa\""),
    ),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"a++b\")"), must_parse("\"aaab\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"a++a\")"), must_parse("\"aaab\"")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"(?>a|ab)b\")"), must_parse("\"ab\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("match(\"a\\\\Kb\")"), must_parse("\"ab\"")),
    [must_parse("{\"offset\":1,\"length\":1,\"string\":\"b\",\"captures\":[]}")],
  )
  @debug.assert_eq(
    must_execute(compile("gsub(\"(?=u)\"; \"u\")"), must_parse("\"qux\"")),
    [Value::string("quux")],
  )
}

///|
test "execute regex backtracking anchors and inline flags" {
  @debug.assert_eq(
    must_execute(compile("test(\"a\\\\Gb\")"), must_parse("\"ab\"")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(
      compile("[match(\"\\\\G\"; \"g\") | .offset]"),
      must_parse("\"aaa\""),
    ),
    [must_parse("[0,1,2,3]")],
  )
  @debug.assert_eq(
    must_execute(
      compile("[match(\"\\\\A\"; \"g\") | .offset]"),
      must_parse("\"a\\n\""),
    ),
    [must_parse("[0]")],
  )
  @debug.assert_eq(
    must_execute(
      compile("[match(\"\\\\z\"; \"g\") | .offset]"),
      must_parse("\"a\\n\""),
    ),
    [must_parse("[2]")],
  )
  @debug.assert_eq(
    must_execute(
      compile("[match(\"\\\\Z\"; \"g\") | .offset]"),
      must_parse("\"a\\n\""),
    ),
    [must_parse("[1,2]")],
  )
  @debug.assert_eq(
    must_execute(
      compile("[match(\"$\"; \"g\") | .offset]"),
      must_parse("\"a\\n\""),
    ),
    [must_parse("[1,2]")],
  )
  @debug.assert_eq(
    must_execute(
      compile("[match(\"(?m)^\"; \"g\") | .offset]"),
      must_parse("\"a\\nb\\n\""),
    ),
    [must_parse("[0,2]")],
  )
  @debug.assert_eq(
    must_execute(
      compile("[match(\"(?m)$\"; \"g\") | .offset]"),
      must_parse("\"a\\nb\\n\""),
    ),
    [must_parse("[1,3,4]")],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"(?i)ab\")"), must_parse("\"Ab\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"(?s)a.b\")"), must_parse("\"a\\nb\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"(?s)a(?-s).b\")"), must_parse("\"a\\nb\"")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(
      compile(
        "[test(\"a.b\"), test(\"a.b\"; \"m\"), test(\"a.b\"; \"s\"), test(\"a.b\"; \"p\")]",
      ),
      must_parse("\"a\\nb\""),
    ),
    [must_parse("[false,true,false,true]")],
  )
}

///|
test "execute regex Unicode properties and character classes" {
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\p{Ll}\")"), must_parse("\"é\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\p{Ll}\"; \"i\")"), must_parse("\"É\"")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"[\\\\p{Ll}]\"; \"i\")"), must_parse("\"É\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"[^a]\"; \"i\")"), must_parse("\"A\"")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"[[:alpha:]]\"; \"i\")"), must_parse("\"ss\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\P{L}\")"), must_parse("\"1\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\p{^L}\")"), must_parse("\"1\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\pL\")"), must_parse("\"pL\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"[[a]]\")"), must_parse("\"a]\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"[a-z&&[^b]]\")"), must_parse("\"b]\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"[a-z--b]\")"), must_parse("\"-\"")),
    [Value::boolean(true)],
  )
}

///|
test "execute regex multi-character case folding and graphemes" {
  @debug.assert_eq(
    must_execute(compile("test(\"ß\"; \"i\")"), must_parse("\"ss\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"ss\"; \"i\")"), must_parse("\"ß\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"ẞ\"; \"i\")"), must_parse("\"ß\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"ß\"; \"i\")"), must_parse("\"ſſ\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"ß+\"; \"i\")"), must_parse("\"ssss\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"(?:s)(?:s)\"; \"i\")"), must_parse("\"ß\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"(s)(s)\"; \"i\")"), must_parse("\"ß\"")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"[ß]\"; \"i\")"), must_parse("\"ss\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"(ß)\\\\1\"; \"i\")"), must_parse("\"ssss\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"ﬃ\"; \"i\")"), must_parse("\"ffi\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"ffi\"; \"i\")"), must_parse("\"ﬃ\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("[match(\"\\\\X\"; \"g\") | {offset,length}]"),
      must_parse("\"a\\u0301b\""),
    ),
    [must_parse("[{\"offset\":0,\"length\":2},{\"offset\":2,\"length\":1}]")],
  )
  @debug.assert_eq(
    must_execute(
      compile("[match(\"\\\\y\"; \"g\") | .offset]"),
      must_parse("\"a\\u0301b\""),
    ),
    [must_parse("[0,2,3]")],
  )
  @debug.assert_eq(
    must_execute(
      compile("[match(\"\\\\Y\"; \"g\") | .offset]"),
      must_parse("\"a\\u0301b\""),
    ),
    [must_parse("[1]")],
  )
}

///|
test "execute regex escape compatibility" {
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\Qa.b\\\\E\")"), must_parse("\"a.b\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\o{101}\")"), must_parse("\"A\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\x{41}\")"), must_parse("\"A\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\cA\")"), must_parse("\"\\u0001\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("test(\"\\\\a\\\\e\")"),
      must_parse("\"\\u0007\\u001b\""),
    ),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"a(?#hi)b\")"), must_parse("\"ab\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("capture(\"(?'x'a)\")"), must_parse("\"a\"")),
    [must_parse("{\"x\":\"a\"}")],
  )
  @debug.assert_eq(
    must_execute(
      compile("[match(\"\\\\R\"; \"g\") | {offset,length}]"),
      must_parse("\"a\\r\\nb\""),
    ),
    [must_parse("[{\"offset\":1,\"length\":2}]")],
  )
}

///|
test "execute regex longest match flag" {
  @debug.assert_eq(
    must_execute(compile("match(\"a|ab\"; \"l\")"), must_parse("\"abc\"")),
    [
      must_parse(
        "{\"offset\":0,\"length\":2,\"string\":\"ab\",\"captures\":[]}",
      ),
    ],
  )
  @debug.assert_eq(
    must_execute(compile("match(\"b|abc\"; \"l\")"), must_parse("\"zabc\"")),
    [
      must_parse(
        "{\"offset\":1,\"length\":3,\"string\":\"abc\",\"captures\":[]}",
      ),
    ],
  )
}

///|
test "execute regex nested quantifiers and escape edge cases" {
  @debug.assert_eq(
    must_execute(compile("test(\"^a**$\")"), must_parse("\"aaa\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"^a{2}{3}$\")"), must_parse("\"aaaaaa\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"^a{2}+$\")"), must_parse("\"aaaa\"")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"^a{2}+$\")"), must_parse("\"aa\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"[]a]\")"), must_parse("\"a\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"[]a]\")"), must_parse("\"a]\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"[^]a]\")"), must_parse("\"a\"")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\u0041\")"), must_parse("\"u0041\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\u0041\")"), must_parse("\"A\"")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\E\")"), must_parse("\"E\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\O\")"), must_parse("\"\\n\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\N\")"), must_parse("\"a\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\N\")"), must_parse("\"\\n\"")),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\x4\")"), must_parse("\"\\u0004\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"\\\\o{}\")"), must_parse("\"o{}\"")),
    [Value::boolean(true)],
  )
}

///|
test "execute regex backtracking backref levels and conditional references" {
  @debug.assert_eq(
    must_execute(
      compile("test(\"(?<x>x)(?<x>xx)\\\\k<x>\")"),
      must_parse("\"xxxx\""),
    ),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("test(\"(?:\\\\k'+1'B|(A)C)*\")"),
      must_parse("\"ACAB\""),
    ),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("test(\"\\\\A(a|b\\\\g<1>c)\\\\k<1+3>\\\\z\")"),
      must_parse("\"bbacca\""),
    ),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("test(\"\\\\A(a|b\\\\g<1>c)\\\\k<1+2>\\\\z\")"),
      must_parse("\"bbaccbac\""),
    ),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("test(\"\\\\A(a|b\\\\g<1>c)\\\\k<1+1>\\\\z\")"),
      must_parse("\"bbaccbbacc\""),
    ),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("test(\"\\\\A(a|b\\\\g<1>c)\\\\k<1+0>\\\\z\")"),
      must_parse("\"bbacca\""),
    ),
    [Value::boolean(false)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"(a)(?(1+0)b|c)\")"), must_parse("\"ab\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(compile("test(\"(a)(?(1+1)b|c)\")"), must_parse("\"ac\"")),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("test(\"(?:aa|())(?(<1>)aa|bb)a\")"),
      must_parse("\"aabba\""),
    ),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("test(\"(?<x>a)(?('x+0')b|c)\")"),
      must_parse("\"ab\""),
    ),
    [Value::boolean(true)],
  )
  @debug.assert_eq(
    must_execute(
      compile("test(\"\\\\A(a|b\\\\g<1>c)(?(1+2)a|X)\\\\z\")"),
      must_parse("\"bbacca\""),
    ),
    [Value::boolean(true)],
  )
}

///|
test "execute regex jq-compatible error messages" {
  let input = must_parse("\"a\"")
  fn contains_error(filter_src : String, expected : String) -> Bool {
    guard (try execute(compile(filter_src), input) catch {
      err => err.to_string().contains("Regex failure: " + expected)
    } noraise {
      _ => false
    }) else {
      return false
    }
    true
  }
  guard contains_error("test(\"[a--b]\")", "empty range in char class") else {
    fail("expected jq empty range error")
  }
  guard contains_error("test(\"[a\")", "premature end of char-class") else {
    fail("expected jq premature end of char-class error")
  }
  guard contains_error("test(\"a)\")", "unmatched close parenthesis") else {
    fail("expected jq unmatched close parenthesis error")
  }
  guard contains_error("test(\"(a\")", "end pattern with unmatched parenthesis") else {
    fail("expected jq unmatched parenthesis error")
  }
  guard contains_error(
    "test(\"a{2,1}\")", "upper is smaller than lower in repeat range",
  ) else {
    fail("expected jq repeat range error")
  }
  guard contains_error(
    "test(\"\\\\p{NoSuch}\")", "invalid character property name {NoSuch}",
  ) else {
    fail("expected jq invalid character property error")
  }
  guard contains_error("test(\"\\\\1\")", "invalid backref number/name") else {
    fail("expected jq invalid backref error")
  }
  guard contains_error(
    "test(\"*\")", "target of repeat operator is not specified",
  ) else {
    fail("expected jq repeat target error")
  }
  guard contains_error("test(\"[]\")", "empty char-class") else {
    fail("expected jq empty char-class error")
  }
  guard contains_error("test(\"[^]\")", "empty char-class") else {
    fail("expected jq empty negated char-class error")
  }
  guard contains_error(
    "test(\"\\\\p{}\")", "invalid character property name {}",
  ) else {
    fail("expected jq empty property name error")
  }
  guard contains_error(
    "test(\"\\\\p{\")", "end pattern with unmatched parenthesis",
  ) else {
    fail("expected jq unclosed property error")
  }
  guard contains_error(
    "test(\"(?<x>a)\\\\k<no>\")", "undefined name <no> reference",
  ) else {
    fail("expected jq undefined name reference error")
  }
  guard contains_error("test(\"(?<x>a)\\\\k<x\")", "invalid group name <x>") else {
    fail("expected jq invalid group name error")
  }
  guard contains_error("test(\"\\\\o{8}\")", "too long wide-char value") else {
    fail("expected jq wide-char error")
  }
  guard contains_error("test(\"a{100001}\")", "too big number for repeat range") else {
    fail("expected jq repeat bound error")
  }
  guard contains_error("test(\"(?<x>a)(?(<x>+0)b|c)\")", "end pattern in group") else {
    fail("expected jq conditional end pattern error")
  }
  guard contains_error("test(\"(a)(?(+1)b|c)\")", "invalid backref number/name") else {
    fail("expected jq conditional invalid backref error")
  }
  guard contains_error(
    "test(\"(a)(?(<x>b|c)\")", "undefined name <x> reference",
  ) else {
    fail("expected jq conditional undefined name error")
  }
  guard contains_error("test(\"\\\\k<+>\")", "invalid group name <+>") else {
    fail("expected jq invalid relative group name error")
  }
}
