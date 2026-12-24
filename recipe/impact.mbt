///|
fn Scene::impact_index(
  scene : Scene,
  id : String,
  geometry : Bool,
) -> Map[String, Json] raise {
  let part = scene.isolate(id)
  let pack = if geometry { Some(part.pack()) } else { None }
  let manifest = match pack {
    Some(p) => p.manifest
    None => part.layout()
  }
  let rows = arr(obj(manifest, "pack", ""), "instances", "pack")
  let result : Map[String, Json] = Map([])
  for i, row in rows {
    let n = part.nodes[i]
    let info = obj(row, "pack.instances", "")
    if pack is Some(p) && info.get("mesh") is Some(String(key)) {
      info["mesh"] = Json::string(p.meshes[key])
    }
    info["source"] = Json::string(part.node_source(n))
    info["footprint"] = dimensions(n.bounds)
    info["relative"] = transform_json(n.world)
    info["override"] = Json::object(
      part.overrides.get_or_default(n.id, Map([])),
    )
    result[n.id] = row
  }
  result
}

///|
/// Compare the selected branches by stable ID, including actual prototype
/// bytes. A parent's transform can move a child with an unchanged local pose.
pub fn Scene::impact(self : Scene, next : Scene, id : String) -> Json raise {
  let before = self.impact_index(id, true)
  let after = next.impact_index(id, true)
  let added = []
  let changed = []
  let removed = []
  let retained : Array[Json] = []
  for key, row in before {
    match after.get(key) {
      None => removed.push(key)
      Some(other) => {
        if row != other {
          changed.push(key)
        }
        if self.overrides.contains(key) {
          let moved = if row is Object(a) && other is Object(b) {
            a.get("relative") != b.get("relative")
          } else {
            false
          }
          retained.push({
            "moved": moved,
            "id": key,
            "before": Json::object(self.overrides[key]),
            "after": Json::object(next.overrides.get_or_default(key, Map([]))),
          })
        }
      }
    }
  }
  for key, _ in after {
    if !before.contains(key) {
      added.push(key)
    }
  }
  {
    "added": added,
    "changed": changed,
    "removed": removed,
    "existingEdits": retained,
    "outsideNodes": self.count() - before.length(),
  }
}

///|
/// Verify styled pack instances against the selected branches. Require
/// byte equality for shared mesh keys even across independent pack calls.
pub fn Scene::pack_impact(
  self : Scene,
  next : Scene,
  id : String,
  before : Pack,
  after : Pack,
) -> Json raise {
  self.pack_diff(next, [id], before, after)
}

///|
fn Scene::pack_diff(
  self : Scene,
  next : Scene,
  roots : Array[String],
  before : Pack,
  after : Pack,
  adding~ : Bool = false,
) -> Json raise {
  let a = if adding { Map([]) } else { self.branches(roots) }
  let b = next.branches(roots)
  let old = layout_rows(obj(before.manifest, "before", ""))
  let fresh = layout_rows(obj(after.manifest, "after", ""))
  for key, raw in before.meshes {
    if after.meshes.get(key) is Some(other) && raw != other {
      raise @forge.Invalid(key + ": prototype content mismatch")
    }
  }
  let changes : Array[Json] = []
  let mut unchanged = 0
  let mut count = 0
  let mut meshes = 0
  fn mesh_key_of(row : Json?) -> Json? {
    if row is Some(Object(m)) {
      m.get("mesh")
    } else {
      None
    }
  }
  fn record(key : String, left : Json?, right : Json?) -> Unit raise {
    if (left is Some(_) && !a.contains(key)) ||
      (right is Some(_) && !b.contains(key)) {
      raise @forge.Invalid(key + ": pack changed outside selection")
    }
    if mesh_key_of(left) != mesh_key_of(right) {
      meshes += 1
    }
    count += 1
    if changes.length() < 6 {
      let fields = []
      let params : Obj = Map([])
      match (left, right) {
        (Some(Object(l)), Some(Object(r))) => {
          let keys = merge(l, r)
          for k, _ in keys {
            if l.get(k) != r.get(k) {
              fields.push(k)
            }
          }
          if l.get("params") is Some(Object(x)) &&
            r.get("params") is Some(Object(y)) {
            for k, _ in merge(x, y) {
              if x.get(k) != y.get(k) {
                params[k] = [value(x, k), value(y, k)]
              }
            }
          }
        }
        (None, _) => fields.push("added")
        _ => fields.push("removed")
      }
      let change : Obj = {
        "id": key,
        "fields": fields,
        "params": Json::object(params),
      }
      if left is Some(Object(l)) &&
        right is Some(Object(r)) &&
        (
          l.get("material") != r.get("material") ||
          (l.get("material") is Some(String(name)) && name != "default")
        ) {
        change["material"] = [value(l, "material"), value(r, "material")]
      }
      changes.push(Json::object(change))
    }
  }
  for key, row in old {
    if fresh.get(key) == Some(row) {
      unchanged += 1
    } else {
      record(key, Some(row), fresh.get(key))
    }
  }
  for key, row in fresh {
    if !old.contains(key) {
      record(key, None, Some(row))
    }
  }
  {
    "scope": if roots.length() == 1 {
      Json::string(roots[0])
    } else {
      Json::array(roots.map(Json::string))
    },
    "instances": fresh.length(),
    "unchanged": unchanged,
    "changed": count,
    "meshChanges": meshes,
    "changes": changes,
    "omitted": count - changes.length(),
  }
}
