///|
// Source under test: core/filter_introspection.mbt

///|
test "filter_reads_input tracks unshadowed input builtins" {
  @debug.assert_eq(@core.filter_reads_input(compile(".").filter()), false)
  @debug.assert_eq(@core.filter_reads_input(compile("input").filter()), true)
  @debug.assert_eq(@core.filter_reads_input(compile("inputs").filter()), true)
  @debug.assert_eq(
    @core.filter_reads_input(compile("def input: 1; input").filter()),
    false,
  )
  @debug.assert_eq(
    @core.filter_reads_input(
      compile("def f(input): first(input); f(3)").filter(),
    ),
    false,
  )
  @debug.assert_eq(
    @core.filter_reads_input(compile("def f: input; f").filter()),
    true,
  )
}

///|
test "compiled filter caches input analysis at compile time" {
  @debug.assert_eq(compile(".").reads_input(), false)
  @debug.assert_eq(compile("input").reads_input(), true)
  @debug.assert_eq(compile("def input: 1; input").reads_input(), false)
}
