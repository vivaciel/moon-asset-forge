///|
/// File I/O belongs to the caller. Each document contributes a namespace.
priv struct Definition {
  raw : Obj
  exposed : Bool
  scope : String
  version : String
  origin : String
  purpose : String
  tags : Array[String]
}

///|
struct Project {
  entries : Map[String, Definition]
}

///|
pub fn Project::new() -> Project {
  { entries: Map([]), }
}

///|
fn part(s : String, at : String) -> String raise {
  if s == "" || s.contains_any(chars=":/@") {
    raise @forge.Invalid(at + ": invalid project name " + s)
  }
  s
}

///|
pub fn Project::add(
  self : Project,
  data : Json,
  default_name : String,
  origin : String,
) -> Unit raise {
  let doc = obj(recipe_source(data), origin, "")
  let scope = part(
    if doc.contains("namespace") {
      str(doc, "namespace", origin)
    } else {
      default_name
    },
    origin,
  )
  let version = part(
    if doc.contains("version") {
      str(doc, "version", origin)
    } else {
      "1"
    },
    origin,
  )
  let about = params(doc, "about", origin)
  // Metadata only. Leave validation of scene records to the actual build.
  let direct : Map[String, Bool] = Map([])
  for dep in child_assets({ "children": value(doc, "scene") }) {
    direct[dep] = true
  }
  if doc.get("refine") is Some(Array(swaps)) {
    for swap in swaps {
      if swap is Object(r) && r.get("use") is Some(String(name)) {
        direct[name] = true
      }
    }
  }
  let names : Map[String, Bool] = Map([])
  for i, j in arr(doc, "assets", origin) {
    let at = "\{origin}.assets[\{i}]"
    let raw = obj(j, at, "")
    let name = identifier(raw, at)
    let id = scope + ":" + name + "@" + version
    if self.entries.get(id) is Some(prev) {
      raise @forge.Invalid(at + ": duplicate " + id + " also in " + prev.origin)
    }
    let meta = obj(
      about.get_or_default(name, Json::empty_object()),
      origin + ".about." + name,
      "purpose tags",
    )
    let tags = []
    if meta.contains("tags") {
      for tag in arr(meta, "tags", at) {
        guard tag is String(s) else {
          raise @forge.Invalid(at + ": expected string tags")
        }
        tags.push(s)
      }
    }
    let purpose = if meta.contains("purpose") {
      str(meta, "purpose", at)
    } else if raw.contains("children") {
      "组合"
    } else {
      "预设"
    }
    names[name] = true
    self.entries[id] = {
      raw,
      scope,
      version,
      origin,
      purpose,
      tags,
      exposed: direct.contains(name) || !meta.is_empty(),
    }
  }
  for k, _ in about {
    if !names.contains(k) {
      raise @forge.Invalid(origin + ".about: missing " + k)
    }
  }
}

///|
fn Project::definition(
  self : Project,
  id : String,
  at : String,
) -> Definition raise {
  guard self.entries.get(id) is Some(d) else {
    let query = id.rev_before("@").map(s => s.to_owned()).unwrap_or(id)
    raise @forge.Invalid(
      at +
      ": missing exact project reference " +
      id +
      " (try forge list " +
      query +
      ", check namespace and version)",
    )
  }
  d
}

///|
fn Project::materialize(
  self : Project,
  key : String,
  at : String,
  active : Map[String, Bool],
  loaded : Map[String, Obj],
  depth : Int32,
) -> Obj raise {
  if depth > 32 {
    raise @forge.Invalid(at + ": import nesting exceeds 32")
  }
  if active.contains(key) {
    raise @forge.Invalid(at + ": project reference cycle at " + key)
  }
  if loaded.get(key) is Some(raw) {
    return raw
  }
  let d = self.definition(key, at)
  active[key] = true
  let raw = if d.raw.contains("ref") {
    let target = str(d.raw, "ref", key)
    instantiate(
      d.raw,
      self.materialize(target, key + ".ref", active, loaded, depth + 1),
      key,
    )
  } else {
    let m = d.raw.copy()
    if m.contains("children") {
      let items : Array[Json] = []
      for i, item in arr(m, "children", key) {
        let path = "\{key}.children[\{i}]"
        let c = obj(item, path, "").copy()
        fn qualify(record : Obj) -> Unit raise {
          let dep = d.scope + ":" + str(record, "asset", path) + "@" + d.version
          ignore(
            self.materialize(dep, path + ".asset", active, loaded, depth + 1),
          )
          record["asset"] = Json::string(dep)
        }
        if c.contains("mix") {
          let mix = []
          for choice in arr(c, "mix", path) {
            let row = obj(choice, path + ".mix", "asset weight").copy()
            qualify(row)
            mix.push(Json::object(row))
          }
          c["mix"] = Json::array(mix)
        } else {
          qualify(c)
        }
        items.push(Json::object(c))
      }
      m["children"] = Json::array(items)
    }
    m
  }
  active.remove(key)
  raw["id"] = Json::string(key)
  loaded[key] = raw
  raw
}

///|
fn instantiate(call : Obj, target : Obj, at : String) -> Obj raise {
  ignore(obj(Json::object(call), at, "id ref params"))
  let m = target.copy()
  m["id"] = value(call, "id")
  if call.contains("params") {
    m["params"] = Json::object(
      overlay(params(target, "params", at), params(call, "params", at)),
    )
  }
  m
}

///|
/// Both live definitions and frozen imports need all candidates, even when
/// the current seed or a zero-slot layout happens to skip some of them.
fn child_assets(m : Obj) -> Array[String] {
  let names = []
  if m.get("children") is Some(Array(items)) {
    for item in items {
      let records = if item is Object(row) &&
        row.get("mix") is Some(Array(choices)) {
        choices
      } else {
        [item]
      }
      for record in records {
        if record is Object(c) && c.get("asset") is Some(String(dep)) {
          names.push(dep)
        }
      }
    }
  }
  names
}

///|
/// Collect and placement examples follow the same local dependencies.
/// Keep project references live, including every candidate of a mix.
fn selected_definitions(
  doc : Obj,
  names : Array[String],
) -> (Array[Json], Obj) raise {
  let all : Map[String, Obj] = Map([])
  for i, item in arr(doc, "assets", "recipe") {
    let at = "assets[\{i}]"
    let raw = obj(item, at, "")
    let key = identifier(raw, at)
    if all.contains(key) {
      raise @forge.Invalid(at + ": duplicate " + key)
    }
    all[key] = raw
  }
  let needed : Map[String, Bool] = Map([])
  let queue = []
  fn include_asset(key : String, at : String) -> Unit raise {
    if !all.contains(key) {
      raise @forge.Invalid(at + ": missing local asset " + key)
    }
    if !needed.contains(key) {
      needed[key] = true
      queue.push(key)
    }
  }
  for name in names {
    include_asset(name, "collect")
  }
  let mut i = 0
  while i < queue.length() {
    let key = queue[i]
    for dep in child_assets(all[key]) {
      include_asset(dep, key + ".children")
    }
    i += 1
  }
  let defs = []
  let about = params(doc, "about", "recipe")
  let metadata : Obj = Map([])
  for key, raw in all {
    if needed.contains(key) {
      defs.push(Json::object(raw))
      if about.get(key) is Some(info) {
        metadata[key] = info
      }
    }
  }
  (defs, metadata)
}

///|
/// Copy original definitions in source order. Project refs stay live. Validate
/// the proposed registration on a private index without touching the caller.
pub fn Project::collect(
  self : Project,
  data : Json,
  scope : String,
  names : Array[String],
  book : @forge.Catalog,
) -> Json raise {
  if names.is_empty() {
    raise @forge.Invalid("collect FILE NAMESPACE ASSET [ASSET ...]")
  }
  let doc = obj(self.drawing(data, book), "recipe", "")
  if doc.get("format") is Some(format) {
    ignore(@forge.number(format, "recipe.format", 1, 1))
  }
  let version = part(
    if doc.contains("version") {
      str(doc, "version", "recipe")
    } else {
      "1"
    },
    "recipe.version",
  )
  let (defs, metadata) = selected_definitions(doc, names)
  let result : Json = {
    "format": 1,
    "seed": 42,
    "namespace": scope,
    "version": version,
    "about": Json::object(metadata),
    "assets": defs,
    "scene": [],
  }
  let trial : Project = { entries: self.entries.copy(), }
  trial.add(result, scope, "collect")
  for name in names {
    ignore(trial.show(scope + ":" + name + "@" + version, book))
  }
  result
}

///|
/// Expand only transitive dependencies. Preserve local IDs on public imports.
pub fn Project::expand(self : Project, data : Json) -> Json raise {
  let doc = obj(recipe_source(data), "recipe", "").copy()
  let output : Array[Json] = []
  let loaded : Map[String, Obj] = Map([])
  for i, item in arr(doc, "assets", "recipe") {
    let path = "assets[\{i}]"
    let m = obj(item, path, "")
    if m.contains("ref") {
      let key = str(m, "ref", path)
      let target = self.materialize(key, path + ".ref", Map([]), loaded, 0)
      output.push(Json::object(instantiate(m, target, path)))
    } else {
      output.push(item)
    }
  }
  // A frozen recipe can import another variant of the same group.
  // Share identical dependencies only. Never silently upgrade a snapshot.
  let defined : Map[String, Json] = Map([])
  for item in output {
    if item is Object(m) && m.get("id") is Some(String(name)) {
      defined[name] = item
    }
  }
  // Only keep definitions reachable through qualified child references.
  let needed : Map[String, Bool] = Map([])
  let mut index = 0
  while index < output.length() {
    let m = obj(output[index], "assets", "")
    for dep in child_assets(m) {
      if loaded.get(dep) is Some(raw) && !needed.contains(dep) {
        needed[dep] = true
        if defined.get(dep) is Some(existing) {
          if existing != Json::object(raw) {
            raise @forge.Invalid(
              dep +
              ": conflicting frozen and imported definitions, use a distinct version",
            )
          }
        } else {
          output.push(Json::object(raw))
        }
      }
    }
    index += 1
  }
  doc["assets"] = Json::array(output)
  doc.remove("about")
  doc.remove("namespace")
  doc.remove("version")
  Json::object(doc)
}

///|
fn Project::summary(
  self : Project,
  id : String,
  d : Definition,
  book : @forge.Catalog,
  inherit_code~ : Bool = true,
) -> Obj {
  // Follow aliases for classification only. Expansion performs strict
  // cycle and version checks when the definition is requested.
  let mut target = d
  let tags = d.tags.copy()
  let mut purpose = d.purpose
  let seen : Map[String, Bool] = Map([])
  for _ in 0..<32 {
    guard target.raw.get("ref") is Some(String(link)) &&
      !seen.contains(link) &&
      self.entries.get(link) is Some(next) else {
      break
    }
    seen[link] = true
    target = next
    if purpose == "预设" {
      purpose = next.purpose
    }
    for tag in next.tags {
      if !tags.contains(tag) {
        tags.push(tag)
      }
    }
  }
  // A reusable chair is not a brick just because its construction uses
  // rounded boxes. Keep generator metadata for the full discovery view.
  if inherit_code &&
    target.raw.get("source") is Some(String(source)) &&
    book.get(source) is Some(entry) {
    if purpose == "预设" {
      purpose = entry.purpose
    }
    for tag in entry.tags {
      if !tags.contains(tag) {
        tags.push(tag)
      }
    }
  }
  {
    "id": id,
    "kind": if target.raw.contains("children") {
      "group"
    } else {
      "preset"
    },
    "purpose": purpose,
    "tags": tags,
    "file": d.origin,
  }
}

///|
pub fn Project::search(
  self : Project,
  query : String,
  book : @forge.Catalog,
) -> Array[Json] {
  let groups = []
  let presets = []
  let needle = query.to_lower()
  for id, d in self.entries {
    let summary = self.summary(id, d, book)
    let info = Json::object(summary)
    if info.stringify(escape_slash=false).to_lower().contains(needle) {
      if summary.get("kind") is Some(String("group")) {
        groups.push(info)
      } else {
        presets.push(info)
      }
    }
  }
  groups + presets
}

///|
pub fn Project::show(
  self : Project,
  key : String,
  book : @forge.Catalog,
) -> Json raise {
  let d = self.definition(key, "show")
  let call : Json = { "id": "unit", "ref": key }
  let example : Json = {
    "format": 1,
    "seed": 42,
    "assets": [call],
    "scene": [{ "id": "sample", "asset": "unit" }],
  }
  let resolved = self.expand(example)
  let scene = build(resolved, book)
  // Keep the complete definition and dependency table after the short,
  // directly usable example. Measure its actual root without drawing a mesh.
  let spec = self.summary(key, d, book)
  let bounds = scene.nodes[0].bounds
  spec["version"] = Json::string(d.version)
  let footprint : Obj = {
    "unit": "m",
    "size": bounds.size.map(v => v.to_json()).unwrap_or(Json::null()),
    "radius": bounds.radius.map(v => Json::number(v)).unwrap_or(Json::null()),
    "anchor": bounds.anchor.to_json(),
  }
  if bounds.cylinder_height is Some(h) {
    footprint["cylinderHeight"] = Json::number(h)
  }
  spec["footprint"] = Json::object(footprint)
  spec["example"] = example
  if resolved is Object(root) &&
    root.get("assets") is Some(Array([Object(first), ..])) &&
    first.get("source") is Some(String(s)) {
    spec["generator"] = @forge.lookup(book, s, key).describe(full=true)
  }
  if resolved is Object(doc) &&
    doc.get("assets") is Some(Array([Object(first), ..])) &&
    first.get("children") is Some(Array(children)) {
    let options : Obj = Map([])
    for item in children {
      if item is Object(c) && c.get("rule") is Some(String(id)) {
        let e = @forge.lookup(book, id, key)
        let child = str(c, "id", key)
        let rules = params(params(first, "params", key), "rules", key)
        let defaults = e.resolve(
          merge(params(c, "params", key), params(rules, child, key)),
          key,
        )
        options[child] = {
          "rule": id,
          "defaults": Json::object(defaults),
          "show": id,
        }
      }
    }
    spec["rules"] = Json::object(options)
  }
  spec["definition"] = Json::object(d.raw)
  spec["assets"] = Json::array(scene.asset_table())
  Json::object(spec)
}
