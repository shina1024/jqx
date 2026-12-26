///|
fn builtin_list() -> Array[Value] {
  let names = [
    "@base64/0", "@base64d/0", "@csv/0", "@html/0", "@json/0", "@sh/0", "@text/0",
    "@tsv/0", "@uri/0", "@urid/0", "abs/0", "add/0", "all/0", "any/0", "ascii_downcase/0",
    "ascii_upcase/0", "atan/0", "builtins/0", "capture/1", "capture/2", "combinations/0",
    "cos/0", "debug/0", "endswith/1", "env/0", "error/0", "error/1", "explode/0",
    "fabs/0", "finites/0", "first/0", "flatten/0", "floor/0", "from_entries/0", "fromdate/0",
    "fromdateiso8601/0", "fromjson/0", "gmtime/0", "group_by/1", "gsub/2", "gsub/3",
    "halt/0", "halt_error/0", "halt_error/1", "implode/0", "infinite/0", "input/0",
    "input_filename/0", "input_line_number/0", "inputs/0", "inside/1", "isfinite/0",
    "isinfinite/0", "isempty/0", "isnan/0", "join/1", "keys/0", "last/0", "length/0",
    "localtime/0", "log2/0", "ltrim/0", "map/1", "map_values/1", "match/1", "match/2",
    "max/0", "min/0", "mktime/0", "modulemeta/0", "nan/0", "now/0", "paths/0", "pow/2",
    "reverse/0", "round/0", "rtrim/0", "scan/1", "scan/2", "sin/0", "sort/0", "split/1",
    "split/2", "splits/1", "splits/2", "sqrt/0", "startswith/1", "strflocaltime/1",
    "strftime/1", "strptime/1", "sub/2", "sub/3", "test/1", "test/2", "to_entries/0",
    "toboolean/0", "todate/0", "todateiso8601/0", "tojson/0", "tonumber/0", "tostream/0",
    "tostring/0", "utf8bytelength/0", "transpose/0", "trim/0", "type/0", "unique/0",
    "until/2", "values/0", "walk/1", "while/2", "recurse/0", "recurse/1", "recurse/2",
  ]
  let out = []
  for name in names {
    out.push(Value::string(name))
  }
  out
}
