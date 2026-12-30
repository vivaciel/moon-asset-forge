///|
/// Package the actual draft's independent placements as a regular local
/// group. Keep the original origin in the example; repeated placements use
/// its measured bottom centre. No prototypes or geometry are baked.
pub fn Project::group_piece(
  self : Project,
  input : Json,
  name : String,
  book : @forge.Catalog,
  ids~ : Array[String] = [],
) -> Json raise {
  let input = self.drawing(input, book)
  let doc = obj(copy_example(input), "group", "")
  let scene = build(self.expand(input), book)
  if scene.assets.contains(name) {
    raise @forge.Invalid("组合名已占用，请换一个名称 " + name)
  }
  let picked : Map[String, Bool] = Map([])
  for key in ids {
    if picked.contains(key) {
      raise @forge.Invalid("重复选择 " + key)
    }
    picked[key] = true
  }
  let children = arr(doc, "scene", "group").filter(item => {
    picked.is_empty() ||
    (
      item is Object(m) &&
      m.get("id") is Some(String(key)) &&
      picked.contains(key)
    )
  })
  if !ids.is_empty() && children.length() != ids.length() {
    raise @forge.Invalid("成组请用原配方中的顶层摆位 ID")
  }
  // A row of mounted ornaments has no node of its own. Measure and
  // verify every station but keep the authored row in the new group.
  let station_rows : Map[String, Bool] = Map([])
  let selected_ids : Array[String] = []
  for item in children {
    let row = obj(item, "scene", "")
    let key = identifier(row, "scene")
    if row.contains("mount") && row.contains("stations") {
      station_rows[key] = true
    } else {
      selected_ids.push(key)
    }
  }
  let nodes = if ids.is_empty() {
    scene.nodes
  } else {
    for station_id, batch in scene.batches {
      if station_rows.contains(batch) {
        selected_ids.push(station_id)
      }
    }
    let selected = scene.branches(selected_ids)
    scene.nodes.filter(n => selected.contains(n.id))
  }
  let roots : Map[String, Node] = Map([])
  let mut lo = @forge.vec(1.0e30, 1.0e30, 1.0e30)
  let mut hi = lo.times(-1)
  for n in nodes {
    if n.parent is None {
      roots[n.id] = n
      if scene.batches.get(n.id) is Some(batch) && station_rows.contains(batch) {
        if roots.get(batch) is Some(other) && other.asset != n.asset {
          raise @forge.Invalid(
            batch + ": 多点挂件已分别换型，请拆行后再成组",
          )
        }
        roots[batch] = n
      }
    }
    if measured_box(n.bounds) is Some(_) {
      ignore(
        footprint_inside(n.world, n.bounds, n.id, v => {
          lo = @forge.vec(lo.x.min(v.x), lo.y.min(v.y), lo.z.min(v.z))
          hi = @forge.vec(hi.x.max(v.x), hi.y.max(v.y), hi.z.max(v.z))
          true
        }),
      )
    } else if n.parent is None {
      raise @forge.Invalid(n.id + ": 组合需要已知高度的部件")
    }
  }
  if children.is_empty() {
    raise @forge.Invalid("空场景不能成组")
  }
  let names = []
  for item in children {
    let row = obj(item, "scene", "")
    let id = identifier(row, "scene")
    guard roots.get(id) is Some(n) &&
      row.contains("asset") &&
      !["rule", "mix", "slots", "follow", "space"].any(key => row.contains(key)) else {
      raise @forge.Invalid(
        id +
        ": 请选择独立摆位成组。多件排布可用 show @文件 --asset 定义名",
      )
    }
    let host = if row.get("mount") is Some(String(key)) {
      Some(key)
    } else if row.get("at") is Some(String(link)) {
      Some(contact_key(link).0)
    } else {
      None
    }
    if host is Some(key) && !roots.contains(key) {
      raise @forge.Invalid(
        id + " 依附于 " + key + "，请同时加 --id " + key,
      )
    }
    row["asset"] = Json::string(n.asset)
    names.push(n.asset)
  }
  let (defs, about) = selected_definitions(doc, names)
  let size = hi.plus(lo.times(-1))
  let anchor = @forge.vec((lo.x + hi.x) / 2, lo.y, (lo.z + hi.z) / 2)
  // Move only independent roots to the bottom-centred group frame. Attached
  // parts keep their offsets, including when the source is far from zero.
  for item in children {
    let row = obj(item, "group", "")
    if !row.contains("at") && !row.contains("mount") {
      translate_field(row, "position", anchor.times(-1))
    }
  }
  let group : Obj = { "id": name, "size": size.to_json(), "children": children }
  let defaults : Obj = Map([])
  for n in nodes {
    if scene.overrides.get(n.id) is Some(patch) {
      put_default(defaults, n.id, n.asset, patch)
    }
  }
  if !defaults.is_empty() {
    group["childDefaults"] = Json::object(defaults)
  }
  defs.push(Json::object(group))
  let out : Obj = {
    "format": 1,
    "seed": doc["seed"],
    "assets": defs,
    "scene": [{ "id": name, "asset": name, "position": anchor.to_json() }],
  }
  if !about.is_empty() {
    out["about"] = Json::object(about)
  }
  let result = Json::object(out)
  let combined = build(self.expand(result), book)
  let old : Map[String, Node] = Map([])
  for n in nodes {
    old[name + "/" + n.id] = n
  }
  for n in combined.nodes {
    if n.id == name {
      continue
    }
    guard old.get(n.id) is Some(prev) &&
      same_pose(n.world, prev.world) &&
      prev.config == n.config &&
      prev.asset == n.asset &&
      same_bounds(prev.bounds, n.bounds) &&
      scene.node_source(prev) == combined.node_source(n) else {
      raise @forge.Invalid(
        n.id + ": 成组会改变已解析的部件或位置，保留原稿",
      )
    }
    old.remove(n.id)
  }
  if !old.is_empty() {
    raise @forge.Invalid("成组会丢失部件，保留原稿")
  }
  result
}
