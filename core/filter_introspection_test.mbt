///|
// Source under test: core/filter_introspection.mbt

///|
test "filter_reads_input tracks unshadowed input builtins" {
  @debug.assert_eq(@core.filter_reads_input(compile(".")), false)
  @debug.assert_eq(@core.filter_reads_input(compile("input")), true)
  @debug.assert_eq(@core.filter_reads_input(compile("inputs")), true)
  @debug.assert_eq(
    @core.filter_reads_input(compile("def input: 1; input")),
    false,
  )
  @debug.assert_eq(
    @core.filter_reads_input(compile("def f(input): first(input); f(3)")),
    false,
  )
  @debug.assert_eq(@core.filter_reads_input(compile("def f: input; f")), true)
}
