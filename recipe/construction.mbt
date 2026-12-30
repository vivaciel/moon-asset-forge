///|
/// Include reachable SDK children as well as explicitly declared algorithms.
/// A registration is a code requirement, never an executable payload.
pub fn Project::save_construction(
  self : Project,
  input : Json,
  key : String,
  book : @forge.Catalog,
  about~ : Json = Json::empty_object(),
) -> Json raise {
  let meta = method_meta(about, key)
  let source = obj(input, key, "")
  let recipe = self.expand(input)
  let doc = obj(recipe, key, "")
  let original = build(recipe, book)
  let detached = build(Project::new().expand(recipe), book)
  let a = original.pack()
  let b = detached.pack()
  if a.manifest != b.manifest ||
    a.meshes != b.meshes ||
    original.layout() != detached.layout() {
    raise @forge.Invalid(key + ": standalone build changed layout or pack")
  }
  let refs : Obj = Map([])
  for v in arr(source, "assets", key) {
    let row = obj(v, key, "")
    if row.get("ref") is Some(link) {
      refs[identifier(row, key)] = link
    }
  }
  let requires : Obj = Map([])
  fn require_code(name : String) -> Unit raise {
    if requires.contains(name) {
      return
    }
    let e = @forge.lookup(book, name, key)
    requires[name] = match e.algorithm {
      Component(path, _) | Spatial(path, _, _) => Json::string(path)
      _ => Json::string("catalog")
    }
  }
  let assets = []
  let sweeps = []
  let surfaces = []
  let mounts = []
  fn inspect(v : Json, prefix : String) -> Unit raise {
    let row = obj(v, key, "")
    if row.get("rule") is Some(String(name)) {
      require_code(name)
    }
    if row.get("mount") is Some(String(host)) {
      mounts.push(prefix + identifier(row, key) + "->" + host)
    } else if row.get("at") is Some(String(target)) {
      mounts.push(prefix + identifier(row, key) + "->" + target)
    }
  }
  for v in arr(doc, "assets", key) {
    let row = obj(v, key, "")
    let id = identifier(row, key)
    assets.push(id)
    if row.get("source") is Some(String(name)) {
      require_code(name)
      if name == "forge/sweep@1" {
        sweeps.push(id)
      } else if name == "forge/surface@1" {
        surfaces.push(id)
      }
    }
    if row.contains("children") {
      for child in arr(row, "children", key) {
        inspect(child, id + "/")
      }
    }
  }
  for v in arr(doc, "scene", key) {
    inspect(v, "")
  }
  for node in original.nodes {
    if node.part is Some(part) {
      require_code(part.source)
    }
  }
  if !meta.contains("purpose") {
    meta["purpose"] = Json::string("可改构造方法 " + key)
  }
  meta["mode"] = "construction"
  meta["tool"] = "vivaciel/moon_asset_forge@0.1.0 + forge-construction@1"
  meta["seed"] = value(doc, "seed")
  meta["edits"] = Json::number(original.overrides.length().to_double())
  meta["requires"] = Json::array(requires.keys().map(Json::string).collect())
  meta["verified"] = "standalone layout + pack at save, external resources unchecked"
  let inputs : Obj = { "assets": assets, "sweeps": sweeps, "mounts": mounts }
  if !surfaces.is_empty() {
    inputs["surfaces"] = Json::array(surfaces.map(Json::string))
  }
  {
    "format": "forge-construction@1",
    "info": Json::object(meta),
    "plan": recipe,
    "dependencies": {
      "refs": Json::object(refs),
      "code": Json::object(requires),
    },
    "inputs": Json::object(inputs),
  }
}

///|
/// Reuse the adoption guards when carrying explicit local edits through a
/// recipe patch. A caller can explicitly supply a replacement edits array.
fn Project::construction_edits(
  self : Project,
  original : Obj,
  data : Obj,
  book : @forge.Catalog,
) -> Json raise {
  let bare = original.copy()
  bare.remove("edits")
  data.remove("edits")
  let snapshot = self.capture_recipe(
    Json::object(bare),
    Json::object(original),
    book,
  )
  let input = Json::object(data)
  let changes = validate_preservation(obj(snapshot, "snapshot", ""))
  let mut mounted = false
  for change in changes {
    let row = obj(change, "change", "")
    if mount_index(arr(params(row, "before", "change"), "binding", "change"))
      is Some(_) {
      mounted = true
    }
  }
  let checked = if mounted {
    align_mount([snapshot], self.mount_facts([snapshot], input, book))[0]
  } else {
    snapshot
  }
  let (merged, report) = self.preserve_recipe(checked, input, book)
  let issues = arr(obj(report, "report", ""), "issues", "report")
  if !issues.is_empty() {
    raise @forge.Invalid(
      "construction edit conflict " +
      issues[0].stringify(escape_slash=false) +
      ". Inspect --plan and supply explicit edits to replace",
    )
  }
  merged
}

///|
pub fn Project::use_construction(
  self : Project,
  saved : Json,
  changes : Json,
  book : @forge.Catalog,
) -> (Json, Scene) raise {
  let record = obj(saved, "method", "format info plan dependencies inputs")
  guard record.get("format") == Some("forge-construction@1") &&
    record.get("plan") is Some(Object(original)) else {
    raise @forge.Invalid("unknown construction version")
  }
  let info = params(record, "info", "method")
  let key = str(info, "id", "method")
  let codes = params(params(record, "dependencies", key), "code", key)
  for code in arr(info, "requires", key) {
    guard code is String(id) && codes.get(id) is Some(String(path)) else {
      raise @forge.Invalid(key + ": bad code dependency")
    }
    let e = @forge.lookup(
      book,
      id,
      key +
      ".requires (" +
      path +
      ", register in project/catalog.mbt then rebuild)",
    )
    match e.algorithm {
      Component(current, _) | Spatial(current, _, _) if current != path =>
        raise @forge.Invalid(
          id + ": different implementation, expected " + path,
        )
      _ => ()
    }
  }
  let patch = obj(changes, key, "assets scene spaces seed edits").copy()
  let data = original.copy()
  for field, v in patch {
    match field {
      "assets" | "scene" | "spaces" =>
        data[field] = Json::array(
          method_rows(arr(original, field, key), obj(v, field, ""), field),
        )
      _ => data[field] = v
    }
  }
  let input = if !patch.is_empty() &&
    !patch.contains("edits") &&
    original.get("edits") is Some(Array(edits)) &&
    !edits.is_empty() {
    self.construction_edits(original, data, book)
  } else {
    Json::object(data)
  }
  (input, build(self.expand(input), book))
}
