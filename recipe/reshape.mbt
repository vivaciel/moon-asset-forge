///|
/// An independently drawn local part owns its definition. A rule, a shared
/// definition, a linked preset or a reserved slot never does. Return None to
/// keep those on the ordinary guarded focus path.
pub fn Scene::reshape(
  self : Scene,
  raw : Json,
  expanded : Json,
  id : String,
  input : Json,
  book : @forge.Catalog,
  expand~ : (Json) -> Json raise = recipe_source,
) -> (Json, Array[String])? raise {
  let root = self.node(id)
  guard root.parent is None &&
    self.siblings.contains(id) &&
    !self.refinements.original.contains(id) &&
    root.invocation is Some(call) &&
    call.reserve is None &&
    book.get(self.node_source(root)) is Some(entry) else {
    return None
  }
  let base = obj(raw, "recipe", "")
  if base.get("parts") is Some(Object(parts)) {
    guard parts.get(id) is Some(Object(part)) && !part.contains("ref") else {
      return None
    }
    let result = self.edit_drawing(base, root, entry.id, obj(input, id, ""))
    let next = build(expand(result), book)
    return Some((result, self.check_reshape(next, id)))
  }
  let input = shape_params(entry.id, input)
  let shape : Obj = Map([])
  let pose : Obj = Map([])
  let appearance : Obj = Map([])
  for key, v in obj(input, id, "") {
    if entry.fields.get(key) is Some(field) {
      if field.appearance {
        appearance[key] = v
      } else {
        if call.patch.contains(key) ||
          self.overrides.get_or_default(id, Map([])).contains(key) {
          return None
        }
        shape[key] = v
      }
    } else if ["position", "yaw", "pitch", "scale", "fit"].contains(key) {
      pose[key] = v
    } else {
      return None
    }
  }
  if shape.is_empty() && pose.is_empty() {
    return None
  }
  let asset = root.asset
  let mut owned = false
  for item in arr(base, "assets", "recipe") {
    let def = obj(item, "asset", "")
    if child_assets(def).contains(asset) {
      return None
    }
    if def.get("id") == Some(Json::string(asset)) {
      owned = def.get("source") == Some(Json::string(entry.id))
    }
  }
  if !owned {
    return None
  }
  for item in arr(base, "scene", "recipe") {
    let row = obj(item, "scene", "")
    if row.get("id") == Some(Json::string(id)) {
      guard row.get("asset") == Some(Json::string(asset)) &&
        !["slots", "rule", "mount", "follow", "reserve"].any(k => {
          row.contains(k)
        }) else {
        return None
      }
    } else if row.get("asset") == Some(Json::string(asset)) ||
      (
        row.get("mix") is Some(Array(values)) &&
        values.any(v => {
          v is Object(m) && m.get("asset") == Some(Json::string(asset))
        })
      ) {
      return None
    }
  }
  if base.get("refine") is Some(Array(rows)) &&
    rows.any(v => {
      v is Object(m) &&
      (
        m.get("asset") == Some(Json::string(asset)) ||
        m.get("use") == Some(Json::string(asset))
      )
    }) {
    return None
  }
  fn update(data : Json) -> Json raise {
    let out = obj(data, "recipe", "").copy()
    if !shape.is_empty() {
      let changes : Obj = Map([])
      changes[asset] = { "params": Json::object(shape) }
      out["assets"] = Json::array(
        method_rows(arr(out, "assets", "recipe"), changes, "assets"),
      )
    }
    if !pose.is_empty() {
      let changes : Obj = Map([])
      changes[id] = Json::object(pose)
      out["scene"] = Json::array(
        method_rows(arr(out, "scene", "recipe"), changes, "scene"),
      )
    }
    if appearance.is_empty() {
      return Json::object(out)
    }
    merge_edits(Json::object(out), [
      { "id": id, "asset": asset, "params": Json::object(appearance) },
    ])
  }
  let next = build(update(expanded), book)
  Some((update(raw), self.check_reshape(next, id)))
}

///|
/// A compact drawing and a full recipe share the same scope check.
fn Scene::check_reshape(
  self : Scene,
  next : Scene,
  id : String,
) -> Array[String] raise {
  // Only explicitly attached siblings may follow the changed shape. Resolve
  // the chain in assembly order. Moving a follower never permits rebinding it.
  let allowed : Map[String, Bool] = Map([])
  allowed[id] = true
  let old = self.branch(id)
  let after = next.branch(id)
  let rest : Map[String, Node] = Map([])
  let moved = []
  for n in self.nodes {
    if !old.contains(n.id) {
      rest[n.id] = n
    }
  }
  for n in next.nodes {
    if after.contains(n.id) {
      continue
    }
    guard rest.get(n.id) is Some(prev) else {
      raise @forge.Invalid(n.id + ": unexpected new instance")
    }
    let follows = n.parent is None &&
      self.mounts.get(n.id) is Some(Object(binding)) &&
      binding.get("guide") is Some(String(guide)) &&
      allowed.contains(guide) &&
      next.mounts.get(n.id) is Some(Object(fresh)) &&
      fresh.get("guide") == binding.get("guide")
    let expected = if follows {
      allowed[n.id] = true
      if n.pose != prev.pose {
        moved.push(n.id)
      }
      { ..prev, pose: n.pose, }
    } else {
      prev
    }
    guard self.same_instance(expected, next, n) &&
      self.refinements.original.get(n.id) == next.refinements.original.get(n.id) else {
      raise @forge.Invalid(
        n.id + ": 改形影响了无关部件，未写副本",
      )
    }
    rest.remove(n.id)
  }
  if !rest.is_empty() {
    raise @forge.Invalid("改形会移除其他部件，未写副本")
  }
  moved
}
