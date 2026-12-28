///|
extern "C" fn run_with_large_stack_ffi(
  call_closure : FuncRef[(() -> Int32) -> Int32],
  closure : () -> Int32,
) -> Int32 = "jqx_run_with_large_stack"

///|
extern "C" fn cli_current_stack_mb_ffi() -> Int32 = "jqx_current_stack_mb"

///|
fn run_with_large_stack(f : () -> Int32) -> Int32 {
  run_with_large_stack_ffi(fn(callback) { callback() }, f)
}

///|
fn cli_current_stack_mb() -> Int32 {
  cli_current_stack_mb_ffi()
}
