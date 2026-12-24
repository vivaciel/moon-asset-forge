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
