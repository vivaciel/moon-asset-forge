///|
priv suberror MissingGeometry {
  MissingGeometry(String)
}

///|
/// Read the actual full-pack bindings. Isolating a branch alone would
/// lose inherited materials and could expose descendants of a host model.
priv struct LookIndex {
  rows : Obj
  pack : Pack
}

///|
fn look_index(pack : Pack) -> LookIndex raise {
  { rows: layout_rows(obj(pack.manifest, "pack", "")), pack, }
}

///|
fn LookIndex::visible(self : LookIndex, id : String) -> Obj raise {
  let node = obj(self.rows[id], id, "")
  let mut current = node
  while true {
    if current.contains("external") {
      raise MissingGeometry(
        id +
        ": external binding at " +
        str(current, "id", "node") +
        ", verify in host",
      )
    }
    if current.get("parent") is Some(String(parent)) {
      current = obj(self.rows[parent], parent, "")
    } else {
      break
    }
  }
  node
}

///|
fn LookIndex::mesh(self : LookIndex, row : Obj) -> String? {
  if row.get("mesh") is Some(String(key)) {
    Some(self.pack.meshes[key])
  } else {
    None
  }
}

///|
/// Match parent and source separately with compatible(). Ignore the
/// placement of each root, compare all other local transforms exactly.
fn LookIndex::compare(
  self : LookIndex,
  source : Map[String, Node],
  other : LookIndex,
  dest : Map[String, Node],
  require_mesh~ : Bool = false,
  require_material~ : Bool = false,
) -> Json raise {
  let mut poses = 0
  let mut meshes = 0
  let mut materials = 0
  let mut seeds = 0
  let mut bindings = 0
  let mut configs = 0
  for key, n in source {
    let t = dest[key]
    let a = self.visible(n.id)
    let b = other.visible(t.id)
    if n.seed != t.seed {
      seeds += 1
    }
    if n.config != t.config {
      configs += 1
    }
    if n.asset != t.asset || a.get("slot") != b.get("slot") {
      bindings += 1
    }
    if key != "." && n.pose != t.pose {
      poses += 1
      if require_mesh {
        raise @forge.Invalid(t.id + ": local pose differs, inspect placement")
      }
    }
    if self.mesh(a) != other.mesh(b) {
      meshes += 1
      if require_mesh {
        raise @forge.Invalid(
          t.id + ": mesh differs with retained seed, inspect generator",
        )
      }
    }
    if a.get("material") != b.get("material") {
      materials += 1
      if require_material {
        raise @forge.Invalid(
          t.id + ": effective material differs, inspect style bindings",
        )
      }
    }
  }
  {
    "params": configs,
    "pose": poses,
    "mesh": meshes,
    "material": materials,
    "assetOrSlot": bindings,
    "seed": seeds,
  }
}

///|
/// Work from parents down, letting generated parameters follow before
/// introducing any child override. Every pass must settle another level.
fn Scene::look_patch(
  self : Scene,
  origin : Scene,
  source : Map[String, Node],
  dest : Map[String, Node],
  snapshot : Json,
  book : @forge.Catalog,
) -> Json raise {
  let root = dest["."].id
  let patch : Obj = Map([])
  let mut current = dest
  for _ in 0..<=source.length() {
    let deferred : Map[String, Bool] = Map([])
    let more : Obj = Map([])
    for key, n in source {
      let t = current[key]
      if t.parent is Some(p) && deferred.contains(p) {
        deferred[t.id] = true
        continue
      }
      if n.config != t.config {
        if patch.contains(key) {
          raise @forge.Invalid(t.id + ": parameters did not converge")
        }
        let values : Obj = Map([])
        for field, value in n.config {
          if t.config.get(field) != Some(value) {
            values[field] = value
          }
        }
        if values.is_empty() {
          raise @forge.Invalid(t.id + ": extra parameters")
        }
        more[key] = Json::object(values)
        deferred[t.id] = true
      }
    }
    if more.is_empty() {
      return Json::object(patch)
    }
    guard self.sparse_patch(current, more) is Object(additions) else {
      raise @forge.Invalid("invalid patch")
    }
    for key, value in additions {
      patch[key] = value
    }
    let (trial, _) = preview_focus(snapshot, Json::object(patch), book)
    current = trial.compatible(origin, source, root)
  }
  raise @forge.Invalid(root + ": cannot match parameters")
}

///|
fn LookIndex::materials(
  self : LookIndex,
  receiver : LookIndex,
  source : Map[String, Node],
  dest : Map[String, Node],
  style : Json,
) -> Obj raise {
  let paths = params(obj(style, "style", ""), "paths", "style")
  let additions : Obj = Map([])
  for key, n in source {
    let t = dest[key]
    let a = self.visible(n.id)
    let b = receiver.visible(t.id)
    if a.get("material") is Some(String(name)) &&
      receiver.palette().get(name) is Some(existing) &&
      existing != self.palette()[name] {
      raise @forge.Invalid(
        name + ": different material definition, rename explicitly",
      )
    }
    if a.get("material") is Some(material) &&
      b.get("material") != Some(material) {
      if paths.contains(t.id) {
        raise @forge.Invalid(t.id + ": conflicting path binding")
      }
      additions[t.id] = { "material": material }
    }
  }
  additions
}

///|
fn LookIndex::palette(self : LookIndex) -> Obj raise {
  params(obj(self.pack.manifest, "pack", ""), "materials", "pack")
}

///|
/// Only import materials referenced by new path bindings. The destination
/// palette never changes under the feet of existing instances.
fn LookIndex::with_bindings(
  self : LookIndex,
  style : Json,
  bindings : Obj,
) -> Json? raise {
  if bindings.is_empty() {
    return None
  }
  let doc = obj(style, "style", "").copy()
  doc["paths"] = Json::object(merge(params(doc, "paths", "style"), bindings))
  let palette = params(doc, "materials", "style").copy()
  let from = self.palette()
  let mut changed = false
  for _, row in bindings {
    let name = str(obj(row, "path", ""), "material", "path")
    if name != "default" && !palette.contains(name) {
      palette[name] = from[name]
      changed = true
    }
  }
  if changed {
    doc["materials"] = Json::object(palette)
  }
  Some(Json::object(doc))
}
