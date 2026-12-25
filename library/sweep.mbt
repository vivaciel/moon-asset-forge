///|
/// Profiles are ordered, closed polygons in the transported (U,V) plane.
/// All stations use the same correspondence, including the closing edge.
priv struct Station {
  at : Double
  section : String
  scale : Double
}

///|
fn signed_turn(a : @forge.Vec, b : @forge.Vec, c : @forge.Vec) -> Double {
  (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
}

///|
fn check_section(points : Array[@forge.Vec], path : String) -> Unit raise {
  let n = points.length()
  let mut area = 0.0
  for i, a in points {
    let b = points[(i + 1) % n]
    area += a.x * b.y - a.y * b.x
    if signed_turn(a, b, points[(i + 2) % n]).abs() < 1.0e-12 {
      raise @forge.Invalid(path + ": duplicate or collinear neighbours")
    }
    for j in (i + 2)..<n {
      if i == 0 && j == n - 1 {
        continue
      }
      let c = points[j]
      let d = points[(j + 1) % n]
      if a.x.max(b.x) >= c.x.min(d.x) &&
        c.x.max(d.x) >= a.x.min(b.x) &&
        a.y.max(b.y) >= c.y.min(d.y) &&
        c.y.max(d.y) >= a.y.min(b.y) &&
        signed_turn(a, b, c) * signed_turn(a, b, d) <= 0 &&
        signed_turn(c, d, a) * signed_turn(c, d, b) <= 0 {
        raise @forge.Invalid(path + ": self-intersecting section")
      }
    }
  }
  if area <= 1.0e-12 {
    raise @forge.Invalid(path + ": expected counterclockwise section")
  }
}

///|
/// Ear clipping keeps the end caps inside a concave polygon.
fn cap_triangles(
  points : Array[@forge.Vec],
) -> Array[(Int32, Int32, Int32)] raise {
  let order = Array::makei(points.length(), i => i)
  let out = []
  while order.length() >= 3 {
    let n = order.length()
    let mut found = false
    for i, b in order {
      let a = order[(i + n - 1) % n]
      let c = order[(i + 1) % n]
      if signed_turn(points[a], points[b], points[c]) <= 1.0e-12 {
        continue
      }
      if order
        .iter()
        .any(j => {
          j != a &&
          j != b &&
          j != c &&
          signed_turn(points[a], points[b], points[j]) >= -1.0e-12 &&
          signed_turn(points[b], points[c], points[j]) >= -1.0e-12 &&
          signed_turn(points[c], points[a], points[j]) >= -1.0e-12
        }) {
        continue
      }
      out.push((a, b, c))
      ignore(order.remove(i))
      found = true
      break
    }
    if !found {
      raise @forge.Invalid("cannot triangulate sweep cap")
    }
  }
  out
}

///|
fn shape_name(v : Json, path : String) -> String raise {
  guard v is String(key) &&
    key != "" &&
    key.length() <= 64 &&
    !key.contains("/") &&
    !key.contains("\u0000") &&
    key != "." &&
    key != ".." else {
    raise @forge.Invalid(path + ": expected name without slash")
  }
  key
}

///|
fn sections(v : Json, path : String) -> Map[String, Array[@forge.Vec]] raise {
  guard v is Object(items) && items.length() >= 1 && items.length() <= 32 else {
    raise @forge.Invalid(path + ": expected 1..32 named profiles")
  }
  let result = Map([])
  for name, raw in items {
    let at = path + "." + name
    ignore(shape_name(Json::string(name), at))
    guard raw is Array(points) && points.length() >= 3 && points.length() <= 96 else {
      raise @forge.Invalid(at + ": expected 3..96 profile points")
    }
    let parsed = []
    for i, point in points {
      guard point is Array([u, v]) else {
        raise @forge.Invalid("\{at}[\{i}]: expected [u,v]")
      }
      parsed.push(
        @forge.vec(
          @forge.number(u, at, -1000, 1000),
          @forge.number(v, at, -1000, 1000),
          0,
        ),
      )
    }
    check_section(parsed, at)
    result[name] = parsed
  }
  result
}

///|
fn stations(v : Json, path : String) -> Array[Station] raise {
  guard v is Array(items) && items.length() >= 2 && items.length() <= 64 else {
    raise @forge.Invalid(path + ": expected 2..64 stations")
  }
  let result = []
  let mut last = -1.0
  for i, item in items {
    let label = "\{path}[\{i}]"
    guard item is Object(m) else {
      raise @forge.Invalid(label + ": expected station")
    }
    for key, _ in m {
      if key != "at" && key != "profile" && key != "scale" {
        raise @forge.Invalid(label + "." + key + ": unknown field")
      }
    }
    let at = @forge.number(
      m.get_or_default("at", Json::null()),
      label + ".at",
      0,
      1,
    )
    if at - last < 1.0e-7 ||
      (i == 0 && at != 0) ||
      (i == items.length() - 1 && at != 1) {
      raise @forge.Invalid(label + ": stations must increase from 0 to 1")
    }
    let section = shape_name(
      m.get_or_default("profile", Json::null()),
      label + ".profile",
    )
    let scale = @forge.number(
      m.get_or_default("scale", 1),
      label + ".scale",
      0.0001,
      1000,
    )
    result.push({ at, section, scale, })
    last = at
  }
  result
}

///|
fn sweep_path(v : Json, path : String) -> Array[@forge.Vec] raise {
  guard v is Array(points) && points.length() >= 2 && points.length() <= 257 else {
    raise @forge.Invalid(path + ": expected 2..257 points")
  }
  let result = points.map(p => @forge.vector(p, path, -10000, 10000))
  ignore(@forge.Polyline::new(result))
  result
}

///|
fn bands(v : Json, path : String) -> Array[String] raise {
  guard v is Array(labels) && labels.length() <= 96 else {
    raise @forge.Invalid(path + ": expected at most 96 edge names")
  }
  labels.map(k => shape_name(k, path))
}

///|
fn regions(p : @forge.Params) -> Array[String] raise {
  let keys = ["face"]
  let names = bands(p["bands"], "bands")
  if names.is_empty() {
    return ["face", "rim"]
  }
  for key in names {
    if !keys.contains(key) {
      keys.push(key)
    }
  }
  if keys.length() > 8 {
    raise @forge.Invalid("bands: at most 8 material regions including face")
  }
  keys
}

///|
fn sweep_dot(a : @forge.Vec, b : @forge.Vec) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn sweep_cross(a : @forge.Vec, b : @forge.Vec) -> @forge.Vec {
  @forge.vec(
    a.y * b.z - a.z * b.y,
    a.z * b.x - a.x * b.z,
    a.x * b.y - a.y * b.x,
  )
}

///|
fn mix_point(a : @forge.Vec, b : @forge.Vec, t : Double) -> @forge.Vec {
  a.times(1 - t).plus(b.times(t))
}

///|
/// Subdivide each control segment independently, then insert the requested
/// sections in order of sampled arc length. A station never gets skipped.
fn sampled_path(
  p : @forge.Params,
  levels : Array[Station],
  n : Int32,
) -> Array[(@forge.Vec, Double, @forge.Vec)] raise {
  let path = sweep_path(p["path"], "path")
  let cubic = p["bezier"] == true
  let step = @forge.num(p, "steps").to_int()
  let stride = if cubic { 3 } else { 1 }
  if cubic && ((path.length() - 1) % 3 != 0 || step < 2) {
    raise @forge.Invalid(
      "bezier expects 3n+1 control points and at least 2 steps",
    )
  }
  let count = (path.length() - 1) / stride
  if step * count + 1 > 2049 || (step * count + levels.length() - 1) * n > 32768 {
    raise @forge.Invalid("sweep: sample budget exceeded")
  }
  if path[0] == path[path.length() - 1] {
    raise @forge.Invalid("path: expected open path with distinct endpoints")
  }
  let raw = [path[0]]
  let tangents : Array[@forge.Vec] = [path[1].plus(path[0].times(-1)).unit()]
  for i in 0..<count {
    let a = i * stride
    let forward = path[a + 1].plus(path[a].times(-1)).unit()
    if i > 0 {
      let k = tangents.length() - 1
      if sweep_dot(tangents[k], forward) < -0.999999 {
        raise @forge.Invalid("path: reversal at control point \{a}")
      }
      tangents[k] = tangents[k].plus(forward).unit()
    }
    for j in 1..<=step {
      let t = j.to_double() / step.to_double()
      if cubic {
        let x = mix_point(path[a], path[a + 1], t)
        let y = mix_point(path[a + 1], path[a + 2], t)
        let z = mix_point(path[a + 2], path[a + 3], t)
        let l = mix_point(x, y, t)
        let r = mix_point(y, z, t)
        tangents.push(r.plus(l.times(-1)).unit())
        raw.push(mix_point(l, r, t))
      } else {
        raw.push(mix_point(path[a], path[a + 1], t))
        tangents.push(forward)
      }
    }
  }
  let total = @forge.Polyline::new(raw).length()
  let out = [(raw[0], 0.0, tangents[0])]
  let mut next = 1
  let mut dist = 0.0
  for i in 1..<raw.length() {
    let delta = raw[i].plus(raw[i - 1].times(-1))
    let last = dist
    dist += sweep_dot(delta, delta).sqrt()
    let end = if i == raw.length() - 1 { 1.0 } else { dist / total }
    if i < raw.length() - 1 && end >= 1.0 - 1.0e-10 {
      raise @forge.Invalid("path: final segment too short for path length")
    }
    while next < levels.length() - 1 && levels[next].at < end - 1.0e-10 {
      let at = levels[next].at
      let t = (at * total - last) / (dist - last)
      out.push(
        (
          mix_point(raw[i - 1], raw[i], t),
          at,
          mix_point(tangents[i - 1], tangents[i], t).unit(),
        ),
      )
      next += 1
    }
    if (levels[next].at - end).abs() <= 1.0e-10 {
      out.push((raw[i], levels[next].at, tangents[i]))
      next += 1
    } else {
      out.push((raw[i], end, tangents[i]))
    }
  }
  out
}

///|
/// Retain the guide and interpolation coefficients for deferred drawing,
/// not a vertex array. All regions share the same local coordinate system.
priv struct Bend {
  fraction : Double
  p : @forge.Vec
  u : @forge.Vec
  v : @forge.Vec
  left : Array[@forge.Vec]
  right : Array[@forge.Vec]
  t : Double
}

///|
fn Bend::section(self : Bend) -> Array[@forge.Vec] {
  Array::makei(self.left.length(), i => {
    mix_point(self.left[i], self.right[i], self.t)
  })
}

///|
fn Bend::point(self : Bend, q : @forge.Vec) -> @forge.Vec {
  self.p.plus(self.u.times(q.x)).plus(self.v.times(q.y))
}

///|
priv struct Sweep {
  frames : Array[Bend]
  edges : Array[String]
  origin : @forge.Vec
  bounds : @forge.Footprint
}

///|
fn sweep_guide(p : @forge.Params) -> Sweep raise {
  let shapes = sections(p["profiles"], "profiles")
  let levels = stations(p["stations"], "stations")
  let scaled = levels.map(s => {
    guard shapes.get(s.section) is Some(a) else {
      raise @forge.Invalid("stations: missing profile " + s.section)
    }
    a.map(q => q.times(s.scale))
  })
  let n = scaled[0].length()
  if scaled.iter().any(a => a.length() != n) {
    raise @forge.Invalid("stations: expected matching vertex counts")
  }
  let edges = bands(p["bands"], "bands")
  if edges.is_empty() {
    for _ in 0..<n {
      edges.push("rim")
    }
  } else if edges.length() != n {
    raise @forge.Invalid("bands: expected one name per edge")
  }
  let samples = sampled_path(p, levels, n)
  let directions = Array::makei(samples.length() - 1, i => {
    samples[i + 1].0.plus(samples[i].0.times(-1)).unit()
  })
  let mut axis = samples[0].2
  let mut v = @forge.vector(p["up"], "up", -10000, 10000)
  if sweep_dot(sweep_cross(v, axis), sweep_cross(v, axis)) < 1.0e-18 {
    raise @forge.Invalid("up: cannot be zero or parallel to initial path")
  }
  let frames : Array[Bend] = []
  let mut lo = @forge.vec(1.0e12, 1.0e12, 1.0e12)
  let mut hi = lo.times(-1)
  let mut level = 0
  let mut previous : Array[@forge.Vec] = []
  for i, sample in samples {
    let (point, at, z) = sample
    let before = directions[(i - 1).max(0)]
    let after = directions[i.min(directions.length() - 1)]
    if sweep_dot(before, z) <= 1.0e-8 || sweep_dot(after, z) <= 1.0e-8 {
      raise @forge.Invalid("path: reversal at sample \{i}")
    }
    // Parallel transport by the shortest rotation between two tangents.
    let k = sweep_cross(axis, z)
    let denom = 1.0 + sweep_dot(axis, z)
    if denom <= 1.0e-8 {
      raise @forge.Invalid("path: ambiguous tangent at sample \{i}")
    }
    let a = sweep_cross(k, v)
    v = v.plus(a).plus(sweep_cross(k, a).times(1 / denom))
    let u = sweep_cross(v, z).unit()
    v = sweep_cross(z, u).unit()
    axis = z
    while level + 2 < levels.length() && at > levels[level + 1].at {
      level += 1
    }
    let t = (at - levels[level].at) / (levels[level + 1].at - levels[level].at)
    let frame : Bend = {
      fraction: at,
      p: point,
      u,
      v,
      left: scaled[level],
      right: scaled[level + 1],
      t,
    }
    let ring = frame.section()
    check_section(ring, "loft sample \{i}")
    if i > 0 && frames[i - 1].t != t {
      let prior = frames[i - 1].section()
      check_section(
        Array::makei(n, j => mix_point(prior[j], ring[j], 0.5)),
        "loft between samples",
      )
    }
    let current = ring.map(q => frame.point(q))
    for j, x in current {
      if i > 0 && sweep_dot(x.plus(previous[j].times(-1)), before) <= 1.0e-10 {
        raise @forge.Invalid(
          "sweep folds at sample \{i}: reduce section or soften path",
        )
      }
      lo = @forge.vec(lo.x.min(x.x), lo.y.min(x.y), lo.z.min(x.z))
      hi = @forge.vec(hi.x.max(x.x), hi.y.max(x.y), hi.z.max(x.z))
    }
    frames.push(frame)
    previous = current
  }
  let bounds = @forge.footprint(size=hi.plus(lo.times(-1)))
  bounds.check("sweep")
  let origin = @forge.vec((hi.x + lo.x) / 2, lo.y, (hi.z + lo.z) / 2)
  { frames, edges, bounds, origin, }
}

///|
fn Sweep::mesh(
  self : Sweep,
  color : @forge.Vec,
  region : String?,
) -> @forge.Mesh raise {
  let mesh = @forge.Mesh::new()
  let n = self.edges.length()
  let mut last = []
  for i, frame in self.frames {
    let cap = (i == 0 || i == self.frames.length() - 1) &&
      (region is None || region == Some("face"))
    let section = frame.section()
    let ring = Array::makei(n, j => {
      if !cap &&
        region is Some(key) &&
        self.edges[j] != key &&
        self.edges[(j + n - 1) % n] != key {
        -1
      } else {
        mesh.vertex(frame.point(section[j]).plus(self.origin.times(-1)), color)
        mesh.vertices.length() - 1
      }
    })
    if i > 0 {
      for j, slot in self.edges {
        if region is Some(key) && key != slot {
          continue
        }
        let k = (j + 1) % n
        mesh.quad(last[j], last[k], ring[k], ring[j])
      }
    }
    if cap {
      for (a, b, c) in cap_triangles(section) {
        mesh.faces.push(
          if i == 0 {
            (ring[c], ring[b], ring[a])
          } else {
            (ring[a], ring[b], ring[c])
          },
        )
      }
    }
    last = ring
  }
  mesh
}

///|
fn sweep_band(c : @forge.Call, p : @forge.Params) -> @forge.Part raise {
  let region = shape_name(p["region"], "region")
  if !regions(p).contains(region) {
    raise @forge.Invalid("unknown sweep region " + region)
  }
  let g = sweep_guide(p)
  let color = @forge.color(p, "color")
  fn socket(i : Int32) -> @forge.Transform {
    @forge.transform(g.frames[i].p.plus(g.origin.times(-1)))
  }
  c
  .part(
    g.bounds,
    sockets={ "start": socket(0), "end": socket(g.frames.length() - 1) },
    draw=() => g.mesh(color, Some(region)),
    guide=fraction => g.frame(fraction),
  )
  .with_slot(region)
}

///|
fn swept(c : @forge.Call, p : @forge.Params) -> @forge.Part raise {
  let children = []
  for key in regions(p) {
    let args = p.copy()
    args["region"] = Json::string(key)
    let child = c.make(key, "forge/sweep-band@1", args~)
    for field, expected in args {
      if field != "color" && child.config.get(field) != Some(expected) {
        raise @forge.Invalid(
          child.path +
          ": edit " +
          field +
          " on the sweep parent to keep seams closed",
        )
      }
    }
    children.push(child)
  }
  c.part(
    children[0].bounds,
    children~,
    sockets=children[0].sockets,
    guide?=children[0].guide,
  )
}

///|
fn sweep_entry() -> @forge.Entry {
  {
    id: "forge/sweep@1",
    purpose: "沿折线或三次贝塞尔曲线扫掠命名截面，在多截面之间放样，端面和侧面可分配独立材质",
    tags: [
      "扫掠", "放样", "轮廓", "截面", "曲线", "材质", "sweep", "loft",
      "贝塞尔", "沿程装配", "枝条", "弯管", "导轨", "mount",
    ],
    contract: "等顶点数逆时针截面，按采样弧长放样，矩形底面中心。子件 face 与 rim，可用 bands 自定义。",
    fields: {
      "profiles": @forge.field(
        Structured("{name:[[u,v],...]}", (j, at) => ignore(sections(j, at))),
        { "main": [[-0.1, -0.05], [0.1, -0.05], [0.1, 0.05], [-0.1, 0.05]] },
        "命名闭合截面（米），逆时针，3..96 点，无重复终点",
      ),
      "stations": @forge.field(
        Structured("[{at,profile,scale?},...]", (j, at) => {
          ignore(stations(j, at))
        }),
        [{ "at": 0, "profile": "main" }, { "at": 1, "profile": "main" }],
        "2..64 站，at 从 0 严格递增至 1，按采样弧长插值，按序对应顶点",
      ),
      "path": @forge.field(
        Structured("[[x,y,z],...]", (j, at) => ignore(sweep_path(j, at))),
        [[0, 0, 0], [0, 0, 1]],
        "2..257 个局部坐标，折线或三次贝塞尔控制点",
      ),
      "bezier": @forge.field(
        Flag,
        false,
        "三次贝塞尔链需 3n+1 个控制点，steps 至少 2",
      ),
      "steps": @forge.field(
        Count(1, 256),
        8,
        "每段采样数，另插入截面站点",
      ),
      "up": @forge.field(
        Structured("[x,y,z]", (j, at) => {
          ignore(@forge.vector(j, at, -10000, 10000))
        }),
        [0, 1, 0],
        "初始截面 V 方向，不可平行起始切向，沿程平行传输",
      ),
      "bands": @forge.field(
        Structured("[name,...]", (j, at) => ignore(bands(j, at))),
        [],
        "各截面边 i→i+1 的材质槽名，空数组全用 rim。端面用 face，共至多 8 槽",
      ),
      "color": @forge.field(
        RGB,
        [255, 255, 255],
        "顶点色。按路径或槽名绑定独立材质",
        appearance=true,
      ),
    },
    algorithm: Component("library/sweep.mbt#swept", swept),
  }
}

///|
fn register_sweep(book : @forge.Catalog) -> Unit raise {
  let entry = sweep_entry()
  @forge.register(book, entry)
  let fields = entry.fields.copy()
  fields["region"] = @forge.field(
    Structured("name", (j, at) => ignore(shape_name(j, at))),
    "rim",
    "保留的单独表面名称",
  )
  @forge.register(book, {
    id: "forge/sweep-band@1",
    purpose: "取独立命名表面，组装时用父级 forge/sweep@1 保持各区接缝",
    contract: "单个开放材质区，沿用完整形体的占地与 start、end 连接点",
    tags: ["材质分区", "surface"],
    fields,
    algorithm: Component("library/sweep.mbt#sweep_band", sweep_band),
  })
}

///|
/// Generate a closed loft or extract the requested named region as a mesh.
/// Each station is (fraction along the sampled path, profile name, scale).
pub fn sweep(
  path : Array[@forge.Vec],
  profiles~ : Map[String, Array[(Double, Double)]],
  stations~ : Array[(Double, String, Double)],
  steps~ : Int32 = 8,
  bezier~ : Bool = false,
  up~ : @forge.Vec = @forge.vec(0, 1, 0),
  bands~ : Array[String] = [],
  color~ : @forge.Vec = @forge.vec(255, 255, 255),
  region? : String,
) -> @forge.Mesh raise {
  let p : @forge.Params = {
    "profiles": profiles,
    "stations": stations.map(s => {
      ({ "at": s.0, "profile": s.1, "scale": s.2 } : Json)
    }),
    "path": path.map(v => v.to_json()),
    "steps": steps,
    "bezier": bezier,
    "up": up.to_json(),
    "bands": bands,
    "color": color.to_json(),
  }
  let args = sweep_entry().resolve(p, "sweep")
  let keys = regions(args)
  if region is Some(key) && !keys.contains(key) {
    raise @forge.Invalid("unknown sweep region " + key)
  }
  sweep_guide(args).mesh(color, region)
}
