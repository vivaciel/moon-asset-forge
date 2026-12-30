///|
type Obj = Map[String, Json]

///|
fn obj(j : Json, path : String, keys : String) -> Obj raise {
  guard j is Object(m) else { raise @forge.Invalid(path + ": expected object") }
  if keys != "" {
    for k, _ in m {
      if k == "" ||
        k.contains(" ") ||
        !(" " + keys + " ").contains(" " + k + " ") {
        raise @forge.Invalid(path + "." + k + ": unknown field")
      }
    }
  }
  m
}

///|
fn arr(m : Obj, key : String, path : String) -> Array[Json] raise {
  guard m.get(key) is Some(Array(a)) else {
    raise @forge.Invalid(path + "." + key + ": expected array")
  }
  a
}

///|
fn str(m : Obj, key : String, path : String) -> String raise {
  guard m.get(key) is Some(String(s)) && s.length() > 0 && s.length() <= 256 else {
    raise @forge.Invalid(path + "." + key + ": expected nonempty string")
  }
  s
}

///|
fn identifier(m : Obj, path : String) -> String raise {
  let id = str(m, "id", path)
  if id.contains("/") {
    raise @forge.Invalid(path + ".id: slash reserved for paths")
  }
  id
}

///|
fn value(m : Obj, key : String) -> Json {
  m.get_or_default(key, Json::null())
}

///|
fn params(m : Obj, key : String, path : String) -> Obj raise {
  obj(m.get_or_default(key, Json::empty_object()), path + "." + key, "")
}

///|
fn seed(m : Obj, path : String) -> Int32 raise {
  let n = @forge.number(value(m, "seed"), path + ".seed", 0, 2147483647)
  if n != n.floor() {
    raise @forge.Invalid(path + ".seed: expected integer")
  }
  n.to_int()
}

///|
fn pose(m : Obj, path : String) -> @forge.Transform raise {
  if m.get("scale") is Some(Array(_)) {
    raise @forge.Invalid(
      path +
      ".scale: expected number in [0.001, 100]。等比缩放用一个数，分别调宽高深请改资产尺寸",
    )
  }
  @forge.transform(
    @forge.vector(
      m.get_or_default("position", [0, 0, 0]),
      path + ".position",
      -100000,
      100000,
    ),
    yaw=@forge.number(m.get_or_default("yaw", 0), path + ".yaw", -360, 360),
    roll=@forge.number(m.get_or_default("roll", 0), path + ".roll", -360, 360),
    pitch=@forge.number(
      m.get_or_default("pitch", 0),
      path + ".pitch",
      -360,
      360,
    ),
    scale=@forge.number(
      m.get_or_default("scale", 1),
      path + ".scale",
      0.001,
      100,
    ),
  )
}

///|
priv struct Child {
  align : String?
  contact : String?
  fit : Double?
  pin : String?
  mount : Mount?
  name : String
  asset : String
  pose : @forge.Transform
  patch : Obj
  layout : Layout?
  slot_defaults : Obj
  slots : Array[@forge.Placement]?
  follow : String?
  mix : Array[(String, Double)]
  reserve : @forge.Footprint?
  seed : Int32?
  path : String
}

///|
priv enum Source {
  Built(@forge.Entry, Obj)
  External(String, String)
  Group(Array[Child], Obj)
}

///|
priv struct Asset {
  kind : Source
  bounds : @forge.Footprint
  path : String
}

///|
fn read_asset(
  j : Json,
  path : String,
  book : @forge.Catalog,
  runtime : @forge.Runtime,
) -> Asset raise {
  let raw = obj(j, path, "")
  if raw.contains("source") {
    let m = obj(j, path, "id source params childDefaults")
    let entry = @forge.lookup(book, str(m, "source", path), path + ".source")
    if entry.algorithm is Component(_, _) {
      let p = entry.resolve(params(m, "params", path), path + ".params")
      let bounds = runtime.run(path, entry.id, p, 0, preview=true).bounds
      return { kind: Built(entry, p), bounds, path, }
    }
    guard entry.algorithm is Generator(describe, _) else {
      raise @forge.Invalid(path + ".source: expected generator")
    }
    let p = entry.resolve(params(m, "params", path), path + ".params")
    let bounds = describe(p) catch {
      @forge.Invalid(msg) => raise @forge.Invalid(path + ".params: " + msg)
      e => raise e
    }
    return { kind: Built(entry, p), bounds, path, }
  }
  let anchor = @forge.vector(
    raw.get_or_default("anchor", [0, 0, 0]),
    path + ".anchor",
    -100,
    100,
  )
  let bounds = if raw.contains("radius") {
    if raw.contains("size") {
      raise @forge.Invalid(path + ": use radius or size")
    }
    @forge.footprint(
      radius=@forge.number(value(raw, "radius"), path + ".radius", 0.001, 100),
      anchor~,
    )
  } else {
    @forge.footprint(
      size=@forge.vector(value(raw, "size"), path + ".size", 0.001, 100),
      anchor~,
    )
  }
  if raw.contains("external") {
    let m = obj(j, path, "id external version size radius anchor")
    let key = str(m, "external", path)
    if key.has_prefix("/") ||
      key.contains(":") ||
      key.contains("\\") ||
      key.contains("..") {
      raise @forge.Invalid(path + ".external: expected logical resource key")
    }
    return { kind: External(key, str(m, "version", path)), bounds, path, }
  }
  let m = obj(
    j, path, "id children size radius anchor params spaces childDefaults",
  )
  let spaces = read_spaces(m, path)
  let children : Array[Child] = []
  let names : Map[String, Bool] = Map([])
  for i, item in arr(m, "children", path) {
    let at = "\{path}.children[\{i}]"
    let child = read_child(item, at, book, spaces, names)
    children.push(child)
  }
  if children.is_empty() {
    raise @forge.Invalid(path + ".children: empty")
  }
  let ordered = children.filter(c => c.mount is None)
  ordered.append(children.filter(c => c.mount is Some(_)))
  { kind: Group(ordered, params(m, "params", path)), bounds, path, }
}

///|
fn asset_at(
  assets : Map[String, Asset],
  name : String,
  path : String,
) -> Asset raise {
  guard assets.get(name) is Some(a) else {
    raise @forge.Invalid(path + ".asset: missing " + name)
  }
  a
}

///|
fn visit(
  assets : Map[String, Asset],
  name : String,
  path : String,
  state : Map[String, Int32],
  depth : Int32,
) -> Int32 raise {
  if depth > 32 {
    raise @forge.Invalid(path + ": nesting exceeds 32")
  }
  let a = asset_at(assets, name, path)
  match state.get(name) {
    Some(-1) => raise @forge.Invalid(path + ".asset: cycle at " + name)
    Some(n) => return n
    None => ()
  }
  state[name] = -1
  let mut height = 1
  if a.kind is Group(children, _) {
    for i, c in children {
      let at = "\{a.path}.children[\{i}]"
      for candidate in c.candidates() {
        height = height.max(1 + visit(assets, candidate, at, state, depth + 1))
      }
      if height > 32 {
        raise @forge.Invalid(at + ": nesting exceeds 32")
      }
    }
  }
  state[name] = height
  height
}

///|
/// Check patches even when a rule yields no placements or an edit shadows
/// the field. Visit each reachable definition once per nonempty patch.
fn validate_patch(
  assets : Map[String, Asset],
  name : String,
  patch : Obj,
  path : String,
  checked : Map[String, Bool],
  reserve? : @forge.Footprint,
) -> Unit raise {
  if patch.is_empty() {
    return
  }
  let a = asset_at(assets, name, path)
  if reserve is None || a.kind is Group(_, _) {
    if checked.contains(name) {
      return
    }
    checked[name] = true
  }
  match a.kind {
    Built(e, base) =>
      if reserve is Some(_) && e.algorithm is Generator(describe, _) {
        describe(e.resolve(merge(base, patch), path)).check_slot(
          a.bounds,
          path,
          reserve?,
        )
      } else if e.algorithm is Component(_, _) {
        ignore(e.resolve(merge(base, patch), path))
      } else {
        ignore(e.refine(base, patch, path, a.bounds))
      }
    External(_, _) =>
      raise @forge.Invalid(path + ": external asset has no parameters")
    Group(children, _) => {
      let (common, _) = split_group(children, patch, path)
      for child in children {
        for candidate in child.candidates() {
          validate_patch(
            assets,
            candidate,
            common,
            path,
            checked,
            reserve?=child.reservation(),
          )
        }
      }
    }
  }
}

///|
fn Child::reservation(self : Child) -> @forge.Footprint? {
  self.reserve
}

///|
fn Child::candidates(self : Child) -> Array[String] {
  if !self.mix.is_empty() {
    self.mix.map(item => item.0)
  } else {
    [self.asset]
  }
}
