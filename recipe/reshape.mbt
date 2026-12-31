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
  expand~ : (Json) -> Json raise = input => recipe_source(input),
) -> (Json, Array[String])? raise {
  let root = self.node(id)
  guard root.parent is None &&
    !self.refinements.original.contains(id) &&
    root.invocation is Some(call) &&
    call.reserve is None else {
    return None
  }
  let base = obj(raw, "recipe", "")
  if input is Object(change) &&
    !change.is_empty() &&
    change
    .keys()
    .all(k => {
      ["position", "yaw", "pitch", "roll", "scale", "rotation"].contains(k)
    }) &&
    (self.batches.contains(id) || self.node_source(root) == "recipe/group@1") &&
    pose_copy(base, id, change) is Some(result) {
    let next = build(expand(result), book)
    return Some((result, self.check_reshape(next, id)))
  }
  guard book.get(self.node_source(root)) is Some(entry) else { return None }
  if base.get("parts") is Some(Object(parts)) {
    guard parts.get(id) is Some(Object(part)) && !base.contains("repeat") else {
      return None
    }
    let part = back_part(parts, id, part)
    let delta = obj(input, id, "")
    // The pose lives on this placement even when the shape belongs to
    // another part or project. Shape edits still need the guarded path.
    let mounted = part.contains("mount")
    let pose_only = delta
      .keys()
      .all(k => {
        if mounted {
          [
            "at", "face", "orient", "offset", "lift", "pin", "yaw", "pitch", "roll",
            "scale",
          ].contains(k)
        } else {
          ["position", "yaw", "pitch", "roll", "scale", "fit"].contains(k)
        }
      })
    if !self.siblings.contains(id) &&
      !(mounted && pose_only && self.mounts.contains(id)) {
      return None
    }
    if !pose_only &&
      (
        part.contains("ref") ||
        root.asset != id ||
        parts
        .values()
        .any(v => v is Object(p) && p.get("asset") == Some(Json::string(id)))
      ) {
      return None
    }
    let result = self.edit_drawing(base, root, entry.id, delta)
    let next = build(expand(result), book)
    let owners : Map[String, Bool] = Map([])
    owners[id] = true
    let updated = params(obj(result, "sketch", ""), "parts", "sketch")
    for name, row in parts {
      if row is Object(p) &&
        back_of(p) == Some(id) &&
        back_part(parts, name, p) != back_part(updated, name, p) {
        owners[name] = true
      }
    }
    let redraw = entry.id == "forge/sweep@1" &&
      ["path", "arc", "outline", "range", "smooth", "bezier", "up", "steps"].any(k => {
          delta.contains(k)
        },
      )
    let linked = []
    if owners.length() > 1 || redraw {
      for n in self.nodes {
        guard n.parent is None && n.id != id else { continue }
        let name = self.batches.get_or_default(n.id, n.id)
        if owners.contains(name) {
          linked.push(n.id)
          continue
        }
        guard redraw &&
          self.node_source(n) == entry.id &&
          parts.get(name) is Some(Object(row)) else {
          continue
        }
        let p = back_part(parts, name, row)
        if p.get_or_default("path", value(params(p, "params", name), "path"))
          is String(guide) &&
          owners.contains(guide) {
          linked.push(n.id)
        }
      }
    }
    // Only generated siblings follow a change in the owner's section or
    // contour. A hand-authored replacement stays under the usual checks.
    let accents = []
    if base.get("accents") == Some(true) {
      for owner, _ in owners {
        for key in accent_names(owner, true) + accent_names(owner, false) {
          if !parts.contains(key) &&
            (self.mounts.contains(key) || next.mounts.contains(key)) {
            accents.push(key)
          }
        }
      }
    }
    return Some((result, self.check_reshape(next, id, linked~, accents~)))
  }
  guard self.siblings.contains(id) else { return None }
  let asset = root.asset
  let mut owned = None
  for item in arr(base, "assets", "recipe") {
    let def = obj(item, "asset", "")
    if child_assets(def).contains(asset) {
      return None
    }
    if def.get("id") == Some(Json::string(asset)) &&
      def.get("source") == Some(Json::string(entry.id)) {
      owned = Some(def)
    }
  }
  guard owned is Some(def) else { return None }
  // Merge authored points before lowering. Merging profiles into an
  // outline, or width/height/depth into size, creates contradictory fields.
  let compact = drawing_fields(entry.id, params(def, "params", id))
  let input = if compact { input } else { shape_params(entry.id, input) }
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
    } else if ["position", "yaw", "pitch", "roll", "scale", "fit"].contains(key) {
      pose[key] = v
    } else if compact || (key == "rim" && entry.id == "forge/sweep@1") {
      shape[key] = v
    } else {
      return None
    }
  }
  if shape.is_empty() && pose.is_empty() {
    return None
  }
  if compact &&
    !shape.is_empty() &&
    (!call.patch.is_empty() || self.overrides.contains(id)) {
    let patched = def.copy()
    patched["params"] = Json::object(merge(params(def, "params", id), shape))
    let before = params(drawing_definition(def, id), "params", id)
    let after = params(drawing_definition(patched, id), "params", id)
    for key, _ in merge(call.patch, self.overrides.get_or_default(id, Map([]))) {
      if before.get(key) != after.get(key) {
        raise @forge.Invalid(
          id +
          "." +
          key +
          ": 已有实例覆盖，请改对应的 override 或 edits",
        )
      }
    }
  }
  if shape.contains("rim") &&
    entry.id == "forge/sweep@1" &&
    self.overrides.get(id + "/rim") is Some(rim) &&
    rim.contains("color") {
    raise @forge.Invalid(
      id + "/rim 已单独上色，请直接改这一件的 color",
    )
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
  linked~ : Array[String] = [],
  accents~ : Array[String] = [],
) -> Array[String] raise {
  // Only explicitly attached siblings may follow the changed shape. Resolve
  // the chain in assembly order. Moving a follower never permits rebinding it.
  let allowed : Map[String, Bool] = Map([])
  let roots = [id] + linked
  for key in roots {
    allowed[key] = true
  }
  let old = self.branches(
    roots + accents.filter(key => self.mounts.contains(key)),
  )
  let after = next.branches(
    roots + accents.filter(key => next.mounts.contains(key)),
  )
  let rest : Map[String, Node] = Map([])
  let moved = linked + accents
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
