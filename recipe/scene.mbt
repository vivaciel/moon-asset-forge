///|
priv struct Node {
  id : String
  parent : String?
  asset : String
  pose : @forge.Transform
  world : @forge.Transform
  seed : Int32
  config : Obj
}

///|
priv struct Edit {
  asset : String
  params : Obj
  path : String
}

///|
pub struct Scene {
  priv assets : Map[String, Asset]
  priv nodes : Array[Node]
  priv seen : Map[String, Bool]
  priv edits : Map[String, Edit]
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
fn Scene::place(
  self : Scene,
  id : String,
  name : String,
  t : @forge.Transform,
  parent : Node?,
  branch : Int32,
  patch : Obj,
  path : String,
) -> Unit raise {
  if self.nodes.length() >= 20000 {
    raise @forge.Invalid(path + ": instance budget exceeded")
  }
  if self.seen.contains(id) {
    raise @forge.Invalid(path + ": duplicate ID " + id)
  }
  self.seen[id] = true
  let a = asset_at(self.assets, name, path)
  let (input, at) = match self.edits.get(id) {
    Some(edit) => {
      if edit.asset != name {
        raise @forge.Invalid(edit.path + ".asset: target changed " + id)
      }
      validate_patch(
        self.assets,
        name,
        edit.params,
        edit.path + ".params",
        Map([]),
      )
      self.edits.remove(id)
      (merge(patch, edit.params), edit.path + ".params")
    }
    None => (patch, path + ".override")
  }
  let config = match a.kind {
    Built(entry, defaults) =>
      merge(defaults, entry.resolve(input, at, override_only=true))
    External(_, _) => {
      if !input.is_empty() {
        raise @forge.Invalid(at + ": external asset has no parameters")
      }
      input
    }
    Group(_) => input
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
  }
  self.nodes.push(node)
  if a.kind is Group(children) {
    for child in children {
      self.place(
        id + "/" + child.name,
        child.asset,
        {
          ..child.pose,
          position: child.pose.position.plus(a.bounds.anchor.times(-1)),
        },
        Some(node),
        branch,
        merge(child.patch, input),
        path,
      )
    }
  }
}

///|
pub fn build(data : Json, book : @forge.Catalog) -> Scene raise {
  let root = obj(
    data, "recipe", "format seed assets scene edits about namespace version",
  )
  ignore(@forge.number(value(root, "format"), "format", 1, 1))
  let base = seed(root, "recipe")
  let assets : Map[String, Asset] = Map([])
  for i, j in arr(root, "assets", "recipe") {
    let path = "assets[\{i}]"
    let name = identifier(obj(j, path, ""), path)
    if assets.contains(name) {
      raise @forge.Invalid(path + ".id: duplicate " + name)
    }
    assets[name] = read_asset(j, path, book)
  }
  let state : Map[String, Int32] = Map([])
  for name, a in assets {
    ignore(visit(assets, name, a.path, state, 0))
    check_footprint(a.bounds, a.path)
    if a.kind is Group(children) {
      for i, c in children {
        validate_patch(
          assets,
          c.asset,
          c.patch,
          "\{a.path}.children[\{i}].override",
          Map([]),
        )
      }
    }
  }
  let scene : Scene = {
    assets,
    nodes: [],
    seen: Map([]),
    edits: Map([]),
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
      scene.edits[id] = {
        asset: str(m, "asset", path),
        params: params(m, "params", path),
        path,
      }
    }
  }
  let names : Map[String, Bool] = Map([])
  for i, j in arr(root, "scene", "recipe") {
    let path = "scene[\{i}]"
    let rule = obj(j, path, "").contains("rule")
    let common = "id asset position yaw pitch scale override seed"
    let m = obj(
      j,
      path,
      if rule {
        common + " rule params width depth"
      } else {
        common
      },
    )
    let id = identifier(m, path)
    if names.contains(id) {
      raise @forge.Invalid(path + ".id: duplicate " + id)
    }
    names[id] = true
    let name = str(m, "asset", path)
    let a = asset_at(assets, name, path)
    let patch = params(m, "override", path)
    validate_patch(assets, name, patch, path + ".override", Map([]))
    let t = pose(m, path)
    let branch = @forge.derive_seed(
      base,
      id + "#" + seed_or_zero(m, path).to_string(),
    )
    if rule {
      let e = @forge.lookup(book, str(m, "rule", path), path + ".rule")
      guard e.algorithm is Rule(run) else {
        raise @forge.Invalid(path + ".rule: expected rule")
      }
      let p = e.resolve(params(m, "params", path), path + ".params")
      let width = @forge.number(value(m, "width"), path + ".width", 0, 10000)
      let depth = @forge.number(value(m, "depth"), path + ".depth", 0, 10000)
      let plan = run({ width, depth, }, a.bounds, p, branch) catch {
        @forge.Invalid(msg) =>
          raise @forge.Invalid(path + " (" + id + "): " + msg)
        err => raise err
      }
      if plan.placements.is_empty() {
        scene.warnings.push(id + ": no units fit")
      }
      for note in plan.warnings {
        scene.warnings.push(id + ": " + note)
      }
      for item in plan.placements {
        if item.key == "" || item.key.contains("/") {
          raise @forge.Invalid(path + ": invalid placement key")
        }
        scene.place(
          id + "/" + item.key,
          name,
          t.compose(item.pose),
          None,
          branch,
          patch,
          path,
        )
      }
    } else {
      scene.place(id, name, t, None, branch, patch, path)
    }
  }
  for id, edit in scene.edits {
    raise @forge.Invalid(edit.path + ".id: stale target " + id)
  }
  scene
}

///|
fn seed_or_zero(m : Obj, path : String) -> Int32 raise {
  if m.contains("seed") {
    seed(m, path)
  } else {
    0
  }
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
      Group(_) => m["source"] = "recipe/group@1"
    }
    assets.push(Json::object(m))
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
    instances.push({
      "id": n.id,
      "parent": n.parent.map(v => Json::string(v)).unwrap_or(Json::null()),
      "asset": n.asset,
      "position": t.position.to_json(),
      "rotation": [q.x, q.y, q.z, t.w],
      "scale": [t.scale, t.scale, t.scale],
      "seed": n.seed,
      "params": Json::object(n.config),
    })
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
pub fn Scene::mesh(self : Scene) -> @forge.Mesh raise {
  let result = @forge.Mesh::new()
  for node in self.nodes {
    let a = asset_at(self.assets, node.asset, node.id)
    match a.kind {
      Group(_) => continue
      External(key, _) =>
        raise @forge.Invalid(node.id + ": missing mesh for " + key)
      Built(e, _) => {
        guard e.algorithm is Generator(_, generate) else {
          raise @forge.Invalid(node.id + ": expected generator")
        }
        let m = generate(node.config, node.seed)
        let start = result.vertices.length()
        if start + m.vertices.length() > 500000 ||
          result.faces.length() + m.faces.length() > 1000000 {
          raise @forge.Invalid(node.id + ": mesh budget exceeded")
        }
        if m.vertices.length() != m.colors.length() || m.faces.is_empty() {
          raise @forge.Invalid(node.id + ": invalid mesh")
        }
        for i, v in m.vertices {
          let p = node.world.apply(v.plus(a.bounds.anchor.times(-1)))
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
      }
    }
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
  guard group.kind is Group(children) && group.bounds.size is Some(size) else {
    return
  }
  for i, child in children {
    let a = asset_at(assets, child.asset, group.path)
    guard a.bounds.size is Some(s) else { continue }
    let mut outside = false
    for x in [-s.x / 2, s.x / 2] {
      for y in [0.0, s.y] {
        for z in [-s.z / 2, s.z / 2] {
          let p = child.pose
            .apply(@forge.vec(x, y, z))
            .plus(group.bounds.anchor.times(-1))
          if p.x.abs() > size.x / 2 + 1.0e-8 ||
            p.z.abs() > size.z / 2 + 1.0e-8 ||
            p.y < -1.0e-8 ||
            p.y > size.y + 1.0e-8 {
            outside = true
          }
        }
      }
    }
    if outside {
      warnings.push("\{group.path}.children[\{i}] exceeds group size")
    }
  }
}
