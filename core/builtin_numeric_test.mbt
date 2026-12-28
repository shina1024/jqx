///|
// Source under test: core/builtin_numeric.mbt, core/builtin_range.mbt,
// core/builtin_numeric_nullary.mbt

///|
test "jq 1.8.2 range zero and NaN steps produce empty streams" {
  @debug.assert_eq(must_run_json_text("[range(0;10;0)]", "null"), ["[]"])
  @debug.assert_eq(must_run_json_text("[range(10;0;-0)]", "null"), ["[]"])
  @debug.assert_eq(must_run_json_text("[range(0;10;nan)]", "null"), ["[]"])
}

///|
test "jq 1.8.2 range numeric bound errors use the released diagnostic" {
  @debug.assert_eq(must_run_json_text("try range(.) catch .", "null"), [
    "\"Range bounds must be numeric\"",
  ])
  @debug.assert_eq(must_run_json_text("try range(0;\"\") catch .", "null"), [
    "\"Range bounds must be numeric\"",
  ])
}

///|
test "jq 1.8.2 range emits a value before an invalid step addition" {
  @debug.assert_eq(must_run_json_text("try range(0;1;[]) catch .", "null"), [
    "0", "\"number (0) and array ([]) cannot be added\"",
  ])
  @debug.assert_eq(must_run_json_text("try [range(0;1;[])] catch .", "null"), [
    "\"number (0) and array ([]) cannot be added\"",
  ])
}

///|
test "jq 1.8.2 range with three arguments uses JSON comparison and addition" {
  @debug.assert_eq(must_run_json_text("[range(null;3;1)]", "null"), [
    "[null,1,2]",
  ])
  @debug.assert_eq(must_run_json_text("[range(0;null;1)]", "null"), ["[]"])
  @debug.assert_eq(must_run_json_text("[range(\"x\";3;1)]", "null"), ["[]"])
  @debug.assert_eq(must_run_json_text("[range(0;0;[])]", "null"), ["[]"])
  @debug.assert_eq(must_run_json_text("[range(0;3;null)]", "null"), ["[]"])
  @debug.assert_eq(must_run_json_text("[range(0;-10;-3)]", "null"), [
    "[0,-3,-6,-9]",
  ])
}

///|
test "finites emits only finite numbers and preserves their representation" {
  @debug.assert_eq(
    must_run_json_text(
      "[.[], nan, infinite, -infinite | finites]", "[null,true,{},[],\"2\",0,-1.5,9007199254740993]",
    ),
    ["[0,-1.5,9007199254740993]"],
  )
}

///|
test "out-of-range epoch seconds produce catchable datetime errors" {
  @debug.assert_eq(
    must_run_json_text(
      (
        #|[(1e20, -1e20, infinite, -infinite, nan, 9223372036854775808,
        #|  18446744073709551616, -18446744073709551616)
        #| | (try gmtime catch ., try localtime catch .,
        #|    try strftime("%Y") catch ., try strflocaltime("%Y") catch .)]
        #| | length == 32 and all(. == "error converting number of seconds since epoch to datetime")
      ),
      "null",
    ),
    ["true"],
  )
}

///|
// jq master fix 6aeafff056a988c20672ac1359b2beea13fb9315, after jq 1.8.2.
// Lock intended outputs independently of the narrowly declared oracle exceptions.
test "gmtime floors negative fractional timestamps as fixed upstream does" {
  @debug.assert_eq(must_run_json_text("gmtime", "-1.25"), [
    "[1969,11,31,23,59,58.75,3,364]",
  ])
  @debug.assert_eq(
    must_run_json_text("map(gmtime) | . == sort", "[-1.5,-1,-0.5,0,0.5,1,1.5]"),
    ["true"],
  )
}

///|
test "upstream mktime accepts timestamps immediately before the Unix epoch" {
  @debug.assert_eq(
    must_run_json_text("[-3,-2,-1,0,1 | gmtime | mktime]", "null"),
    ["[-3,-2,-1,0,1]"],
  )
  @debug.assert_eq(
    must_run_json_text("[1970,0,0,23,59,59,0,0] | mktime", "null"),
    ["-1"],
  )
}

///|
test "upstream mktime carries broken-down time fields" {
  // Upstream #3733; jq 1.8.2 clamps fields instead of carrying them.
  @debug.assert_eq(
    must_run_json_text(
      "[.[] | try mktime catch .]", "[[2015,0,1,0,0,3e9,3,0],[2100,0,1,0,0,-3e9,5,0],[1e10,0,1,0,0,0,0,0],[2015,0,1,0,0,86400,3,0]]",
    ),
    [
      "[4420070400,1102444800,\"mktime requires parsed datetime inputs\",1420156800]",
    ],
  )
  @debug.assert_eq(
    must_run_json_text(
      "1420070400 | gmtime | .[5] += 3e9 | mktime | todate", "null",
    ),
    ["\"2110-01-25T05:20:00Z\""],
  )
  @debug.assert_eq(
    must_run_json_text("[-5877985,0,2147625901,0,0,0,0,0] | mktime", "null"),
    ["1420070400"],
  )
}

///|
test "upstream strptime defaults missing date fields to January first 1900" {
  // Upstream #3679; jq 1.8.2 defaults to day zero instead.
  @debug.assert_eq(
    must_run_json_text(
      "[(\"2024-06\" | strptime(\"%Y-%m\")), (\"2024\" | strptime(\"%Y\")) | ., todate]",
      "null",
    ),
    [
      "[[2024,5,1,0,0,0,6,152],\"2024-06-01T00:00:00Z\",[2024,0,1,0,0,0,1,0],\"2024-01-01T00:00:00Z\"]",
    ],
  )
  @debug.assert_eq(
    must_run_json_text("\"10:15\" | strptime(\"%H:%M\")", "null"),
    ["[1900,0,1,10,15,0,1,0]"],
  )
  @debug.assert_eq(
    must_run_json_text("strptime(\"%Y-%m-%d\")", "\"1900-02-28\""),
    ["[1900,1,28,0,0,0,3,58]"],
  )
  @debug.assert_eq(
    must_run_json_text(
      "[\"2024-13\",\"2024-\",\"2024-06x\"] | map(try strptime(\"%Y-%m\") catch \"ERR\")",
      "null",
    ),
    ["[\"ERR\",\"ERR\",\"ERR\"]"],
  )
  @debug.assert_eq(
    must_run_json_text(
      "[\"24:15\",\"10:60\"] | map(try strptime(\"%H:%M\") catch \"ERR\")", "null",
    ),
    ["[\"ERR\",\"ERR\"]"],
  )
  @debug.assert_eq(
    must_run_json_text("try strptime(\"%Y-%m\") catch .", "\"2024-13\""),
    ["\"date \\\"2024-13\\\" does not match format \\\"%Y-%m\\\"\""],
  )
}

///|
test "jq 1.8.2 fromdateiso8601 parses UTC dates and normalizes calendar overflow" {
  @debug.assert_eq(
    must_run_json_text("fromdateiso8601", "\"2015-03-05T23:51:47Z\""),
    ["1425599507"],
  )
  @debug.assert_eq(
    must_run_json_text("fromdateiso8601", "\"2015-02-30T00:00:00Z\""),
    ["1425254400"],
  )
  @debug.assert_eq(
    must_run_json_text("fromdateiso8601", "\"2015-03-05T23:51:60Z\""),
    ["1425599520"],
  )
  @debug.assert_eq(
    must_run_json_text("fromdateiso8601", "\"2015-3-5T3:1:7Z\""),
    ["1425524467"],
  )
  @debug.assert_eq(
    must_run_json_text("fromdateiso8601", "\"2015-03-05T23:51:47Z trailing\""),
    ["1425599507"],
  )
  @debug.assert_eq(must_run_json_text("fromdate", "\"2015-02-30T00:00:00Z\""), [
    "1425254400",
  ])
}

///|
test "jq 1.8.2 fromdateiso8601 rejects unsupported inputs with jq errors" {
  @debug.assert_eq(
    must_run_json_text(
      "try fromdateiso8601 catch .", "\"2015-03-05T23:51:47+00:00\"",
    ),
    [
      "\"date \\\"2015-03-05T23:51:47+00:00\\\" does not match format \\\"%Y-%m-%dT%H:%M:%SZ\\\"\"",
    ],
  )
  @debug.assert_eq(must_run_json_text("try fromdateiso8601 catch .", "null"), [
    "\"strptime/1 requires string inputs and arguments\"",
  ])
  @debug.assert_eq(must_run_json_text("try fromdate catch .", "\"bad\""), [
    "\"date \\\"bad\\\" does not match format \\\"%Y-%m-%dT%H:%M:%SZ\\\"\"",
  ])
}

///|
test "upstream fromdateiso8601 rejects surrounding whitespace" {
  @debug.assert_eq(
    must_run_json_text(
      "[(\" 2015-03-05T23:51:47Z\", \"2015-03-05T23:51:47Z \") | try fromdateiso8601 catch \"ERR\"]",
      "null",
    ),
    ["[\"ERR\",\"ERR\"]"],
  )
}

///|
test "upstream strftime reports an oversized formatted result" {
  @debug.assert_eq(
    must_run_json_text("try strftime(\"%Y\" * 50) catch .", "0"),
    ["\"strftime/1: result too long\""],
  )
  @debug.assert_eq(
    must_run_json_text(
      "try strflocaltime(\"%Y\" * 50) catch .", "[2015,2,5,23,51,47,4,63]",
    ),
    ["\"strflocaltime/1: result too long\""],
  )
}

///|
test "jq 1.8.2 todate aliases format timestamps and parsed datetime arrays" {
  @debug.assert_eq(must_run_json_text("todate", "1425599507"), [
    "\"2015-03-05T23:51:47Z\"",
  ])
  @debug.assert_eq(must_run_json_text("todateiso8601", "1425599507.5"), [
    "\"2015-03-05T23:51:47Z\"",
  ])
  @debug.assert_eq(must_run_json_text("todate", "4102444800"), [
    "\"2100-01-01T00:00:00Z\"",
  ])
  @debug.assert_eq(must_run_json_text("todate", "-1"), [
    "\"1969-12-31T23:59:59Z\"",
  ])
  @debug.assert_eq(must_run_json_text("todate", "[2015,2,5,23,51,47,4,63]"), [
    "\"2015-03-05T23:51:47Z\"",
  ])
  @debug.assert_eq(
    must_run_json_text("fromdateiso8601 | todate", "\"2015-06-30T23:59:60Z\""),
    ["\"2015-07-01T00:00:00Z\""],
  )
}

///|
test "jq 1.8.2 todate aliases retain strftime input errors" {
  @debug.assert_eq(must_run_json_text("try todate catch .", "null"), [
    "\"strftime/1 requires parsed datetime inputs\"",
  ])
  @debug.assert_eq(must_run_json_text("try todateiso8601 catch .", "\"x\""), [
    "\"strftime/1 requires parsed datetime inputs\"",
  ])
  @debug.assert_eq(
    must_run_json_text(
      "builtins | map(select(. == \"todate/0\" or . == \"todateiso8601/0\")) | sort",
      "null",
    ),
    ["[\"todate/0\",\"todateiso8601/0\"]"],
  )
}

///|
test "strftime supports C-locale datetime directives without native fallback" {
  @debug.assert_eq(
    must_run_json_text(
      (
        #|0 | strftime("%a|%A|%b|%B|%h|%c|%C|%d|%D|%e|%F|%g|%G")
      ),
      "null",
    ),
    [
      "\"Thu|Thursday|Jan|January|Jan|Thu Jan  1 00:00:00 1970|19|01|01/01/70| 1|1970-01-01|70|1970\"",
    ],
  )
  @debug.assert_eq(
    must_run_json_text(
      (
        #|0 | strftime("%H|%I|%j|%k|%l|%m|%M|%p|%P|%r|%R|%s|%S|%T|%u|%U|%V|%w|%W|%x|%X|%y|%Y")
      ),
      "null",
    ),
    [
      "\"00|12|001| 0|12|01|00|AM|am|12:00:00 AM|00:00|0|00|00:00:00|4|00|01|4|00|01/01/70|00:00:00|70|1970\"",
    ],
  )
  @debug.assert_eq(
    must_run_json_text(
      (
        #|0 | strftime("%z|%Z|%%|%Q|%|%E|%O|%Ec|%Od|%OY")
      ),
      "null",
    ),
    ["\"+0000|GMT|%|%Q|%|%E|%O|Thu Jan  1 00:00:00 1970|01|%OY\""],
  )
}

///|
test "strftime normalizes datetime arrays like jq timegm" {
  @debug.assert_eq(
    must_run_json_text(
      (
        #|[[2015], [2015,2], [2015,2,0], [2015,13,1], [2015,1,31], [2015,0,1,25,0,0]]
        #|| map(strftime("%Y-%m-%d %H:%M:%S %u %j"))
      ),
      "null",
    ),
    [
      "[\"2014-12-31 00:00:00 3 365\",\"2015-02-28 00:00:00 6 059\",\"2015-02-28 00:00:00 6 059\",\"2016-02-01 00:00:00 1 032\",\"2015-03-03 00:00:00 2 062\",\"2015-01-02 01:00:00 5 002\"]",
    ],
  )
}

///|
test "strptime parses composite, name, week, timezone, and epoch directives" {
  @debug.assert_eq(
    must_run_json_text(
      (
        #|[
        #|  ("2015-3-5" | strptime("%F")),
        #|  ("23:51:47" | strptime("%T")),
        #|  ("03/05/15" | strptime("%D")),
        #|  ("11:51:47 PM" | strptime("%r")),
        #|  ("Thu Mar  5 23:51:47 2015" | strptime("%c"))
        #|]
      ),
      "null",
    ),
    [
      "[[2015,2,5,0,0,0,4,63],[1900,0,1,23,51,47,1,0],[2015,2,5,0,0,0,4,63],[1900,0,1,23,51,47,1,0],[2015,2,5,23,51,47,4,63]]",
    ],
  )
  @debug.assert_eq(
    must_run_json_text(
      (
        #|[
        #|  ("Thursday" | strptime("%A")),
        #|  ("Mar" | strptime("%B")),
        #|  ("2015 064" | strptime("%Y %j")),
        #|  ("2015 09 4" | strptime("%Y %U %u")),
        #|  ("2015 09 4" | strptime("%Y %W %u")),
        #|  ("2015-W10-4" | strptime("%G-W%V-%u")),
        #|  (" 5" | strptime("%e")),
        #|  (" 3" | strptime("%k")),
        #|  ("12 PM" | strptime("%I %p")),
        #|  ("12" | strptime("%I")),
        #|  ("1425599507" | strptime("%s")),
        #|  ("+09:00" | strptime("%z")),
        #|  ("UTC" | strptime("%Z"))
        #|]
      ),
      "null",
    ),
    [
      "[[1900,0,1,0,0,0,4,0],[1900,2,1,0,0,0,4,59],[2015,2,5,0,0,0,4,63],[2015,2,5,0,0,0,4,63],[2015,2,5,0,0,0,4,63],[1900,0,1,0,0,0,4,0],[1900,0,5,0,0,0,5,4],[1900,0,1,3,0,0,1,0],[1900,0,1,12,0,0,1,0],[1900,0,1,0,0,0,1,0],[2015,2,5,23,51,47,4,63],[1900,0,1,0,0,0,1,0],[1900,0,1,0,0,0,1,0]]",
    ],
  )
  @debug.assert_eq(
    must_run_json_text(
      (
        #|[
        #|  ("2015   " | strptime("%Y")),
        #|  ("2015-03-05  trailing" | strptime("%Y-%m-%d")),
        #|  ("2015-02-30T00:00:00Z" | strptime("%Y-%m-%dT%H:%M:%SZ")),
        #|  ("2015-03-05T23:51:60Z" | strptime("%Y-%m-%dT%H:%M:%SZ"))
        #|]
      ),
      "null",
    ),
    [
      "[[2015,0,1,0,0,0,4,0,\"   \"],[2015,2,5,0,0,0,4,63,\"  trailing\"],[2015,1,30,0,0,0,1,60],[2015,2,5,23,51,60,4,63]]",
    ],
  )
}

///|
test "strflocaltime and strptime %s use the host timezone offset" {
  let host = RuntimeHost::default().with_local_datetime(fn(_seconds) {
    Some(
      LocalDateTime::new(
        year=1970,
        month=1,
        day=1,
        hour=9,
        minute=0,
        second=0.0,
        day_of_week=4,
        day_of_year=0,
        zone_name="JST",
      ),
    )
  })
  let out = execute_with_host(
    compile(
      "[strftime(\"%s %z %Z\"), strflocaltime(\"%Y-%m-%d %H:%M:%S %z %Z %s\"), (\"0\" | strptime(\"%s\"))]",
    ),
    Value::number(0.0),
    host,
  ) catch {
    err => fail("execute_with_host failed: " + err.to_string())
  }
  @debug.assert_eq(out, [
    Value::array([
      Value::string("-32400 +0000 GMT"),
      Value::string("1970-01-01 09:00:00 +0900 JST 0"),
      Value::array([
        Value::number(1970.0),
        Value::number(0.0),
        Value::number(1.0),
        Value::number(9.0),
        Value::number(0.0),
        Value::number(0.0),
        Value::number(4.0),
        Value::number(0.0),
      ]),
    ]),
  ])
}
