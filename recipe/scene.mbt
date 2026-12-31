///|
priv struct Node {
  id : String
  parent : String?
  asset : String
  pose : @forge.Transform
  world : @forge.Transform
  seed : Int32
  config : Obj
  bounds : @forge.Footprint
  part : @forge.Part?
  invocation : Invocation?
}

///|
priv struct Edit {
  asset : String
  params : Obj
  path : String
}

///|
pub struct Scene {
  priv runtime : @forge.Runtime
  priv alignments : Map[String, (String, @forge.Transform)]
  priv siblings : Map[String, Node]
  priv mounts : Map[String, Json]
  priv assets : Map[String, Asset]
  priv nodes : Array[Node]
  priv mut calls : Int32
  priv seen : Map[String, Bool]
  priv batches : Map[String, String]
  priv edits : Map[String, Edit]
  priv defaults : Map[String, Map[String, Edit]]
  priv overrides : Map[String, Obj]
  priv refinements : Refinements
  warnings : Array[String]
}

///|
fn merge(base : Obj, patch : Obj) -> Obj {
  let out = base.copy()
  for k, v in patch {
    out[k] = v
  }
  out
}

///|
fn Scene::place_asset(
  self : Scene,
  id : String,
  name : String,
  t : @forge.Transform,
  parent : Node?,
  branch : Int32,
  patch : Obj,
  path : String,
  pin_top~ : Bool = false,
  contact~ : Contact? = None,
  strict~ : Bool = false,
  reserve? : @forge.Footprint,
) -> Unit raise {
  if self.nodes.length() >= 20000 {
    raise @forge.Invalid(path + ": instance budget exceeded")
  }
  if self.seen.contains(id) {
    raise @forge.Invalid(path + ": duplicate ID " + id)
  }
  self.seen[id] = true
  let a = asset_at(self.assets, name, path)
  self.begin_defaults(id, name)
  let invocation : Invocation = { branch, patch, reserve, }
  let (input, at) = match self.edits.get(id) {
    Some(edit) => {
      if edit.asset != name {
        raise @forge.Invalid(
          edit.path +
          ".asset: target changed " +
          id +
          "，请核对该件的定义名和 edits.asset",
        )
      }
      validate_patch(
        self.assets,
        name,
        edit.params,
        edit.path + ".params",
        Map([]),
        reserve?,
      )
      self.edits.remove(id)
      (overlay(patch, edit.params), edit.path + ".params")
    }
    None => (patch, path + ".override")
  }
  if a.kind is Built(e, base) &&
    (e.algorithm is Component(_, _) || reserve is Some(_)) {
    let part = self.runtime.run(
      id,
      e.id,
      merge(base, input),
      @forge.derive_seed(branch, id),
    )
    if strict || parent is Some(_) {
      part.bounds.check_slot(a.bounds, id, reserve?)
    }
    // Resolve placement against the actual part after local edits.
    let actual = if contact is Some(_) {
      contact_adjust(t, part.bounds, contact, id)
    } else if pin_top {
      pin_pose(id, t, part.bounds)
    } else if self.alignments.get(id) is Some((mode, _)) {
      // Restore the input coordinate frame from the actual resolved path.
      let origin = if mode == "drawing" {
        guard part.source == "forge/sweep@1" &&
          part.config.get("path") is Some(Array([start, ..])) else {
          raise @forge.Invalid(id + ": align drawing 仅用于扫掠")
        }
        @forge.vector(start, id, -10000, 10000)
      } else {
        @forge.vec(0, 0, 0)
      }
      let linear = { ..t, position: @forge.vec(0, 0, 0), }
      let shift = linear.apply(part.frame(0).position.plus(origin.times(-1)))
      { ..t, position: t.position.plus(shift.times(-1)), }
    } else {
      t
    }
    self.insert_part(part.place(actual), name, parent, invocation~)
    self.end_defaults(id, name)
    return
  }
  if self.alignments.get(id) is Some((mode, _)) && mode != "center" {
    raise @forge.Invalid(
      id + ": align requires a component with a path frame provider",
    )
  }
  let (config, bounds) = match a.kind {
    Built(entry, defaults) =>
      entry.refine_measured(defaults, input, at, a.bounds)
    External(_, _) => {
      if !input.is_empty() {
        raise @forge.Invalid(at + ": external asset has no parameters")
      }
      (input, a.bounds)
    }
    Group(_, defaults) => (overlay(defaults, input), a.bounds)
  }
  let t = if pin_top {
    pin_pose(id, t, bounds)
  } else {
    contact_adjust(t, bounds, contact, id)
  }
  let world = match parent {
    Some(n) => n.world.compose(t)
    None => t
  }
  let node : Node = {
    id,
    parent: parent.map(n => n.id),
    asset: name,
    pose: t,
    world,
    seed: @forge.derive_seed(branch, id),
    config,
    bounds,
    part: None,
    invocation: Some(invocation),
  }
  self.nodes.push(node)
  if a.kind is Group(children, _) {
    let (common, rules) = split_group(children, config, at)
    let plans = Map([])
    for child in children {
      self.expand_child(
        child,
        plans,
        Some(node),
        a.bounds.anchor,
        common,
        params(rules, child.name, at),
        branch,
      )
    }
  }
  self.end_defaults(id, name)
}

///|
pub fn build(
  data : Json,
  book : @forge.Catalog,
  draft~ : Bool = false,
) -> Scene raise {
  let source = recipe_source(data, draft~)
  let source = if source is Object(doc) && doc.contains("repeat") {
    Project::new().drawing(source, book)
  } else {
    source
  }
  build_scene(source, book, draft, _ => ())
}

///|
fn assemble(
  data : Json,
  book : @forge.Catalog,
  replay? : (String, String, Invocation),
  route? : (RoutedSlot) -> Unit raise,
  capture? : (String, SharedSlots) -> Unit raise,
  roads? : RoadPass,
) -> Scene raise {
  let root = obj(
    data, "recipe", "format seed seedScope assets scene edits about namespace version spaces refine",
  )
  ignore(@forge.number(value(root, "format"), "format", 1, 1))
  if root.contains("seedScope") && root.get("seedScope") != Some("shared") {
    raise @forge.Invalid("seedScope: expected shared")
  }
  let base = seed(root, "recipe")
  let edits : Map[String, Edit] = Map([])
  let runtime = @forge.Runtime::new(book, patch=(id, source) => {
    guard edits.get(id) is Some(edit) else { return Map([]) }
    if edit.asset != source {
      raise @forge.Invalid(
        edit.path +
        ".asset: target changed " +
        id +
        "，请核对该件的定义名和 edits.asset",
      )
    }
    edits.remove(id)
    edit.params
  })
  let defaults : Map[String, Map[String, Edit]] = Map([])
  let assets : Map[String, Asset] = Map([])
  for i, j in arr(root, "assets", "recipe") {
    let path = "assets[\{i}]"
    let raw = obj(j, path, "")
    let name = identifier(raw, path)
    let definition = drawing_definition(raw, path + " (" + name + ")")
    if definition.contains("childDefaults") {
      defaults[name] = read_defaults(definition, path)
    }
    if assets.contains(name) {
      raise @forge.Invalid(path + ".id: duplicate " + name)
    }
    assets[name] = read_asset(Json::object(definition), path, book, runtime) catch {
      @forge.Invalid(msg) => raise @forge.Invalid(name + " · " + msg)
      err => raise err
    }
  }
  let state : Map[String, Int32] = Map([])
  for name, a in assets {
    ignore(visit(assets, name, a.path, state, 0))
    a.bounds.check(a.path)
    if a.kind is Group(children, defaults) {
      validate_patch(assets, name, defaults, a.path + ".params", Map([]))
      for i, c in children {
        for name in c.candidates() {
          validate_patch(
            assets,
            name,
            c.patch,
            "\{a.path}.children[\{i}].override",
            Map([]),
            reserve?=c.reservation(),
          )
        }
      }
    }
  }
  let scene : Scene = {
    alignments: Map([]),
    siblings: Map([]),
    mounts: Map([]),
    assets,
    nodes: [],
    calls: 0,
    seen: Map([]),
    batches: Map([]),
    edits,
    defaults,
    overrides: Map([]),
    refinements: refinements(root, assets),
    runtime,
    warnings: [],
  }
  for _, a in assets {
    check_envelope(assets, a, scene.warnings)
  }
  if root.contains("edits") {
    for i, j in arr(root, "edits", "recipe") {
      let path = "edits[\{i}]"
      let m = obj(j, path, "id asset params")
      let id = str(m, "id", path)
      if scene.edits.contains(id) {
        raise @forge.Invalid(path + ".id: duplicate " + id)
      }
      // The pending edit is consumed by either the recipe or the SDK
      // runtime. Keep its sparse patch available for exact inspection.
      let patch = params(m, "params", path)
      scene.overrides[id] = patch
      // Replay merges template and zone patches into a synthetic array.
      // Only the instance path is meaningful to the person editing it.
      scene.edits[id] = {
        asset: str(m, "asset", path),
        params: patch,
        path: if replay is Some(_) {
          id
        } else {
          path
        },
      }
    }
  }
  if replay is Some((id, asset, call)) {
    scene.place_asset(
      id,
      asset,
      @forge.at(0, 0, 0),
      None,
      call.branch,
      call.patch,
      id,
      reserve?=call.reserve,
    )
  }
  let spaces = read_spaces(root, "recipe")
  let names : Map[String, Bool] = Map([])
  let plans = Map([])
  let rows = arr(root, "scene", "recipe")
  let order = []
  let later = []
  let mounted = []
  for i, j in rows {
    if j is Object(c) && c.contains("mount") {
      mounted.push(i)
      continue
    }
    if roads is Some(pass) &&
      j is Object(row) &&
      row.get("id") is Some(String(name)) &&
      pass.downstream.contains(name) {
      later.push(i)
    } else {
      order.push(i)
    }
  }
  let barrier = order.length()
  order.append(later)
  order.append(mounted)
  for n, i in order {
    if n == barrier && roads is Some(pass) {
      (pass.connect)(spaces)
    }
    let j = rows[i]
    let path = "scene[\{i}]"
    let child = read_child(j, path, book, spaces, names)
    ignore(asset_at(assets, child.asset, path))
    validate_patch(
      assets,
      child.asset,
      child.patch,
      path + ".override",
      Map([]),
      reserve?=child.reservation(),
    )
    scene.expand_child(
      child,
      plans,
      None,
      @forge.vec(0, 0, 0),
      Map([]),
      Map([]),
      base,
      route?,
    )
    if capture is Some(emit) && child.layout is Some(_) {
      emit(child.name, plans[child.name])
    }
  }
  for id, r in scene.refinements.singles {
    raise @forge.Invalid(r.path + ".id: stale placement " + id)
  }
  for name, r in scene.refinements.kinds {
    if !scene.refinements.matched.contains(name) {
      raise @forge.Invalid(
        r.path + ".asset: no matching top-level placement for " + name,
      )
    }
  }
  for id, edit in scene.edits {
    raise @forge.Invalid(
      edit.path +
      ".id: stale target " +
      id +
      "，请核对名称、批次或点位键，在副本中迁移对应 edits",
    )
  }
  for w in runtime.warnings() {
    scene.warnings.push(w)
  }
  scene
}

///|
pub fn Scene::asset_table(self : Scene) -> Array[Json] {
  let assets : Array[Json] = []
  for id, a in self.assets {
    let b = a.bounds
    let m : Obj = {
      "id": id,
      "size": b.size.map(v => v.to_json()).unwrap_or(Json::null()),
      "radius": b.radius.map(v => Json::number(v)).unwrap_or(Json::null()),
      "anchor": b.anchor.to_json(),
    }
    match a.kind {
      Built(e, p) => {
        m["source"] = Json::string(e.id)
        m["params"] = Json::object(p)
      }
      External(key, v) => {
        m["external"] = Json::string(key)
        m["version"] = Json::string(v)
      }
      Group(_, _) => m["source"] = "recipe/group@1"
    }
    assets.push(Json::object(m))
  }
  let listed : Map[String, Bool] = Map([])
  for n in self.nodes {
    if n.part is Some(part) &&
      !self.assets.contains(n.asset) &&
      !listed.contains(n.asset) {
      listed[n.asset] = true
      assets.push({ "id": n.asset, "source": part.source, "perInstance": true })
    }
  }
  assets
}

///|
pub fn Scene::layout(self : Scene) -> Json {
  let assets = self.asset_table()
  let instances : Array[Json] = []
  for n in self.nodes {
    let t = n.pose
    let q = t.axis
    let row : Obj = {
      "id": n.id,
      "parent": n.parent.map(v => Json::string(v)).unwrap_or(Json::null()),
      "asset": n.asset,
      "position": t.position.to_json(),
      "rotation": [q.x, q.y, q.z, t.w],
      "scale": [t.scale, t.scale, t.scale],
      "seed": n.seed,
      "params": Json::object(n.config),
    }
    if self.refinements.original.get(n.id) is Some(name) {
      row["draftAsset"] = Json::string(name)
    }
    if n.part is Some(part) {
      let b = part.bounds
      row["size"] = b.size.map(v => v.to_json()).unwrap_or(Json::null())
      row["radius"] = b.radius.map(v => Json::number(v)).unwrap_or(Json::null())
      row["anchor"] = b.anchor.to_json()
      let sockets : Obj = Map([])
      for name, t in part.sockets {
        sockets[name] = {
          "position": t.position.to_json(),
          "rotation": [t.axis.x, t.axis.y, t.axis.z, t.w],
          "scale": t.scale,
        }
      }
      row["sockets"] = Json::object(sockets)
      if part.external is Some((key, version)) {
        row["external"] = Json::string(key)
        row["version"] = Json::string(version)
      }
    }
    instances.push(Json::object(row))
  }
  {
    "format": 1,
    "unit": "m",
    "handedness": "right",
    "up": "+Y",
    "forward": "-Z",
    "rotation": "XYZW",
    "transform": "local scale, rotate, translate",
    "random": "forge-seed@1",
    "assets": assets,
    "instances": instances,
  }
}

///|
pub fn Scene::count(self : Scene) -> Int32 {
  self.nodes.length()
}

///|
/// Optional face ranges for baked views. Component children are contiguous
/// and belong to their recipe call, so a visible rim counts for the whole
/// shape. Groups themselves contribute no faces. On success the output
/// array receives (exclusive triangle end, instance ID) in export order.
/// A focused preview attributes the selected subtree to its root and
/// identifies nearby occluders down to the individual SDK component.
pub fn Scene::mesh(
  self : Scene,
  face_ranges? : Array[(Int32, String)],
  focus? : String,
) -> @forge.Mesh raise {
  let result = @forge.Mesh::new()
  let ranges = []
  let selected = if focus is Some(id) { self.branch(id) } else { Map([]) }
  let mut owner = ""
  for node in self.nodes {
    if focus is Some(id) {
      owner = if selected.contains(node.id) { id } else { node.id }
    } else if node.invocation is Some(_) {
      owner = node.id
    }
    guard self.geometry(node) is Some((m, anchor)) else { continue }
    let start = result.vertices.length()
    if start + m.vertices.length() > 500000 ||
      result.faces.length() + m.faces.length() > 1000000 {
      raise @forge.Invalid(node.id + ": mesh budget exceeded")
    }
    if m.vertices.length() != m.colors.length() || m.faces.is_empty() {
      raise @forge.Invalid(node.id + ": invalid mesh")
    }
    for i, v in m.vertices {
      let p = node.world.apply(v.plus(anchor.times(-1)))
      let c = m.colors[i]
      for n in [p.x, p.y, p.z, c.x, c.y, c.z] {
        if !n.is_finite() {
          raise @forge.Invalid(node.id + ": nonfinite mesh")
        }
      }
      result.vertex(p, c)
    }
    for f in m.faces {
      let (i, j, k) = f
      if i < 0 ||
        j < 0 ||
        k < 0 ||
        i >= m.vertices.length() ||
        j >= m.vertices.length() ||
        k >= m.vertices.length() {
        raise @forge.Invalid(node.id + ": invalid face")
      }
      result.faces.push((i + start, j + start, k + start))
    }
    if face_ranges is Some(_) {
      let end = result.faces.length()
      if ranges.last() is Some((_, prev)) && owner == prev {
        ranges[ranges.length() - 1] = (end, owner)
      } else {
        ranges.push((end, owner))
      }
    }
  }
  if face_ranges is Some(dest) {
    dest.clear()
    dest.append(ranges)
  }
  result
}

///|
/// Compare transformed child boxes to the declared group box without
/// generating vertices. This is a conservative envelope, not collision testing.
fn check_envelope(
  assets : Map[String, Asset],
  group : Asset,
  warnings : Array[String],
) -> Unit raise {
  guard group.kind is Group(children, _) && group.bounds.size is Some(size) else {
    return
  }
  for i, child in children {
    if child.align is Some(_) ||
      child.contact is Some(_) ||
      child.mount is Some(_) ||
      child.layout is Some(_) ||
      child.slots is Some(_) ||
      child.follow is Some(_) {
      continue
    }
    let a = asset_at(assets, child.asset, group.path)
    guard a.bounds.size is Some(s) else { continue }
    let t = {
      ..child.pose,
      position: child.pose.position.plus(group.bounds.anchor.times(-1)),
    }
    if !t.fits_box(s, size) {
      warnings.push("\{group.path}.children[\{i}] exceeds group size")
    }
  }
}

///|
/// Compact edit targets without serializing the mesh or the whole layout.
pub fn Scene::find(
  self : Scene,
  query : String,
  frame~ : @forge.Transform = @forge.at(0, 0, 0),
  exact~ : Bool = false,
) -> Array[Json] {
  let matches : Array[Json] = []
  for node in self.nodes {
    let original = self.refinements.original.get_or_default(node.id, node.asset)
    if exact {
      if node.id != query {
        continue
      }
    } else if !node.id.contains(query) &&
      !node.asset.contains(query) &&
      !original.contains(query) {
      continue
    }
    let hit : Obj = {
      "id": node.id,
      "asset": node.asset,
      "worldPosition": frame.apply(node.world.position).to_json(),
      "edit": {
        "id": node.id,
        "asset": node.asset,
        "params": if exact && self.overrides.get(node.id) is Some(patch) {
          Json::object(patch.copy())
        } else {
          Json::empty_object()
        },
      },
    }
    if exact {
      if self.mounts.get(node.id) is Some(info) {
        hit["mount"] = info
      }
      hit["params"] = Json::object(node.config.copy())
      hit["source"] = Json::string(self.node_source(node))
      hit["footprint"] = dimensions(node.bounds)
    }
    if exact && self.alignments.get(node.id) is Some((mode, t)) {
      hit["align"] = Json::string(mode)
      hit[if mode == "start" { "startInParent" } else { "originInParent" }] = t.position.to_json()
    } else if exact &&
      node.parent is None &&
      !(self.mounts.get(node.id) is Some(Object(m)) && m.contains("pin")) {
      hit["refine"] = {
        "id": node.id,
        "asset": original,
        "use": node.asset,
        "at": node.pose.position.to_json(),
      }
    }
    matches.push(Json::object(hit))
  }
  matches
}

///|
fn Scene::insert_part(
  self : Scene,
  part : @forge.Part,
  name : String,
  parent : Node?,
  invocation? : Invocation,
) -> Unit raise {
  if self.nodes.length() >= 20000 {
    raise @forge.Invalid(part.path + ": instance budget exceeded")
  }
  let world = match parent {
    Some(n) => n.world.compose(part.pose)
    None => part.pose
  }
  world.validate(part.path)
  let node : Node = {
    id: part.path,
    parent: parent.map(p => p.id),
    asset: name,
    pose: part.pose,
    world,
    seed: part.seed,
    config: part.config,
    bounds: part.bounds,
    part: Some(part),
    invocation,
  }
  self.nodes.push(node)
  for child in part.children {
    if self.seen.contains(child.path) {
      raise @forge.Invalid(child.path + ": duplicate ID")
    }
    self.seen[child.path] = true
    self.insert_part(child, child.source, Some(node))
  }
}

///|
fn Scene::geometry(
  self : Scene,
  node : Node,
) -> (@forge.Mesh, @forge.Vec)? raise {
  if node.part is Some(part) {
    if part.external is Some((key, _)) {
      raise @forge.Invalid(node.id + ": missing mesh for " + key)
    }
    guard part.draw is Some(draw) else { return None }
    Some((draw(), part.bounds.anchor))
  } else {
    let a = asset_at(self.assets, node.asset, node.id)
    match a.kind {
      Group(_, _) => None
      External(key, _) =>
        raise @forge.Invalid(node.id + ": missing mesh for " + key)
      Built(e, _) => {
        guard e.algorithm is Generator(_, generate) else {
          raise @forge.Invalid(node.id + ": expected generator")
        }
        Some((generate(node.config.copy(), node.seed), a.bounds.anchor))
      }
    }
  }
}
