///|
/// Derive a single refinement from the current placement. Work on the
/// unexpanded template so existing refs remain live. Move a zone's old
/// single into its private template, leaving all other zone rules intact.
pub fn Scene::swap(
  self : Scene,
  raw : Json,
  id : String,
  request : Json,
  zone? : Json,
) -> (Json, Json?) raise {
  let n = self.node(id)
  if n.parent is Some(_) {
    let mut top = n
    while top.parent is Some(p) {
      top = self.node(p)
    }
    raise @forge.Invalid(
      id +
      ": swap requires top-level focus " +
      top.id +
      ", or edit the child parameters",
    )
  }
  let spec = obj(request, "swap.json", "use assets")
  let target = str(spec, "use", "swap.json")
  if target == n.asset {
    raise @forge.Invalid(
      id +
      ": already using " +
      target +
      ", edit parameters or choose another asset",
    )
  }
  let doc = obj(raw, "recipe", "").copy()
  let original = self.refinements.original.get_or_default(id, n.asset)
  if spec.contains("assets") {
    let assets = arr(doc, "assets", "recipe").copy()
    for item in arr(spec, "assets", "swap.json") {
      assets.push(item)
    }
    doc["assets"] = Json::array(assets)
  }
  fn without_single(m : Obj) -> Array[Json] raise {
    let rows = []
    if m.contains("refine") {
      for row in arr(m, "refine", "recipe") {
        if row is Object(r) && r.get("id") == Some(Json::string(id)) {
          continue
        }
        rows.push(row)
      }
    }
    rows
  }
  let rest = without_single(doc)
  if target != original || self.refinements.kinds.contains(original) {
    rest.push({
      "id": id,
      "asset": original,
      "use": target,
      "at": n.pose.position.to_json(),
    })
  }
  doc["refine"] = Json::array(rest)
  let revised = match zone {
    None => None
    Some(row) => {
      let z = obj(row, "zone", "").copy()
      if z.contains("refine") {
        z["refine"] = Json::array(without_single(z))
      }
      Some(Json::object(z))
    }
  }
  (Json::object(doc), revised)
}

///|
/// Only a successfully rebuilt refinement may change the binding. The
/// original draft asset and placement, including its seed, must survive.
pub fn Scene::check_swap(self : Scene, next : Scene, id : String) -> Unit raise {
  let a = self.node(id)
  let b = next.node(id)
  if a.parent is Some(_) ||
    b.parent is Some(_) ||
    self.refinements.original.get_or_default(id, a.asset) !=
    next.refinements.original.get_or_default(id, b.asset) {
    raise @forge.Invalid(id + ": swap changed draft placement")
  }
  let draft = self.refinements.original.get_or_default(id, a.asset)
  let proxy = asset_at(self.assets, draft, id).bounds
  guard a.invocation is Some(call) else {
    raise @forge.Invalid(id + ": missing placement")
  }
  let slot = self.refinements.slots.get_or_default(
    id,
    call.reserve.unwrap_or(proxy),
  )
  ignore(replacement_limit(b.bounds, proxy, slot, id))
  self.check_scope(next, id, false, swap=true)
}
