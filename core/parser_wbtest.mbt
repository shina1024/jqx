///|
// Source under test: core/parser.mbt

///|
test "parse qualified callable names" {
  inspect(
    parse_filter_ast("foo::bar"),
    content=(
      #|Builtin("foo::bar")
    ),
  )
  inspect(
    parse_filter_ast("foo::bar(1)"),
    content=(
      #|Call("foo::bar", [Literal(Number(1, None))])
    ),
  )
  inspect(
    parse_filter_ast("a::b::c"),
    content=(
      #|Builtin("a::b::c")
    ),
  )
}
