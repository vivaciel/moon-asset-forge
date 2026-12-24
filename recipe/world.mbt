///|
/// Only descriptors are held here. File lookup and output are host concerns.
pub struct World {
  zones : Array[Zone]
  seed : Int32
}

///|
pub struct Zone {
  id : String
  file : String
  frame : @forge.Transform
  area : @forge.Area
  seed : Int32
  priv edits : Array[Json]
  priv refine : Array[Json]
}

///|
fn inside(p : @forge.Vec, a : @forge.Area) -> Bool {
  p.x >= -1.0e-8 &&
  p.z >= -1.0e-8 &&
  p.x <= a.width + 1.0e-8 &&
  p.z <= a.depth + 1.0e-8
}

///|
/// The support of a projected disc along one world axis is the length
/// of that axis's components along the two rotated radial basis vectors.
/// Checking both caps bounds the entire convex cylinder without a mesh.
fn cylinder_inside(
  t : @forge.Transform,
  r : Double,
  h : Double,
  contains : (@forge.Vec) -> Bool,
) -> Bool {
  let radial = { ..t, position: @forge.vec(0, 0, 0), }
  let u = radial.apply(@forge.vec(r, 0, 0))
  let v = radial.apply(@forge.vec(0, 0, r))
  let extent = @forge.vec(
    (u.x * u.x + v.x * v.x).sqrt(),
    (u.y * u.y + v.y * v.y).sqrt(),
    (u.z * u.z + v.z * v.z).sqrt(),
  )
  for center in [t.position, t.apply(@forge.vec(0, h, 0))] {
    if !contains(center.plus(extent)) ||
      !contains(center.plus(extent.times(-1))) {
      return false
    }
  }
  true
}

///|
/// Rectangular zones use a common ground plane. Quarter turns keep
/// boundaries axis aligned and avoid ambiguous ownership at shared edges.
pub fn World::new(data : Json) -> World raise {
  let m = obj(data, "world", "format seed zones")
  ignore(@forge.number(value(m, "format"), "world.format", 1, 1))
  let root = seed(m, "world")
  let zones : Array[Zone] = []
  let boxes : Array[(@forge.Vec, @forge.Vec)] = []
  let seen : Map[String, Bool] = Map([])
  let rows = arr(m, "zones", "world")
  if rows.is_empty() || rows.length() > 4096 {
    raise @forge.Invalid("world.zones: expected 1..4096 zones")
  }
  for i, item in rows {
    let path = "world.zones[" + i.to_string() + "]"
    let spec = obj(
      item, path, "id recipe width depth position yaw scale seed edits refine",
    )
    let id = identifier(spec, path)
    if seen.contains(id) {
      raise @forge.Invalid(path + ": duplicate zone " + id)
    }
    for c in id.to_array() {
      if !((c >= 'a' && c <= 'z') ||
        (c >= '0' && c <= '9') ||
        c == '-' ||
        c == '_') {
        raise @forge.Invalid(path + ".id: use a-z 0-9 _ -")
      }
    }
    if id.length() > 80 {
      raise @forge.Invalid(path + ".id: too long")
    }
    seen[id] = true
    let file = str(spec, "recipe", path)
    if file.has_prefix("/") ||
      file.contains("..") ||
      file.contains(":") ||
      file.contains("\\") ||
      !file.has_suffix(".json") {
      raise @forge.Invalid(path + ".recipe: expected relative JSON file")
    }
    let a = area(spec, path)
    let frame = pose(spec, path)
    let turns = @forge.number(
        spec.get_or_default("yaw", 0),
        path + ".yaw",
        -360,
        360,
      ) /
      90
    if turns != turns.round() ||
      a.width * frame.scale < 0.001 ||
      a.depth * frame.scale < 0.001 {
      raise @forge.Invalid(
        path + ": require quarter turns and positive zone extent",
      )
    }
    let other = frame.apply(@forge.vec(a.width, 0, a.depth))
    let p = frame.position
    let lo = @forge.vec(p.x.min(other.x), 0, p.z.min(other.z))
    let hi = @forge.vec(p.x.max(other.x), 0, p.z.max(other.z))
    for j, b in boxes {
      if hi.x.min(b.1.x) - lo.x.max(b.0.x) > 1.0e-8 &&
        hi.z.min(b.1.z) - lo.z.max(b.0.z) > 1.0e-8 {
        raise @forge.Invalid(id + ": zone overlap with " + zones[j].id)
      }
    }
    boxes.push((lo, hi))
    let salt = if spec.contains("seed") { seed(spec, path) } else { 0 }
    let edits = if spec.contains("edits") {
      arr(spec, "edits", path)
    } else {
      []
    }
    zones.push({
      id,
      file,
      area: a,
      frame,
      seed: @forge.derive_seed(root, id + "#" + salt.to_string()),
      edits,
      refine: if spec.contains("refine") {
        arr(spec, "refine", path)
      } else {
        []
      },
    })
  }
  { zones, seed: root, }
}

///|
pub fn World::zone(self : World, id : String) -> Zone raise {
  guard self.zones.iter().find_first(z => z.id == id) is Some(zone) else {
    raise @forge.Invalid("unknown zone " + id)
  }
  zone
}

///|
/// Resolve references before passing the document here. Zone edits are
/// appended to template edits. Duplicate targets fail in the scene builder.
pub fn Zone::build(
  self : Zone,
  data : Json,
  book : @forge.Catalog,
  draft~ : Bool = false,
) -> Scene raise {
  self.build_trial(data, book, draft, [])
}

///|
/// Apply sparse trial edits after combining the original template and zone
/// overrides. The baseline must already have passed duplicate checks.
fn Zone::build_trial(
  self : Zone,
  data : Json,
  book : @forge.Catalog,
  draft : Bool,
  trial : Array[Json],
) -> Scene raise {
  let doc = obj(data, self.id, "").copy()
  let base = seed(doc, self.id)
  doc["seed"] = Json::number(
    @forge.derive_seed(self.seed, base.to_string()).to_double(),
  )
  let edits = if doc.contains("edits") {
    arr(doc, "edits", self.id).copy()
  } else {
    []
  }
  for edit in self.edits {
    edits.push(edit)
  }
  doc["edits"] = Json::array(edits)
  if !self.refine.is_empty() {
    let changes = if doc.contains("refine") {
      arr(doc, "refine", self.id).copy()
    } else {
      []
    }
    for row in self.refine {
      changes.push(row)
    }
    doc["refine"] = Json::array(changes)
  }
  let input = if trial.is_empty() {
    Json::object(doc)
  } else {
    merge_edits(Json::object(doc), trial)
  }
  build_scene(input, book, draft, scene => self.check_bounds(scene)) catch {
    @forge.Invalid(msg) => raise @forge.Invalid(self.id + "/" + msg)
    e => raise e
  }
}

///|
fn Zone::check_bounds(self : Zone, scene : Scene) -> Unit raise {
  for n in scene.nodes {
    let path = n.id
    let b = n.bounds
    let t = n.world
    t.validate(path)
    if b.size is Some(s) {
      for x in [-s.x / 2, s.x / 2] {
        for y in [0.0, s.y] {
          for z in [-s.z / 2, s.z / 2] {
            if !inside(t.apply(@forge.vec(x, y, z)), self.area) {
              raise @forge.Invalid(path + ": outside zone")
            }
          }
        }
      }
    } else if b.radius is Some(r) {
      if b.cylinder_height is Some(h) {
        if !cylinder_inside(t, r, h, p => inside(p, self.area)) {
          raise @forge.Invalid(path + ": outside zone")
        }
        continue
      }
      if t.axis.x.abs() + t.axis.z.abs() > 1.0e-8 {
        raise @forge.Invalid(
          path + ": tilted disc cannot guarantee zone clearance",
        )
      }
      for sign in [-1.0, 1.0] {
        let delta = sign * t.scale * r
        if !inside(t.position.plus(@forge.vec(delta, 0, delta)), self.area) {
          raise @forge.Invalid(path + ": outside zone")
        }
      }
    } else if n.part is Some(part) &&
      (part.draw is Some(_) || part.external is Some(_)) {
      raise @forge.Invalid(path + ": missing extent for zone")
    }
  }
}

///|
pub fn Zone::record(self : Zone, scene : Scene, mesh~ : Bool = false) -> Json {
  let t = self.frame
  {
    "id": self.id,
    "recipe": self.file,
    "seed": self.seed,
    "width": self.area.width,
    "depth": self.area.depth,
    "position": t.position.to_json(),
    "rotation": [t.axis.x, t.axis.y, t.axis.z, t.w],
    "scale": [t.scale, t.scale, t.scale],
    "layout": self.id + "/layout.json",
    "obj": if mesh {
      Json::string(self.id + "/scene.obj")
    } else {
      Json::null()
    },
    "instances": scene.count(),
    "warnings": scene.warnings,
  }
}
