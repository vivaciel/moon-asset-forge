///|
fn read(file : String) -> Json raise {
  @json.parse(@fs.read_file_to_string(file), reject_duplicate_keys=true) catch {
    err => raise @core.Invalid(file + ": " + err.to_string())
  }
}

///|
fn discover() -> @recipe.Project raise {
  let project = @recipe.Project::new()
  for dir in ["project", "examples"] {
    if !@fs.path_exists(dir) {
      continue
    }
    let files = @fs.read_dir(dir).to_owned()
    files.sort()
    for file in files {
      guard file.strip_suffix(".json") is Some(name) else { continue }
      let path = dir + "/" + file
      if @fs.is_file(path) {
        project.add(read(path), name.to_owned(), path)
      }
    }
  }
  project
}

///|
fn load_recipe(path : String) -> Json raise {
  let doc = read(path)
  if doc is Object(m) && m.get("assets") is Some(Array(items)) {
    if m.contains("namespace") || m.contains("about") || m.contains("version") {
      return discover().expand(doc)
    }
    for item in items {
      if item is Object(a) && a.contains("ref") {
        return discover().expand(doc)
      }
    }
  }
  doc
}
