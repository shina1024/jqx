///|
// Source under test: core/json_ops.mbt, core/collection_ops.mbt, core/json_value.mbt, core/builtin_numeric_nullary.mbt

///|
test "modulo truncates operands to jq intmax semantics" {
  @debug.assert_eq(
    must_run_json_text(
      "[(5.5 % 2), (5 % 2.5), ((-5.5) % 2), (5.5 % (-2)), ((-5.5) % (-2)), (infinite % 3), (3 % infinite)]",
      "null",
    ),
    ["[1,1,-1,1,-1,1,3]"],
  )
  @debug.assert_eq(
    must_run_json_text(
      "[(-infinite % 3), (3 % -infinite), (infinite % -infinite), (-infinite % infinite), (infinite % infinite)]",
      "null",
    ),
    ["[-2,3,9223372036854776000,-1,0]"],
  )
  @debug.assert_eq(
    must_run_json_text("[(nan % 2), (2 % nan), (nan % 0)]", "null"),
    ["[null,null,null]"],
  )
}

///|
test "nan orders before numbers and is not equal to itself" {
  @debug.assert_eq(
    must_run_json_text(
      "[nan < 1, nan <= 1, nan > 1, nan >= 1, nan == nan, nan != nan]", "null",
    ),
    ["[true,true,false,false,false,true]"],
  )
  @debug.assert_eq(
    must_run_json_text("[nan, -infinite, -1, 0, 1, infinite] | sort", "null"),
    ["[null,-1.7976931348623157e+308,-1,0,1,1.7976931348623157e+308]"],
  )
  @debug.assert_eq(
    must_run_json_text(
      "nan as $x | [$x == $x, [$x] == [$x], ([$x] | . == .)]", "null",
    ),
    ["[false,false,true]"],
  )
  @debug.assert_eq(
    must_run_json_text("[[1,nan,0] | min, max, unique]", "null"),
    ["[null,1,[null,0,1]]"],
  )
}

///|
test "round uses half away from zero" {
  @debug.assert_eq(
    must_run_json_text(
      "[(-2.5), (-1.5), (-0.5), (0.5), (1.5), (2.5)] | map(round)", "null",
    ),
    ["[-3,-2,-1,1,2,3]"],
  )
  @debug.assert_eq(
    must_run_json_text(
      "[(nan | round), (infinite | round), (-infinite | round)]", "null",
    ),
    ["[null,1.7976931348623157e+308,-1.7976931348623157e+308]"],
  )
}

///|
test "arithmetic preserves IEEE negative zero" {
  @debug.assert_eq(
    must_run_json_text(
      "[0*-1, -1*0, 0/-1, 1/(-infinite), ((0*-1)+(0*-1)), ((0*-1)+0), ((0*-1)-(0))] | map(tojson)",
      "null",
    ),
    ["[\"-0\",\"-0\",\"-0\",\"-0\",\"-0\",\"0\",\"-0\"]"],
  )
}

///|
test "tonumber preserves numeric representation and rejects underscores" {
  @debug.assert_eq(
    must_run_json_text(
      "[\"1.0\",\"9007199254740993\",\"1.234567890123456789\",\"1e2\",\"123456789012345678901234567890\",\"-0\",\"-0.0\",\"01\",\"1.\",\".5\",\"nan\",\"Infinity\",\"-Infinity\"] | map(try tonumber catch \"ERR\")",
      "null",
    ),
    [
      "[1.0,9007199254740993,1.234567890123456789,1E+2,123456789012345678901234567890,-0,-0.0,1,1,0.5,null,1.7976931348623157e+308,-1.7976931348623157e+308]",
    ],
  )
  @debug.assert_eq(
    must_run_json_text(
      "[\"1_000\",\"1_0.5\",\"1e1_0\"] | map(try tonumber catch \"ERR\")", "null",
    ),
    ["[\"ERR\",\"ERR\",\"ERR\"]"],
  )
}
