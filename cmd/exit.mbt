///|
priv enum CliFaultKind {
  Usage
  Compile
  Runtime
  Parse
  Io
  Halt(Int32)
}

///|
let cli_exit_ok : Int32 = 0

///|
let cli_exit_false_or_null : Int32 = 1

///|
let cli_exit_no_output : Int32 = 4

///|
/// One place for jq's process exit status contract. `Halt` carries the
/// filter-requested status directly; all other faults map by kind.
fn cli_fault_exit_code(kind : CliFaultKind) -> Int32 {
  match kind {
    Usage => 2
    Compile => 3
    Runtime | Parse => 5
    Io => 2
    Halt(code) => code
  }
}

///|
fn cli_eval_error_fault(err : @lib.EvalError) -> CliFaultKind {
  match err {
    HaltSignal(code, _, _) => Halt(code)
    _ => Runtime
  }
}

///|
fn jqx_exit(code : Int32) -> Unit {
  jqx_exit_internal(code)
}
