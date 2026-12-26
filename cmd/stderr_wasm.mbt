///|
fn write_stderr_line_internal(line : String) -> Unit {
  println(line)
}

///|
fn write_stderr_chunk(line : String) -> Unit {
  if line.has_suffix("\n") {
    println(line.exact_view(end=line.length() - 1).to_owned())
  } else {
    println(line)
  }
}
