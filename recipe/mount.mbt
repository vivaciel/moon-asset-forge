///|
/// Keep count mode compact even in an unused definition. The member key
/// represents the actual station, so a changed count cannot transfer a
/// bare recipe edit by index to a different part of the guide.
priv enum MountPoints {
  Single(Double)
  Uniform(Int32, Double, Double)
  Named(Array[(String, Double)])
}

///|
fn MountPoints::length(self : MountPoints) -> Int32 {
  match self {
    Single(_) => 1
    Uniform(n, _, _) => n
    Named(rows) => rows.length()
  }
}

///|
fn MountPoints::point(self : MountPoints, i : Int32) -> (String, Double) {
  match self {
    Single(at) => ("", at)
    Named(rows) => rows[i]
    Uniform(n, start, end) => {
      let at = if n == 1 {
        (start + end) / 2
      } else if i == 0 {
        start
      } else if i == n - 1 {
        end
      } else {
        start + (end - start) * (i.to_double() / (n - 1).to_double())
      }
      (if at == 0 { "s0" } else { "s" + at.to_string() }, at)
    }
  }
}

///|
fn read_mount_points(m : Obj, path : String) -> MountPoints raise {
  guard m.get("stations") is Some(spec) else {
    return Single(@forge.number(value(m, "at"), path + ".at", 0, 1))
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
    let out = []
    for i, v in rows {
      let loc = field + "[" + i.to_string() + "]"
      let item = obj(v, loc, "key at")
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
      out.push((key, @forge.number(value(item, "at"), loc + ".at", 0, 1)))
    }
    return Named(out)
  }
  let options = obj(spec, field, "count from to")
  let n = @forge.number(value(options, "count"), field + ".count", 1, 20000)
  if n != n.floor() {
    raise @forge.Invalid(field + ".count: expected integer")
  }
  let start = @forge.number(
    options.get_or_default("from", 0),
    field + ".from",
    0,
    1,
  )
  let end = @forge.number(options.get_or_default("to", 1), field + ".to", 0, 1)
  if start > end || (start == end && n > 1) {
    raise @forge.Invalid(field + ": expected increasing interval")
  }
  Uniform(n.to_int(), start, end)
}

///|
priv struct Mount {
  guide : String
  points : MountPoints
  orient : String
  offset : @forge.Vec
  lift : Double
  pin_top : Bool
}

///|
fn read_mount(m : Obj, path : String) -> Mount raise {
  let guide = str(m, "mount", path)
  if guide.contains("/") || guide == identifier(m, path) {
    raise @forge.Invalid(path + ".mount: expected a different sibling")
  }
  let points = read_mount_points(m, path)
  let orient = if m.contains("orient") {
    str(m, "orient", path)
  } else {
    "upright"
  }
  if orient != "upright" && orient != "path" {
    raise @forge.Invalid(path + ".orient: expected upright or path")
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
  if m.contains("pin") && m.get("pin") != Some("top") {
    raise @forge.Invalid(path + ".pin: expected top or omit for anchor")
  }
  { guide, points, orient, offset, lift, pin_top: m.contains("pin"), }
}

///|
/// Hosts are concrete non-mounted siblings. Their actual parameter edits
/// have run before any sample is taken. A frame includes the host anchor.
fn Scene::mount_pose(
  self : Scene,
  child : Child,
  mount : Mount,
  fraction : Double,
  parent : Node?,
  id : String,
) -> @forge.Transform raise {
  let key = match parent {
    None => mount.guide
    Some(n) => n.id + "/" + mount.guide
  }
  guard self.guides.get(key) is Some(n) && n.part is Some(p) else {
    raise @forge.Invalid(
      id + ".mount: expected non-mounted sibling with guide: " + key,
    )
  }
  let frame = n.pose.compose(p.frame(fraction))
  let point = frame
    .apply(mount.offset)
    .plus(@forge.vec(0, mount.lift * frame.scale, 0))
  let base = if mount.orient == "path" {
    { ..frame, position: point, }
  } else {
    @forge.transform(point, scale=frame.scale)
  }
  let pose = base.compose(child.pose)
  pose.validate(id)
  let binding : Obj = {
    "guide": key,
    "asset": n.asset,
    "source": p.source,
    "at": fraction,
    "orient": mount.orient,
    "offset": mount.offset.to_json(),
    "lift": mount.lift,
    "adjust": transform_json(child.pose),
    "hostPose": transform_json(self.starts.get_or_default(key, n.pose)),
    "hostSeed": n.seed,
  }
  if self.batches.get(id) is Some(batch) {
    binding["batch"] = Json::string(batch)
  }
  if mount.pin_top {
    binding["pin"] = "top"
  }
  if self.starts.contains(key) {
    binding["align"] = "start"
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
