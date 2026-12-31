///|
fn read(file : String) -> Json raise {
  let data = portable("data", file)
  @json.parse(
    if data == "" {
      @fs.read_file_to_string(file)
    } else {
      data
    },
    reject_duplicate_keys=true,
  ) catch {
    err => raise @core.Invalid(file + ": " + err.to_string())
  }
}

///|
const INDEX = "forge.index.json"

///|
/// Only accept explicit, project-relative files. Check each component before
/// following the next one so a symlink cannot redirect a registered folder.
fn indexed_file(path : String, at : String) -> Bool raise {
  if !path.has_suffix(".json") ||
    path.contains_any(chars=":\\\u0000") ||
    path == INDEX ||
    path.split("/").any(s => s == "" || s == "." || s == "..") {
    raise @core.Invalid(
      at + ": expected relative .json recipe path, got " + path,
    )
  }
  let mut prefix = ""
  for segment in path.split("/") {
    prefix = prefix + segment.to_owned()
    if !@fs.path_exists(prefix) {
      return false
    }
    let expected = if prefix == path { @fs.Regular } else { @fs.Directory }
    if @fs.kind(prefix, follow_symlink=false) != expected {
      raise @core.Invalid(
        at + ": expected regular file without symlinks: " + path,
      )
    }
    prefix += "/"
  }
  true
}

///|
fn local_project(missing? : Array[String]) -> @recipe.Project raise {
  let project = @recipe.Project::new()
  let seen : Map[String, Bool] = Map([])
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
        seen[path] = true
      }
    }
  }
  if !@fs.path_exists(INDEX) {
    return project
  }
  if @fs.kind(INDEX, follow_symlink=false) != @fs.Regular {
    raise @core.Invalid(INDEX + ": expected a regular file")
  }
  guard read(INDEX) is Object(doc) &&
    doc.get("recipes") is Some(Array(files)) &&
    doc.length() == 1 else {
    raise @core.Invalid(
      INDEX + ": expected only a recipes array of relative .json paths",
    )
  }
  for i, item in files {
    let at = INDEX + ".recipes[\{i}]"
    guard item is String(path) else {
      raise @core.Invalid(at + ": expected relative .json recipe path")
    }
    if seen.contains(path) {
      raise @core.Invalid(at + ": duplicate recipe path " + path)
    }
    seen[path] = true
    if !indexed_file(path, at) {
      // An unselected zone may be absent. Exact references still have to
      // resolve, and full catalog queries report stale registrations.
      if missing is Some(skipped) {
        skipped.push(path)
        continue
      }
      raise @core.Invalid(at + ": missing recipe " + path)
    }
    let file = path.rev_after("/").map(s => s.to_owned()).unwrap_or(path)
    let name = file.strip_suffix(".json").unwrap().to_owned()
    project.add(read(path), name, path)
  }
  project
}

///|
fn load_recipe(path : String, draft~ : Bool = false) -> Json raise {
  expand_recipe(read(path), draft~)
}

///|
fn input_project(input : Json) -> @recipe.Project raise {
  fn linked(item : Json) -> Bool {
    item is Object(p) && p.contains("ref")
  }
  if input is Object(m) &&
    (
      (m.get("assets") is Some(Array(items)) && items.any(linked)) ||
      (m.get("parts") is Some(Object(parts)) && parts.values().any(linked))
    ) {
    return discover(missing=[])
  }
  @recipe.Project::new()
}

///|
/// Keep the original drawing for saving, and a regular recipe with live
/// references for focus, freeze, composition and placement inspection.
fn recipe_input(
  input : Json,
  book : @core.Catalog,
  project? : @recipe.Project,
) -> Json raise {
  if input is Object(m) && m.contains("repeat") && m.contains("parts") {
    let index = if project is Some(index) {
      index
    } else {
      input_project(input)
    }
    return index.sketch(input, book)
  }
  @recipe.recipe_source(input)
}

///|
fn expand_recipe(input : Json, draft~ : Bool = false) -> Json raise {
  // Plain builds can resolve the draft once, after expanding live refs.
  let doc = @recipe.recipe_source(input, draft~)
  if doc is Object(m) && m.get("assets") is Some(Array(items)) {
    if m.contains("namespace") ||
      m.contains("about") ||
      m.contains("version") ||
      items.any(item => item is Object(a) && a.contains("ref")) {
      let missing = []
      let project = discover(missing~)
      return project.expand(doc) catch {
        @core.Invalid(msg) if !missing.is_empty() =>
          raise @core.Invalid(
            msg +
            " (missing files in " +
            INDEX +
            ": " +
            missing.join(", ") +
            ")",
          )
        err => raise err
      }
    }
  }
  doc
}

///|
fn find_hits(
  scene : @recipe.Scene,
  query : String,
  exact : Bool,
  raw : Json,
  book : @core.Catalog,
  frame~ : @core.Transform = @core.at(0, 0, 0),
) -> Array[Json] raise {
  let hits = scene.find(query, frame~, exact~)
  if exact && hits is [Object(hit)] {
    hit["trace"] = scene.explain(query, raw, book)
  }
  hits
}
