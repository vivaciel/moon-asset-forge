///|
/// Shared bottom-centred envelope for a draft proxy and a face attachment.
fn measured_box(b : @forge.Footprint) -> @forge.Vec? {
  match (b.size, b.radius, b.cylinder_height) {
    (Some(s), _, _) => Some(s)
    (None, Some(r), Some(h)) => Some(@forge.vec(2 * r, h, 2 * r))
    _ => None
  }
}

///|
/// Resolve the same named units as the live scene. Reserve measured sizes,
/// keeping one proxy per distinct asset and one pose per requested instance.
/// This is an editable starting recipe. No geometry, defaults or inline
/// copies of a project's implementation enter the example.
pub fn Project::draft_example(
  self : Project,
  ids : Array[String],
  book : @forge.Catalog,
) -> Json raise {
  if ids.is_empty() {
    raise @forge.Invalid("show ID [ID ...] --draft 需要精确物件 ID")
  }
  let names : Map[String, Int32] = Map([])
  let assets : Array[Json] = []
  let calls : Array[Json] = []
  for i, id in ids {
    if id.has_prefix("-") || id == "" {
      raise @forge.Invalid("show ID [ID ...] --draft 只接受物件 ID")
    }
    if !names.contains(id) {
      let k = names.length() + 1
      names[id] = k
      let name = "item\{k}"
      assets.push(
        if id.contains(":") {
          { "id": name, "ref": id }
        } else {
          { "id": name, "source": id }
        },
      )
    }
    calls.push({ "id": "p\{i+1}", "asset": "item\{names[id]}" })
  }
  let probe : Json = {
    "format": 1,
    "seed": 42,
    "assets": Json::array(assets),
    "scene": Json::array(calls),
  }
  let measured = build(self.expand(probe), book)
  let defined : Map[String, Bool] = Map([])
  let swaps : Array[Json] = []
  let poses : Array[Json] = []
  let mut right = 0.0
  for n in measured.nodes {
    if n.parent is Some(_) {
      continue
    }
    let i = poses.length()
    let key = ids[i]
    let block = "block\{names[key]}"
    let b = n.bounds
    guard measured_box(b) is Some(size) else {
      raise @forge.Invalid(
        key +
        ": 占位需要尺寸或带高度的圆形占地，可先用 show ID --example",
      )
    }
    if b.anchor != @forge.vec(0, 0, 0) {
      raise @forge.Invalid(
        key + ": 白盒要求底面中心锚点，可先用 show ID --example",
      )
    }
    if !defined.contains(key) {
      defined[key] = true
      assets.push({
        "id": block,
        "source": "forge/block@1",
        "params": { "size": size.to_json() },
      })
      swaps.push({ "asset": block, "use": n.asset })
    }
    let x = if i == 0 { 0.0 } else { right + size.x / 2.0 + 0.25 }
    right = x + size.x / 2.0
    poses.push({ "id": n.id, "asset": block, "position": [x, 0, 0], "yaw": 0 })
  }
  let doc : Json = {
    "format": 1,
    "seed": 42,
    "assets": Json::array(assets),
    "scene": Json::array(poses),
    "refine": Json::array(swaps),
  }
  // Real replacement checks include descendants in the reserved slot.
  ignore(build(self.expand(doc), book, draft=true))
  doc
}
