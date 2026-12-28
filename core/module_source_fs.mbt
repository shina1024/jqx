///|
priv struct ModuleFileSource {
  source : String
  directory : String
  path : String
}

///|
fn module_path_is_separator(ch : Char) -> Bool {
  ch == '/' || ch == '\\'
}

///|
fn module_path_is_drive_letter(ch : Char) -> Bool {
  (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')
}

///|
fn module_path_is_absolute(path : String) -> Bool {
  if path.length() == 0 {
    return false
  }
  let first = path.unsafe_get(0).to_int().unsafe_to_char()
  if module_path_is_separator(first) {
    return true
  }
  if path.length() >= 2 &&
    module_path_is_drive_letter(first) &&
    path.unsafe_get(1).to_int().unsafe_to_char() == ':' {
    return true
  }
  false
}

///|
fn module_path_last_separator(path : String) -> Int32 {
  let mut out = -1
  for i in 0..<path.length() {
    let ch = path.unsafe_get(i).to_int().unsafe_to_char()
    if module_path_is_separator(ch) {
      out = i
    }
  }
  out
}

///|
fn module_path_basename(path : String) -> String {
  let idx = module_path_last_separator(path)
  if idx < 0 {
    path
  } else if idx + 1 >= path.length() {
    ""
  } else {
    path.exact_view(start=idx + 1).to_owned()
  }
}

///|
fn module_path_parent(path : String) -> String {
  let idx = module_path_last_separator(path)
  if idx < 0 {
    "."
  } else if idx == 0 {
    path.exact_view(start=0, end=1).to_owned()
  } else {
    path.exact_view(start=0, end=idx).to_owned()
  }
}

///|
fn module_join_path(base : String, rel : String) -> String {
  if base.length() == 0 || base == "." {
    return rel
  }
  let last = base.unsafe_get(base.length() - 1).to_int().unsafe_to_char()
  if module_path_is_separator(last) {
    base + rel
  } else {
    base + "/" + rel
  }
}

///|
fn append_module_candidate_once(out : Array[String], path : String) -> Unit {
  if !out.contains(path) {
    out.push(path)
  }
}

///|
fn module_candidate_relative_paths(
  module_name : String,
  suffix : String,
) -> Array[String] {
  let out = []
  append_module_candidate_once(out, module_name + suffix)
  append_module_candidate_once(out, module_name + "/jq/main" + suffix)
  let base = module_path_basename(module_name)
  if base.length() > 0 {
    append_module_candidate_once(out, module_name + "/" + base + suffix)
  }
  out
}

///|
fn module_path_is_unc(path : String) -> Bool {
  path.length() >= 2 &&
  module_path_is_separator(path.unsafe_get(0).to_int().unsafe_to_char()) &&
  module_path_is_separator(path.unsafe_get(1).to_int().unsafe_to_char())
}

///|
fn module_candidate_paths(
  module_name : String,
  search_dirs : Array[String],
  suffix : String,
) -> Array[String] {
  let out = []
  if module_path_is_unc(module_name) {
    return out
  }
  let rel_paths = module_candidate_relative_paths(module_name, suffix)
  if module_path_is_absolute(module_name) {
    for rel in rel_paths {
      append_module_candidate_once(out, rel)
    }
    return out
  }
  for dir in search_dirs {
    for rel in rel_paths {
      append_module_candidate_once(out, module_join_path(dir, rel))
    }
  }
  out
}

///|
fn load_module_source_from_filesystem(
  module_name : String,
  search_dirs : Array[String],
  suffix : String,
) -> ModuleFileSource? {
  let candidates = module_candidate_paths(module_name, search_dirs, suffix)
  for path in candidates {
    match module_source_read_file(path) {
      Some(source) => {
        let resolved = match module_source_realpath(path) {
          Some(path) => path
          None => path
        }
        return Some({
          source,
          directory: module_path_parent(resolved),
          path: resolved,
        })
      }
      None => ()
    }
  }
  None
}

///|
/// Host module loader backed by the filesystem. Targets without filesystem
/// access resolve no modules, and callers can still register module sources
/// explicitly with `register_module_source`.
pub fn filesystem_module_loader() -> (String, Array[String]) -> ModuleSource? {
  fn(module_name : String, search_dirs : Array[String]) -> ModuleSource? {
    match load_module_source_from_filesystem(module_name, search_dirs, ".jq") {
      Some(file_source) =>
        Some(
          ModuleSource::new(
            source=file_source.source,
            directory=file_source.directory,
            path=file_source.path,
          ),
        )
      None => None
    }
  }
}

///|
/// Host data-module loader backed by the filesystem. Data imports resolve
/// `.json` files in the supplied search directories.
pub fn filesystem_data_loader() -> (String, Array[String]) -> ModuleSource? {
  fn(module_name : String, search_dirs : Array[String]) -> ModuleSource? {
    match
      load_module_source_from_filesystem(module_name, search_dirs, ".json") {
      Some(file_source) =>
        Some(
          ModuleSource::new(
            source=file_source.source,
            directory=file_source.directory,
            path=file_source.path,
          ),
        )
      None => None
    }
  }
}
