///|
/// Capture the input of a recipe placement before its edits. An SDK child
/// has no independent invocation: replay its nearest recipe call instead.
priv struct Invocation {
  branch : Int32
  patch : Obj
  reserve : @forge.Footprint?
}

///|
fn transform_json(t : @forge.Transform) -> Json {
  {
    "position": t.position.to_json(),
    "rotation": [t.axis.x, t.axis.y, t.axis.z, t.w],
    "scale": t.scale,
  }
}

///|
fn dimensions(b : @forge.Footprint) -> Json {
  {
    "size": b.size.map(v => v.to_json()).unwrap_or(Json::null()),
    "radius": b.radius.map(v => Json::number(v)).unwrap_or(Json::null()),
    "cylinderHeight": b.cylinder_height
    .map(v => Json::number(v))
    .unwrap_or(Json::null()),
    "anchor": b.anchor.to_json(),
  }
}

///|
fn Scene::node(self : Scene, id : String) -> Node raise {
  guard self.nodes.iter().find_first(n => n.id == id) is Some(n) else {
    raise @forge.Invalid(
      "stale or missing instance " + id + ", use find --id again",
    )
  }
  n
}

///|
/// Membership follows real parent edges, including rule-generated keys.
fn Scene::branch(self : Scene, id : String) -> Map[String, Node] raise {
  self.branches([id])
}

///|
fn relative_key(root : String, id : String) -> String raise {
  if id == root {
    return "."
  }
  guard id.strip_prefix(root + "/") is Some(path) &&
    !path.split("/").any(s => s == "." || s == ".." || s == "") else {
    raise @forge.Invalid(id + ": invalid relative focus path")
  }
  path.to_owned()
}

///|
/// Project the selected subtree into its root frame. Re-compose from the
/// original local poses so world scale and rounding never enter the OBJ.
pub fn Scene::isolate(self : Scene, id : String) -> Scene raise {
  let selected = self.branch(id)
  let nodes = []
  let assets : Map[String, Asset] = Map([])
  let identity = @forge.at(0, 0, 0)
  let frames : Map[String, @forge.Transform] = Map([])
  for key, n in selected {
    let isolated = if key == id {
      { ..n, parent: None, pose: identity, world: identity, }
    } else {
      let parent = frames[n.parent.unwrap()]
      { ..n, world: parent.compose(n.pose), }
    }
    frames[key] = isolated.world
    nodes.push(isolated)
    if n.invocation is Some(_) {
      assets[n.asset] = asset_at(self.assets, n.asset, n.id)
    }
  }
  let plan = refinements(Map([]), assets)
  if self.refinements.original.get(id) is Some(name) {
    plan.original[id] = name
  }
  let overrides : Map[String, Obj] = Map([])
  for key, _ in selected {
    if self.overrides.get(key) is Some(v) {
      overrides[key] = v
    }
  }
  {
    ..self,
    nodes,
    assets,
    overrides,
    seen: Map([]),
    refinements: plan,
    warnings: [],
  }
}

///|
fn Scene::node_source(self : Scene, n : Node) -> String {
  match n.part {
    Some(p) => p.source
    None =>
      match self.assets[n.asset].kind {
        Built(e, _) => e.id
        Group(_, _) => "recipe/group@1"
        External(key, version) => key + "@" + version
      }
  }
}

///|
fn Scene::describe_node(self : Scene, n : Node) -> Json {
  let source = self.node_source(n)
  {
    "draftAsset": self.refinements.original
    .get(n.id)
    .map(Json::string)
    .unwrap_or(Json::null()),
    "id": n.id,
    "parent": n.parent.map(Json::string).unwrap_or(Json::null()),
    "asset": n.asset,
    "source": source,
    "pose": transform_json(n.pose),
    "seed": n.seed,
    "footprint": dimensions(n.bounds),
    "params": Json::object(n.config),
    "edit": {
      "id": n.id,
      "asset": n.asset,
      "params": Json::object(self.overrides.get_or_default(n.id, Map([]))),
    },
  }
}

///|
fn Scene::focus_owner(self : Scene, id : String) -> Node raise {
  let mut owner = self.node(id)
  while owner.invocation is None {
    guard owner.parent is Some(parent) else {
      raise @forge.Invalid(id + ": no recipe owner")
    }
    owner = self.node(parent)
  }
  owner
}

///|
/// Only the owning call's definition closure enters the portable replay.
/// Include all mixed candidates, even if this particular draw skips them.
pub fn Scene::focus(
  self : Scene,
  expanded : Json,
  id : String,
  raw? : Json,
  frame~ : @forge.Transform = @forge.at(0, 0, 0),
) -> Json raise {
  let root = self.node(id)
  let owner = self.focus_owner(id)
  let call = owner.invocation.unwrap()
  let branch = self.branch(owner.id)
  let (patch, inherited) = self.project_defaults(owner, branch, call.patch)
  let needed : Map[String, Bool] = Map([])
  fn visit_asset(key : String) -> Unit raise {
    if needed.contains(key) {
      return
    }
    needed[key] = true
    if asset_at(self.assets, key, id).kind is Group(children, _) {
      for c in children {
        for candidate in c.candidates() {
          visit_asset(candidate)
        }
      }
    }
  }
  visit_asset(owner.asset)
  let defs = []
  for item in arr(obj(expanded, "recipe", ""), "assets", "recipe") {
    if item is Object(m) &&
      m.get("id") is Some(String(key)) &&
      needed.contains(key) {
      if key == owner.asset && !inherited.is_empty() {
        let copy = m.copy()
        let defaults = params(m, "childDefaults", key).copy()
        for rel, edit in inherited {
          put_default(defaults, rel, edit.asset, edit.params)
        }
        copy["childDefaults"] = Json::object(defaults)
        defs.push(Json::object(copy))
      } else {
        defs.push(item)
      }
    }
  }
  let edits : Array[Json] = []
  for key, n in branch {
    if self.overrides.get(key) is Some(patch) {
      edits.push({ "id": key, "asset": n.asset, "params": Json::object(patch) })
    }
  }
  let reservation = call.reserve.map(dimensions).unwrap_or(Json::null())
  let context : Array[Json] = []
  let mut parent = root.parent
  while parent is Some(key) {
    let p = self.node(key)
    needed[p.asset] = true
    context.push(self.describe_node(p))
    parent = p.parent
  }
  let refs : Obj = Map([])
  if raw is Some(Object(doc)) && doc.get("assets") is Some(Array(items)) {
    for item in items {
      if item is Object(a) &&
        a.get("id") is Some(String(name)) &&
        needed.contains(name) &&
        a.get("ref") is Some(v) {
        refs[name] = v
      }
    }
  }
  {
    "format": 1,
    "refs": Json::object(refs),
    "id": id,
    "selected": self.describe_node(root),
    "world": transform_json(frame.compose(root.world)),
    "ancestors": context,
    "owner": owner.id,
    "asset": owner.asset,
    "seed": call.branch,
    "patch": Json::object(patch),
    "reserve": reservation,
    "assets": defs,
    "edits": edits,
  }
}

///|
pub fn Scene::focus_edits(self : Scene) -> Json raise {
  guard self.nodes is [root, ..] else { raise @forge.Invalid("empty focus") }
  let out : Obj = Map([])
  for n in self.nodes {
    out[relative_key(root.id, n.id)] = Json::empty_object()
  }
  Json::object(out)
}

///|
pub fn Scene::focus_layout(self : Scene) -> Json raise {
  guard self.nodes is [root, ..] else { raise @forge.Invalid("empty focus") }
  let layout = self.layout()
  let rows = arr(obj(layout, "layout", ""), "instances", "layout")
  for i, n in self.nodes {
    let row = obj(rows[i], "instance", "")
    let info = obj(self.describe_node(n), "selection", "")
    for k in ["source", "footprint", "edit"] {
      row[k] = info[k]
    }
    row["key"] = Json::string(relative_key(root.id, n.id))
  }
  layout
}

///|
/// Merge sparse instance edits without changing the caller's document.
/// Unmentioned values, including nested group rule options, stay live.
pub fn merge_edits(data : Json, changes : Array[Json]) -> Json raise {
  let doc = obj(data, "recipe", "").copy()
  let edits = if doc.contains("edits") {
    arr(doc, "edits", "recipe").copy()
  } else {
    []
  }
  let positions : Map[String, Int32] = Map([])
  for i, item in edits {
    let id = str(obj(item, "edits", ""), "id", "edits")
    if positions.contains(id) {
      raise @forge.Invalid("duplicate edit " + id)
    }
    positions[id] = i
  }
  for item in changes {
    let change = obj(item, "edit", "id asset params")
    let id = str(change, "id", "edit")
    if positions.get(id) is Some(i) {
      let old = obj(edits[i], id, "").copy()
      if str(old, "asset", id) != str(change, "asset", id) {
        raise @forge.Invalid(id + ": edit target changed")
      }
      old["params"] = Json::object(
        overlay(params(old, "params", id), params(change, "params", id)),
      )
      edits[i] = Json::object(old)
    } else {
      positions[id] = edits.length()
      edits.push(item)
    }
  }
  doc["edits"] = Json::array(edits)
  Json::object(doc)
}

///|
fn Scene::changes(self : Scene, id : String, delta : Json) -> Array[Json] raise {
  let allowed : Map[String, Node] = Map([])
  for key, n in self.branch(id) {
    allowed[relative_key(id, key)] = n
  }
  let edits : Array[Json] = []
  for key, v in obj(delta, "edit.json", "") {
    guard allowed.get(key) is Some(n) else {
      raise @forge.Invalid(
        "edit.json: outside selection or missing child " + key,
      )
    }
    if !obj(v, "edit.json." + key, "").is_empty() {
      edits.push({ "id": n.id, "asset": n.asset, "params": v })
    }
  }
  edits
}

///|
fn same_bounds(a : @forge.Footprint, b : @forge.Footprint) -> Bool {
  a.size == b.size &&
  a.radius == b.radius &&
  a.cylinder_height == b.cylinder_height &&
  a.anchor == b.anchor
}

///|
/// A component can close over a child's values in its own draw function.
/// Compare only within the replayed SDK call, never mesh the entire zone.
fn local_prototype(n : Node) -> Prepared? raise {
  if n.part is Some(p) && p.draw is Some(draw) {
    Some(prototype(draw(), p.bounds.anchor, n.id, p.normal))
  } else {
    None
  }
}

///|
/// The unchanged case needs no JSON. If the numeric buffers differ, retain
/// the original serialized comparison (including numeric formatting).
fn same_local_geometry(a : Node, b : Node) -> Bool raise {
  match (local_prototype(a), local_prototype(b)) {
    (None, None) => true
    (Some(left), Some(right)) =>
      left == right || left.encode() == right.encode()
    _ => false
  }
}

///|
/// An edited SDK child can drive its parent's sockets or other children.
/// Reject those changes outside this selection; ask to select the parent.
pub fn Scene::check_focus(
  self : Scene,
  next : Scene,
  id : String,
) -> Unit raise {
  self.check_scope(next, id, false)
}

///|
fn Scene::check_scope(
  self : Scene,
  next : Scene,
  id : String,
  verify_draw : Bool,
  swap~ : Bool = false,
) -> Unit raise {
  self.check_branches(next, [id], verify_draw, swap)
}

///|
fn Scene::branches(
  self : Scene,
  roots : Array[String],
) -> Map[String, Node] raise {
  let keys : Map[String, Bool] = Map([])
  for key in roots {
    keys[key] = true
  }
  let selected : Map[String, Node] = Map([])
  for n in self.nodes {
    if keys.contains(n.id) || (n.parent is Some(p) && selected.contains(p)) {
      selected[n.id] = n
      keys.remove(n.id)
    }
  }
  for key, _ in keys {
    raise @forge.Invalid("stale or missing instance " + key)
  }
  selected
}

///|
/// Shared by isolated edits and additions to an existing scene.
fn Scene::same_instance(
  self : Scene,
  prev : Node,
  next : Scene,
  n : Node,
) -> Bool {
  prev.asset == n.asset &&
  self.node_source(prev) == next.node_source(n) &&
  self.overrides.get(n.id) == next.overrides.get(n.id) &&
  prev.parent == n.parent &&
  prev.seed == n.seed &&
  prev.pose == n.pose &&
  prev.config == n.config &&
  same_bounds(prev.bounds, n.bounds) &&
  prev.part.map(p => (p.slot, p.external)) ==
  n.part.map(p => (p.slot, p.external)) &&
  prev.part.map(p => p.sockets) == n.part.map(p => p.sockets)
}

///|
fn Scene::check_branches(
  self : Scene,
  next : Scene,
  roots : Array[String],
  verify_draw : Bool,
  swap : Bool,
) -> Unit raise {
  let old = self.branches(roots)
  let updated = next.branches(roots)
  for id in roots {
    let a = old[id]
    let b = updated[id]
    if (!swap && a.asset != b.asset) ||
      a.parent != b.parent ||
      a.seed != b.seed ||
      a.pose != b.pose {
      raise @forge.Invalid(id + ": selected placement changed")
    }
    let reserve = match a.invocation {
      Some(call) => call.reserve
      None => None
    }
    if !swap {
      b.bounds.check_slot(a.bounds, id, reserve?)
    }
  }
  let outside : Map[String, Node] = Map([])
  for n in self.nodes {
    if !old.contains(n.id) {
      outside[n.id] = n
    }
  }
  for n in next.nodes {
    if updated.contains(n.id) {
      continue
    }
    guard outside.get(n.id) is Some(prev) && self.same_instance(prev, next, n) else {
      raise @forge.Invalid(
        n.id + ": changed outside selection, focus a parent instead",
      )
    }
    if verify_draw && !same_local_geometry(prev, n) {
      raise @forge.Invalid(
        n.id + ": geometry changed outside selection, focus a parent instead",
      )
    }
    outside.remove(n.id)
  }
  for key, _ in outside {
    raise @forge.Invalid(key + ": removed outside selection")
  }
  // Keep unchanged legacy overhangs valid. Recheck new or moved volumes
  // against the actual placement's enclosing box, including cylinder caps.
  let table : Map[String, Node] = Map([])
  for n in next.nodes {
    table[n.id] = n
  }
  for key, n in updated {
    let unchanged = old.get(key) is Some(prev) &&
      n.world == prev.world &&
      same_bounds(n.bounds, prev.bounds)
    let mut parent = n.parent
    while parent is Some(p) {
      let group = table[p]
      let same_parent = !updated.contains(p) ||
        (
          old.get(p) is Some(prev) &&
          same_bounds(group.bounds, prev.bounds) &&
          group.world == prev.world
        )
      if !(unchanged && same_parent) &&
        (group.bounds.size is Some(_) || group.bounds.radius is Some(_)) &&
        !fits_replacement(
          group.world.inverse().compose(n.world),
          n,
          group.bounds,
        ) {
        raise @forge.Invalid(
          key +
          ": exceeds parent " +
          p +
          ", footprint " +
          dimensions(n.bounds).stringify() +
          ", available " +
          dimensions(group.bounds).stringify(),
        )
      }
      parent = group.parent
    }
  }
}

///|
/// Rebuild the original invocation with its original path and branch seed.
/// No project lookup or file I/O occurs during preview.
pub fn preview_focus(
  snapshot : Json,
  delta : Json,
  book : @forge.Catalog,
) -> (Scene, Array[Json]) raise {
  let at = "focus"
  let spec = obj(
    snapshot, at, "format refs id selected world ancestors owner asset seed patch reserve assets edits",
  )
  ignore(@forge.number(value(spec, "format"), "focus.format", 1, 1))
  let id = str(spec, "id", at)
  let owner = str(spec, "owner", at)
  let asset = str(spec, "asset", at)
  let reserve = match value(spec, "reserve") {
    Null => None
    v => {
      let m = obj(v, "focus.reserve", "radius size anchor cylinderHeight")
      let anchor = @forge.vector(
        value(m, "anchor"),
        "focus.anchor",
        -1.0e12,
        1.0e12,
      )
      if value(m, "size") is Null {
        Some(
          @forge.footprint(
            radius=@forge.number(value(m, "radius"), "focus.reserve", 0, 1.0e12),
            anchor~,
          ),
        )
      } else {
        Some(
          @forge.footprint(
            size=@forge.vector(value(m, "size"), "focus.reserve", 0, 1.0e12),
            anchor~,
          ),
        )
      }
    }
  }
  let call : Invocation = {
    branch: seed(spec, at),
    patch: params(spec, "patch", at),
    reserve,
  }
  let data : Json = {
    "format": 1,
    "seed": call.branch,
    "assets": arr(spec, "assets", at),
    "edits": arr(spec, "edits", at),
    "scene": [],
  }
  fn replay(data : Json) -> Scene raise {
    let scene = assemble(data, book, replay=(owner, asset, call))
    if spec.get("selected") is Some(Object(selected)) &&
      selected.get("draftAsset") is Some(String(name)) {
      scene.refinements.original[id] = name
    }
    scene
  }
  let before = replay(data)
  let edits = before.changes(id, delta)
  if edits.is_empty() {
    return (before.isolate(id), edits)
  }
  let result = replay(merge_edits(data, edits))
  before.check_scope(result, id, true)
  (result.isolate(id), edits)
}

///|
/// Overlay a candidate on the current working draft without mutating it.
/// The same two-level rule merge applies to saved edits and trial edits.
pub fn overlay_focus(base : Json, delta : Json) -> Json raise {
  let merged = obj(base, "edit.json", "").copy()
  for key, patch in obj(delta, "candidate.edit", "") {
    merged[key] = Json::object(
      overlay(
        params(merged, key, "edit.json"),
        obj(patch, "candidate.edit." + key, ""),
      ),
    )
  }
  Json::object(merged)
}

///|
/// Conservative local replay. The caller must separately establish that
/// the zone came from the same frozen plan, slots and runtime. Only the
/// selected node may change parameters. Check even hidden cylinder heights
/// and component sockets, which a layout-only comparison cannot prove.
pub fn Scene::check_local(
  self : Scene,
  next : Scene,
  id : String,
) -> Unit raise {
  self.check_focus(next, id)
  guard self.nodes.length() == next.nodes.length() else {
    raise @forge.Invalid(id + ": structure changed, use full review")
  }
  for i, a in self.nodes {
    let b = next.nodes[i]
    guard a.id == b.id &&
      a.asset == b.asset &&
      a.parent == b.parent &&
      a.seed == b.seed &&
      a.pose == b.pose &&
      a.world == b.world &&
      self.node_source(a) == next.node_source(b) &&
      same_bounds(a.bounds, b.bounds) &&
      a.part.map(p => (p.external, p.slot, p.sockets)) ==
      b.part.map(p => (p.external, p.slot, p.sockets)) &&
      (
        a.id == id ||
        (
          a.config == b.config &&
          self.overrides.get(a.id) == next.overrides.get(a.id)
        )
      ) else {
      raise @forge.Invalid(
        a.id + ": contract or other node changed, use full review",
      )
    }
  }
  if self.overrides.get(id) == next.overrides.get(id) {
    raise @forge.Invalid(id + ": no change to override")
  }
}
