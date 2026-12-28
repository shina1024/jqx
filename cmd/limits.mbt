///|
/// Native CLI call-depth cap. jq's practical recursion depth is much higher
/// than the shared library default, so the CLI raises the budget to the
/// largest value its reserved thread stack can safely hold.
let cli_max_call_depth_cap : Int32 = 21000

///|
/// Conservative native stack usage per recursive evaluator call. Debug builds
/// use roughly 75 KiB per non-tail call, so keep a wider safety margin.
let cli_stack_kb_per_call : Int32 = 96

///|
fn cli_max_call_depth() -> Int32 {
  let stack_mb = cli_current_stack_mb()
  if stack_mb <= 0 {
    return @lib.DEFAULT_MAX_CALL_DEPTH
  }
  let depth = stack_mb * 1024 / cli_stack_kb_per_call
  if depth <= 0 {
    1
  } else if depth > cli_max_call_depth_cap {
    cli_max_call_depth_cap
  } else {
    depth
  }
}
