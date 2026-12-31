///|
priv enum MountAt {
  Along(Double)
  UV(Double, Double)
}

///|
fn read_mount_at(value : Json, path : String, face : Bool) -> MountAt raise {
  match value {
    Array([u, v]) =>
      UV(
        @forge.number(u, path + "[0]", 0, 1),
        @forge.number(v, path + "[1]", 0, 1),
      )
    _ if face => raise @forge.Invalid(path + ": 指定 face 时请用 [u,v]")
    Array(_) => raise @forge.Invalid(path + ": expected [u,v]")
    _ => Along(@forge.number(value, path, 0, 1))
  }
}

///|
priv struct MountAxis {
  count : Int32
  start : Double
  end : Double
}

///|
fn read_mount_axis(
  count : Json,
  start : Json,
  end : Json,
  path : String,
) -> MountAxis raise {
  let n = @forge.number(count, path + ".count", 1, 20000)
  if n != n.floor() {
    raise @forge.Invalid(path + ".count: expected integer")
  }
  let start = @forge.number(start, path + ".from", 0, 1)
  let end = @forge.number(end, path + ".to", 0, 1)
  if start > end || (start == end && n > 1) {
    raise @forge.Invalid(path + ": expected increasing interval")
  }
  { count: n.to_int(), start, end, }
}

///|
fn MountAxis::value(self : MountAxis, i : Int32) -> Double {
  let start = self.start
  let end = self.end
  let n = self.count
  if n == 1 {
    (start + end) / 2
  } else if i == 0 {
    start
  } else if i == n - 1 {
    end
  } else {
    start + (end - start) * (i.to_double() / (n - 1).to_double())
  }
}

///|
priv struct MountAdjust {
  orient : String
  offset : @forge.Vec
  lift : Double
}

///|
fn read_mount_adjust(
  m : Obj,
  path : String,
  surface : Bool,
) -> MountAdjust raise {
  let orient = if m.contains("orient") {
    str(m, "orient", path)
  } else {
    "upright"
  }
  let aligned = if surface { "surface" } else { "path" }
  if orient != "upright" && orient != aligned {
    raise @forge.Invalid(path + ".orient: expected upright or " + aligned)
  }
  let offset = @forge.vector(
    m.get_or_default("offset", [0, 0, 0]),
    path + ".offset",
    -100000,
    100000,
  )
  let lift = @forge.number(
    m.get_or_default("lift", 0),
    path + ".lift",
    -100000,
    100000,
  )
  { orient, offset, lift, }
}

///|
/// Keep count mode compact even in an unused definition. Each key follows
/// the actual coordinates, never the array index or tessellation.
priv enum MountPoints {
  Single(MountAt, MountAdjust)
  Uniform(MountAxis, MountAdjust)
  Grid(MountAxis, MountAxis, MountAdjust)
  Named(Array[(String, MountAt, MountAdjust)])
}

///|
fn MountPoints::length(self : MountPoints) -> Int32 {
  match self {
    Single(_, _) => 1
    Uniform(axis, _) => axis.count
    Grid(u, v, _) => u.count * v.count
    Named(rows) => rows.length()
  }
}

///|
fn point_key(x : Double) -> String {
  if x == 0 {
    "0"
  } else {
    x.to_string()
  }
}

///|
fn MountPoints::point(
  self : MountPoints,
  i : Int32,
) -> (String, MountAt, MountAdjust) {
  match self {
    Single(at, adjust) => ("", at, adjust)
    Named(rows) => rows[i]
    Uniform(axis, adjust) => {
      let at = axis.value(i)
      ("s" + point_key(at), Along(at), adjust)
    }
    Grid(x, y, adjust) => {
      let u = x.value(i % x.count)
      let v = y.value(i / x.count)
      ("u" + point_key(u) + "v" + point_key(v), UV(u, v), adjust)
    }
  }
}

///|
fn read_mount_points(m : Obj, path : String) -> MountPoints raise {
  let face = m.contains("face")
  guard m.get("stations") is Some(spec) else {
    let at = read_mount_at(value(m, "at"), path + ".at", face)
    return Single(at, read_mount_adjust(m, path, at is UV(_, _)))
  }
  let field = path + ".stations"
  if m.contains("at") {
    raise @forge.Invalid(field + ": use either at or stations")
  }
  if spec is Array(rows) {
    if rows.is_empty() || rows.length() > 20000 {
      raise @forge.Invalid(field + ": expected 1..20000 named points")
    }
    let names = Map([])
    let out : Array[(String, MountAt, MountAdjust)] = []
    let mut defaults = None
    for i, v in rows {
      let loc = field + "[" + i.to_string() + "]"
      let item = obj(v, loc, "key at orient offset lift")
      let key = str(item, "key", loc)
      if key == "." ||
        key == ".." ||
        key.trim().is_empty() ||
        key.contains_any(chars="/\\\n\r\t\u0000") {
        raise @forge.Invalid(loc + ".key: invalid station key " + key)
      }
      if names.contains(key) {
        raise @forge.Invalid(loc + ".key: duplicate station " + key)
      }
      names[key] = true
      let at = read_mount_at(value(item, "at"), loc + ".at", face)
      if i > 0 && (at is UV(_, _)) != (out[0].1 is UV(_, _)) {
        raise @forge.Invalid(loc + ".at: cannot mix path and surface stations")
      }
      let surface = at is UV(_, _)
      if i == 0 {
        defaults = Some(read_mount_adjust(m, path, surface))
      }
      let adjust = if item.length() > 2 {
        read_mount_adjust(merge(m, item), loc, surface)
      } else {
        defaults.unwrap()
      }
      out.push((key, at, adjust))
    }
    return Named(out)
  }
  let options = obj(spec, field, "count from to")
  let count = value(options, "count")
  if count is Array(_) {
    guard count is Array([x, y]) &&
      options.get_or_default("from", [0, 0]) is Array([a, b]) &&
      options.get_or_default("to", [1, 1]) is Array([c, d]) else {
      raise @forge.Invalid(
        field + ": expected count, from and to as [u,v] pairs",
      )
    }
    let u = read_mount_axis(x, a, c, field + ".u")
    let v = read_mount_axis(y, b, d, field + ".v")
    if u.count * v.count > 20000 {
      raise @forge.Invalid(
        field + ".count: surface station budget exceeds 20000",
      )
    }
    return Grid(u, v, read_mount_adjust(m, path, true))
  }
  if face {
    raise @forge.Invalid(
      field + ".count: 指定 face 时请用 [列数,行数]",
    )
  }
  Uniform(
    read_mount_axis(
      count,
      options.get_or_default("from", 0),
      options.get_or_default("to", 1),
      field,
    ),
    read_mount_adjust(m, path, false),
  )
}

///|
priv struct Mount {
  guide : String
  face : String?
  points : MountPoints
  pin_top : Bool
}

///|
fn read_mount(m : Obj, path : String) -> Mount raise {
  let guide = str(m, "mount", path)
  if guide.contains("/") || guide == identifier(m, path) {
    raise @forge.Invalid(path + ".mount: expected a different sibling")
  }
  let face = match m.get("face") {
    None => None
    Some(String("front" | "back" | "left" | "right" | "top" | "bottom" as name)) =>
      Some(name)
    _ =>
      raise @forge.Invalid(
        path + ".face: 请用 front、back、left、right、top 或 bottom",
      )
  }
  let points = read_mount_points(m, path)
  if m.contains("pin") && m.get("pin") != Some("top") {
    raise @forge.Invalid(path + ".pin: expected top or omit for anchor")
  }
  { guide, face, points, pin_top: m.contains("pin"), }
}

///|
/// Use the same bottom-centred anchor as face contacts. The two tangents
/// span the declared face, so dv × du is its outward normal.
fn mount_box_face(n : Node, face : String) -> @forge.Surface raise {
  guard n.bounds.size is Some(s) else {
    raise @forge.Invalid(
      n.id + ": face 需要宿主声明完整的盒状占地 size",
    )
  }
  let center = contact_point(n.bounds, face, n.id).0
  let x = @forge.vec(s.x, 0, 0)
  let z = @forge.vec(0, 0, s.z)
  let down = @forge.vec(0, -s.y, 0)
  let (du, dv) = match face {
    "front" => (x, down)
    "back" => (x.times(-1), down)
    "left" => (z, down)
    "right" => (z.times(-1), down)
    "top" => (x, z)
    _ => (x, z.times(-1))
  }
  @forge.Surface::new(
    (u, v) => center.plus(du.times(u - 0.5)).plus(dv.times(v - 0.5)),
    tangents=(_, _) => (du, dv),
  )
}

///|
/// A legacy generator may have no Part in a plain unreserved placement.
/// Always use the resolved instance, including any edits, for its surface.
fn Scene::node_surface(self : Scene, node : Node) -> @forge.Surface? raise {
  match node.part {
    Some(part) =>
      if part.surface is Some(_) || part.external is Some(_) {
        return part.surface
      }
    None => {
      guard self.assets[node.asset].kind is Built(_, _) else { return None }
    }
  }
  guard self.node_source(node) == "forge/lathe@1.0.0" else { return None }
  Some(@library.lathe_surface(node.config))
}

///|
/// Hosts are concrete non-mounted siblings. Their actual parameter edits
/// have run before sampling. Reuse the same provider for every station.
fn Scene::mount_host(
  self : Scene,
  mount : Mount,
  parent : Node?,
  id : String,
) -> (Node, @forge.Surface?) raise {
  let key = match parent {
    None => mount.guide
    Some(n) => n.id + "/" + mount.guide
  }
  if self.siblings.get(key) is Some(n) {
    let surface = match mount.face {
      Some(face) => Some(mount_box_face(n, face))
      None => self.node_surface(n)
    }
    if surface is Some(_) &&
      parent is Some(group) &&
      !fits_replacement(n.pose, n, group.bounds) {
      raise @forge.Invalid(key + ": surface exceeds group size")
    }
    if surface is Some(_) || (n.part is Some(p) && p.guide is Some(_)) {
      return (n, surface)
    }
  }
  raise @forge.Invalid(
    id + ".mount: expected non-mounted sibling with guide: " + key,
  )
}

///|
fn Scene::mount_pose(
  self : Scene,
  child : Child,
  mount : Mount,
  at : MountAt,
  adjust : MountAdjust,
  host : (Node, @forge.Surface?),
  id : String,
) -> @forge.Transform raise {
  let (n, surface) = host
  let key = n.id
  let (sampled, coordinate) = try {
    match at {
      Along(t) => {
        guard n.part is Some(p) else {
          raise @forge.Invalid(
            key + ": 外壁挂接请用 at:[周向比例,高度比例]",
          )
        }
        (p.frame(t), Json::number(t))
      }
      UV(u, v) => {
        guard surface is Some(s) else {
          raise @forge.Invalid(key + ": no surface provider")
        }
        (s.sample(u, v, path=key).frame, ([u, v] : Json))
      }
    }
  } catch {
    @forge.Invalid(msg) => raise @forge.Invalid(id + ".mount: " + msg)
    err => raise err
  }
  let frame = n.pose.compose(sampled)
  let point = frame
    .apply(adjust.offset)
    .plus(@forge.vec(0, adjust.lift * frame.scale, 0))
  let base = if adjust.orient != "upright" {
    { ..frame, position: point, }
  } else {
    @forge.transform(point, scale=frame.scale)
  }
  let pose = base.compose(child.pose)
  pose.validate(id)
  let binding : Obj = {
    "guide": key,
    "asset": n.asset,
    "source": self.node_source(n),
    "at": coordinate,
    "orient": adjust.orient,
    "offset": adjust.offset.to_json(),
    "lift": adjust.lift,
    "adjust": transform_json(child.pose),
    "hostPose": transform_json(n.pose),
    "hostSeed": n.seed,
  }
  if self.batches.get(id) is Some(batch) {
    binding["batch"] = Json::string(batch)
  }
  if mount.face is Some(face) {
    binding["face"] = Json::string(face)
  }
  if mount.pin_top {
    binding["pin"] = "top"
  }
  if self.alignments.get(key) is Some((mode, anchor)) {
    binding["hostPose"] = transform_json(anchor)
    binding["align"] = Json::string(mode)
  }
  self.mounts[id] = Json::object(binding)
  pose
}

///|
/// The declared envelope starts at the bottom-centred anchor. Raw model
/// coordinates have the anchor subtracted separately by mesh/group assembly.
fn pin_pose(
  id : String,
  pose : @forge.Transform,
  bounds : @forge.Footprint,
) -> @forge.Transform raise {
  let height = match (bounds.size, bounds.cylinder_height) {
    (Some(s), _) => s.y
    (_, Some(h)) => h
    _ =>
      raise @forge.Invalid(
        id + ".pin: top requires known size or cylinder height",
      )
  }
  let actual = pose.compose(@forge.at(0, -height, 0))
  actual.validate(id)
  actual
}

///|
/// Host-independent arc-length samples for layout scripts and SDK authors.
pub fn Scene::frames(
  self : Scene,
  id : String,
  fractions : Array[Double],
) -> Json raise {
  guard fractions.length() > 0 && fractions.length() <= 2048 else {
    raise @forge.Invalid(id + ": expected 1..2048 fractions")
  }
  guard self.nodes.iter().find_first(n => n.id == id) is Some(n) &&
    n.part is Some(p) else {
    raise @forge.Invalid(id + ": expected an instance with a guide")
  }
  let rows : Array[Json] = []
  for fraction in fractions {
    let frame = p.frame(fraction)
    rows.push({
      "at": fraction,
      "local": transform_json(frame),
      "u": frame
      .apply(@forge.vec(1, 0, 0))
      .plus(frame.position.times(-1))
      .unit()
      .to_json(),
      "v": frame
      .apply(@forge.vec(0, 1, 0))
      .plus(frame.position.times(-1))
      .unit()
      .to_json(),
      "tangent": frame
      .apply(@forge.vec(0, 0, 1))
      .plus(frame.position.times(-1))
      .unit()
      .to_json(),
      "world": transform_json(n.world.compose(frame)),
    })
  }
  { "id": id, "frames": rows }
}

///|
/// Parameter directions can be oblique. Keep the orthonormal transform
/// separate from the two true unit tangents so world can be a slot.
pub fn Scene::surface_frames(
  self : Scene,
  id : String,
  points : Array[(Double, Double)],
) -> Json raise {
  guard !points.is_empty() && points.length() <= 2048 else {
    raise @forge.Invalid(id + ": expected 1..2048 surface points")
  }
  guard self.nodes.iter().find_first(n => n.id == id) is Some(n) &&
    self.node_surface(n) is Some(surface) else {
    raise @forge.Invalid(id + ": expected an instance with a surface provider")
  }
  let rotation = { ..n.world, position: @forge.vec(0, 0, 0), scale: 1, }
  let rows : Array[Json] = []
  for (u, v) in points {
    let q = surface.sample(u, v, path=id)
    rows.push({
      "at": [u, v],
      "local": transform_json(q.frame),
      "du": q.du.to_json(),
      "dv": q.dv.to_json(),
      "normal": q.normal.to_json(),
      "world": transform_json(n.world.compose(q.frame)),
      "worldDu": rotation.apply(q.du).to_json(),
      "worldDv": rotation.apply(q.dv).to_json(),
      "worldNormal": rotation.apply(q.normal).to_json(),
    })
  }
  { "id": id, "frames": rows }
}
