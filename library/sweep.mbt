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
      raise @forge.Invalid(
        "\{path}[\{(i + 1) % n}]: duplicate or collinear neighbours",
      )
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
        raise @forge.Invalid(
          "\{path}: self-intersecting section, edges \{i} and \{j}",
        )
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
  let result = Array::makei(points.length(), i => {
    @forge.vector(points[i], "\{path}[\{i}]", -10000, 10000)
  })
  ignore(@forge.Polyline::new(result)) catch {
    @forge.Invalid(msg) =>
      raise @forge.Invalid(
        path + ": " + msg + "，请检查相邻点是否重合",
      )
    err => raise err
  }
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
  // Closed ropes have only longitudinal bands. A side can still be named face.
  let looped = p["path"] is Array(points) &&
    points.length() >= 2 &&
    points[0] == points[points.length() - 1]
  let keys = if looped { [] } else { ["face"] }
  let names = bands(p["bands"], "bands")
  if names.is_empty() {
    keys.push("rim")
    return keys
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
/// sections in order of sampled arc length. Carry the 1-based input segment
/// through station insertion so a failed sample can point back to the drawing.
fn sampled_path(
  p : @forge.Params,
  levels : Array[Station],
  n : Int32,
) -> Array[(@forge.Vec, Double, @forge.Vec, Int32)] raise {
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
  let looped = path[0] == path[path.length() - 1]
  if looped && (step * count < 3 || path.length() < 4) {
    raise @forge.Invalid(
      "path: expected open path with distinct endpoints or a loop with at least 3 segments。闭环请写三个以上不同点后回到首点，曲线可增加 steps",
    )
  }
  let raw = [path[0]]
  let tangents : Array[@forge.Vec] = [path[1].plus(path[0].times(-1)).unit()]
  for i in 0..<count {
    let a = i * stride
    let forward = path[a + 1].plus(path[a].times(-1)).unit()
    if i > 0 {
      let k = tangents.length() - 1
      if sweep_dot(tangents[k], forward) < -0.999999 {
        raise @forge.Invalid(
          "path: reversal at control point \{a}，第 \{i + 1} 段不能原路折返",
        )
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
        let tangent = r.plus(l.times(-1)).unit() catch {
            @forge.Invalid(_) =>
              raise @forge.Invalid(
                "path[\{a}..\{a + 3}]: 第 \{j} 个采样处切向为零，请调整贝塞尔控制点",
              )
            err => raise err
          }
        tangents.push(tangent)
        raw.push(mix_point(l, r, t))
      } else {
        raw.push(mix_point(path[a], path[a + 1], t))
        tangents.push(forward)
      }
    }
  }
  if looped {
    let last = tangents.length() - 1
    if sweep_dot(tangents[last], tangents[0]) < -0.999999 {
      raise @forge.Invalid(
        "path[0]: reversal at seam，闭环不能在首点原路折返",
      )
    }
    tangents[0] = tangents[last].plus(tangents[0]).unit()
    tangents[last] = tangents[0]
  }
  let total = @forge.Polyline::new(raw).length()
  let out = [(raw[0], 0.0, tangents[0], 1)]
  let mut next = 1
  let mut dist = 0.0
  for i in 1..<raw.length() {
    let segment = (i - 1) / step + 1
    let delta = raw[i].plus(raw[i - 1].times(-1))
    let last = dist
    dist += sweep_dot(delta, delta).sqrt()
    let end = if i == raw.length() - 1 { 1.0 } else { dist / total }
    if i < raw.length() - 1 && end >= 1.0 - 1.0e-10 {
      raise @forge.Invalid(
        "path 第 \{segment} 段: final segment too short for path length at sample \{i}",
      )
    }
    while next < levels.length() - 1 && levels[next].at < end - 1.0e-10 {
      let at = levels[next].at
      let t = (at * total - last) / (dist - last)
      let direction = mix_point(tangents[i - 1], tangents[i], t).unit() catch {
        @forge.Invalid(_) =>
          raise @forge.Invalid(
            "path 第 \{segment} 段: stations[\{next}] 处切向为零，请调整路径或增加 steps",
          )
        err => raise err
      }
      out.push((mix_point(raw[i - 1], raw[i], t), at, direction, segment))
      next += 1
    }
    if (levels[next].at - end).abs() <= 1.0e-10 {
      out.push((raw[i], levels[next].at, tangents[i], segment))
      next += 1
    } else {
      out.push((raw[i], end, tangents[i], segment))
    }
  }
  out
}

///|
/// Reuse the sweep's arc-length sampling, including its Bézier subdivision
/// and station insertion. Endpoints may both be inside the same segment.
pub fn sweep_segment(p : @forge.Params, span : Json) -> Json raise {
  guard span is Array([a, b]) else {
    raise @forge.Invalid("range 请用 [起点比例,终点比例]")
  }
  let start = @forge.number(a, "range[0]", 0, 1)
  let end = @forge.number(b, "range[1]", 0, 1)
  guard end - start >= 1.0e-7 else {
    raise @forge.Invalid("range 请在 0 到 1 之间由小到大取一段")
  }
  guard p.contains("path") else { raise @forge.Invalid("range 需要路径") }
  let args = sweep_entry().resolve(p, "path")
  // Linear runs need only the original corners and the two cuts.
  if args["bezier"] == false {
    args["steps"] = 1
  }
  let cuts : Array[Station] = []
  for at in [0.0, start, end, 1.0] {
    if cuts.is_empty() || cuts[cuts.length() - 1].at != at {
      cuts.push({ at, section: "main", scale: 1.0, })
    }
  }
  let path = []
  for sample in sampled_path(args, cuts, 1) {
    if sample.1 >= start && sample.1 <= end {
      path.push(sample.0.to_json())
    }
  }
  if path.length() > 257 {
    raise @forge.Invalid(
      "range 截出的点超过 257 个，请减少 steps 或缩短范围",
    )
  }
  Json::array(path)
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
  looped : Bool
  twist : Double
}

///|
fn turn_section(
  u : @forge.Vec,
  v : @forge.Vec,
  angle : Double,
) -> (@forge.Vec, @forge.Vec) {
  if angle == 0 {
    return (u, v)
  }
  let s = @math.sin(angle)
  let c = @math.cos(angle)
  (u.times(c).plus(v.times(s)), v.times(c).plus(u.times(-s)))
}

///|
/// diameter expands into a regular 32-gon. Test the actual scaled profiles
/// so a frozen recipe works too. Radial normals are wrong on a taper.
fn pipe_profile(scaled : Array[Array[@forge.Vec]]) -> Bool {
  let ring = scaled[0]
  if ring.length() != 32 || scaled.any(a => a != ring) {
    return false
  }
  let r2 = sweep_dot(ring[0], ring[0])
  let step = sweep_dot(ring[0], ring[1])
  for i, q in ring {
    if (sweep_dot(q, q) - r2).abs() > r2 * 1.0e-9 ||
      (sweep_dot(q, ring[(i + 1) % ring.length()]) - step).abs() > r2 * 1.0e-9 {
      return false
    }
  }
  true
}

///|
fn sweep_guide(p : @forge.Params, auto_up~ : Bool = false) -> Sweep raise {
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
  let last = samples.length() - 1
  let looped = samples[0].0 == samples[last].0
  if p.get("smoothNormals") is Some(True) {
    guard pipe_profile(scaled) else {
      raise @forge.Invalid(
        "smoothNormals 仅支持等径圆管，请用 diameter 或关闭该选项",
      )
    }
    if !looped && edges.contains("face") {
      raise @forge.Invalid(
        "smoothNormals 请为管壁另取 bands 名称，face 留给端盖",
      )
    }
  }
  if looped && scaled[0] != scaled[scaled.length() - 1] {
    raise @forge.Invalid(
      "stations[0] 与 stations[\{levels.length() - 1}] 的缩放后截面不一致，闭合路径的首尾线宽和形状必须相同",
    )
  }
  let directions = Array::makei(samples.length() - 1, i => {
    samples[i + 1].0.plus(samples[i].0.times(-1)).unit()
  })
  let mut axis = samples[0].2
  let mut v = @forge.vector(p["up"], "up", -10000, 10000)
  if sweep_dot(sweep_cross(v, axis), sweep_cross(v, axis)) < 1.0e-18 {
    guard auto_up else {
      raise @forge.Invalid(
        "up: cannot be zero or parallel to initial path。请移除 up 或指定不平行于 path[0] 切向的非零向量",
      )
    }
    v = @forge.vec(0, 0, 1)
  }
  let frames : Array[Bend] = []
  let mut level = 0
  for i, sample in samples {
    let (point, at, z, segment) = sample
    let before = directions[(i - 1).max(0)]
    let after = directions[i.min(directions.length() - 1)]
    if sweep_dot(before, z) <= 1.0e-8 || sweep_dot(after, z) <= 1.0e-8 {
      raise @forge.Invalid(
        "path 第 \{segment} 段: reversal at sample \{i}，请检查折返点或增加 steps",
      )
    }
    // Parallel transport by the shortest rotation between two tangents.
    let k = sweep_cross(axis, z)
    let denom = 1.0 + sweep_dot(axis, z)
    if denom <= 1.0e-8 {
      raise @forge.Invalid(
        "path 第 \{segment} 段: ambiguous tangent at sample \{i}，请调整转折点",
      )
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
    frames.push({
      fraction: at,
      p: point,
      u,
      v,
      left: scaled[level],
      right: scaled[level + 1],
      t,
    })
  }
  // A transported frame can return to the same point and tangent with a
  // different roll. Spread the shortest correction over travelled distance.
  let twist = if looped {
    let a = frames[last].v
    let b = frames[0].v
    @math.atan2(sweep_dot(axis, sweep_cross(a, b)), sweep_dot(a, b))
  } else {
    0.0
  }
  let mut lo = @forge.vec(1.0e12, 1.0e12, 1.0e12)
  let mut hi = lo.times(-1)
  let mut previous : Array[@forge.Vec] = []
  for i in 0..<=last {
    if looped && i == last {
      frames[i] = { ..frames[0], fraction: 1.0, }
    } else if twist != 0 {
      let f = frames[i]
      let (u, v) = turn_section(f.u, f.v, f.fraction * twist)
      frames[i] = { ..f, u, v, }
    }
    let frame = frames[i]
    let ring = frame.section()
    check_section(ring, "loft sample \{i}")
    if i > 0 && frames[i - 1].t != frame.t {
      let prior = frames[i - 1].section()
      check_section(
        Array::makei(n, j => mix_point(prior[j], ring[j], 0.5)),
        "loft between samples \{i - 1} and \{i}",
      )
    }
    let current = ring.map(q => frame.point(q))
    let before = directions[(i - 1).max(0)]
    for j, x in current {
      if i > 0 && sweep_dot(x.plus(previous[j].times(-1)), before) <= 1.0e-10 {
        raise @forge.Invalid(
          "sweep folds at sample \{i}, vertex \{j}。path 第 \{samples[i].3} 段请减小截面或放缓拐弯",
        )
      }
      lo = @forge.vec(lo.x.min(x.x), lo.y.min(x.y), lo.z.min(x.z))
      hi = @forge.vec(hi.x.max(x.x), hi.y.max(x.y), hi.z.max(x.z))
    }
    previous = current
  }
  let bounds = @forge.footprint(size=hi.plus(lo.times(-1)))
  bounds.check("sweep")
  let origin = @forge.vec((hi.x + lo.x) / 2, lo.y, (hi.z + lo.z) / 2)
  { frames, edges, bounds, origin, looped, twist, }
}

///|
fn Sweep::on_band(self : Sweep, j : Int32, key : String) -> Bool {
  let n = self.edges.length()
  self.edges[j] == key || self.edges[(j + n - 1) % n] == key
}

///|
/// Build the lookup only when the packer requests a normal. The callback
/// gets a local position, not a vertex index. Keep each bend's own frame
/// even where the guide passes close to another span.
fn Sweep::pipe_shading(
  self : Sweep,
  region : String,
) -> (@forge.Vec) -> @forge.Vec raise {
  let normals : Map[(Double, Double, Double), @forge.Vec] = Map([])
  fn shade(point : @forge.Vec) -> @forge.Vec raise {
    if normals.is_empty() {
      for frame in self.frames {
        for j, q in frame.section() {
          if !self.on_band(j, region) {
            continue
          }
          let p = frame.point(q).plus(self.origin.times(-1))
          let key = (p.x, p.y, p.z)
          let radial = frame.u.times(q.x).plus(frame.v.times(q.y)).unit()
          if normals.get(key) is Some(old) &&
            sweep_dot(old, radial) < 1 - 1.0e-9 {
            normals.clear()
            raise @forge.Invalid(
              "smoothNormals 管壁顶点重叠，请检查路径或关闭该选项",
            )
          }
          normals[key] = radial
        }
      }
    }
    guard normals.get((point.x, point.y, point.z)) is Some(n) else {
      raise @forge.Invalid("smoothNormals 需要管壁上的网格顶点")
    }
    n
  }
  shade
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
  let mut first = []
  for i, frame in self.frames {
    let cap = !self.looped &&
      (i == 0 || i == self.frames.length() - 1) &&
      (region is None || region == Some("face"))
    let section = frame.section()
    let ring = if self.looped && i == self.frames.length() - 1 {
      first
    } else {
      Array::makei(n, j => {
        if !cap && region is Some(key) && !self.on_band(j, key) {
          -1
        } else {
          mesh.vertex(
            frame.point(section[j]).plus(self.origin.times(-1)),
            color,
          )
          mesh.vertices.length() - 1
        }
      })
    }
    if i == 0 {
      first = ring
    }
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
  let normal = if p.get("smoothNormals") is Some(True) &&
    (g.looped || region != "face") {
    Some(g.pipe_shading(region))
  } else {
    None
  }
  fn socket(i : Int32) -> @forge.Transform {
    @forge.transform(g.frames[i].p.plus(g.origin.times(-1)))
  }
  c
  .part(
    g.bounds,
    normal?,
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
    // A child patch can also introduce an optional field the parent omitted.
    for field, actual in child.config {
      if field != "color" && args.get(field) != Some(actual) {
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
    contract: "等顶点数逆时针截面，按采样弧长放样，矩形底面中心。末点重复首点可闭环，闭环无端盖。侧边默认为 rim，可用 bands 自定义。",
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
        "2..257 个局部坐标，折线或三次贝塞尔控制点。闭环首尾点、截面及线宽相同",
      ),
      "bezier": @forge.field(
        Flag,
        false,
        "三次贝塞尔链需 3n+1 个控制点，steps 至少 2",
      ),
      "smoothNormals": @forge.field(
        Flag,
        null,
        "等径圆管侧壁使用连续法线，端盖保留硬边。省略或 false 保留分面",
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
  up? : @forge.Vec,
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
    "bands": bands,
    "color": color.to_json(),
  }
  if up is Some(v) {
    p["up"] = v.to_json()
  }
  let args = sweep_entry().resolve(p, "sweep")
  let keys = regions(args)
  if region is Some(key) && !keys.contains(key) {
    raise @forge.Invalid("unknown sweep region " + key)
  }
  sweep_guide(args, auto_up=up is None).mesh(color, region)
}
