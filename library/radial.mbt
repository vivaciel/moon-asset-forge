///|
const TAU : Double = 6.283185307179586

///|
/// Concentric stations describe an arbitrary piecewise-linear meridian.
/// X = relative height, Y = relative radius, Z = accent color weight.
fn profile(data : Json, path : String) -> Array[@forge.Vec] raise {
  guard data is Array(items) && items.length() >= 2 && items.length() <= 48 else {
    raise @forge.Invalid(path + ": expected 2..48 [height,radius,accent] rows")
  }
  let rows = []
  let mut last = -1.0
  for i, item in items {
    let at = "\{path}[\{i}]"
    let row = @forge.vector(item, at, 0, 1)
    if row.x <= last ||
      (i == 0 && row.x != 0) ||
      (i == items.length() - 1 && row.x != 1) {
      raise @forge.Invalid(at + "[0]: heights must increase from 0 to 1")
    }
    if row.y < 0.001 {
      raise @forge.Invalid(at + "[1]: minimum radius fraction is 0.001")
    }
    rows.push(row)
    last = row.x
  }
  rows
}

///|
fn lathe_bounds(p : @forge.Params) -> @forge.Footprint raise {
  let bore = @forge.num(p, "bore")
  let cut = @forge.num(p, "cut")
  let twist = @forge.num(p, "twist")
  let sides = @forge.num(p, "sides")
  let ribs = @forge.num(p, "ribs")
  if cut > 0 && ribs * 2 > sides {
    raise @forge.Invalid("ribs: need at least two sides per flute")
  }
  if bore > 0 && twist != 0 {
    raise @forge.Invalid("twist: use 0 with a bore")
  }
  let mut previous = 0.0
  for row in profile(p["profile"], "profile") {
    if row.y * (1 - cut) <= bore {
      raise @forge.Invalid("bore: cuts through the profile")
    }
    if twist.abs() * (row.x - previous) > 75 {
      raise @forge.Invalid(
        "twist: add intermediate profile rows for turns over 75 degrees",
      )
    }
    previous = row.x
  }
  @forge.footprint(
    radius=@forge.num(p, "radius"),
    cylinder_height=@forge.num(p, "height"),
  )
}

///|
/// Use the very same ring vertices for drawing and for lazy attachment.
fn lathe_vertex(p : @forge.Params) -> (@forge.Vec, Int32) -> @forge.Vec {
  let n = @forge.num(p, "sides").to_int()
  let radius = @forge.num(p, "radius")
  let h = @forge.num(p, "height")
  let cut = @forge.num(p, "cut")
  let ribs = @forge.num(p, "ribs")
  let twist = @forge.num(p, "twist") * TAU / 360
  (row, j) => {
    let turn = TAU * j.to_double() / n.to_double()
    let r = radius * row.y * (1 - cut * (1 - @math.cos(ribs * turn)) / 2)
    let angle = turn + twist * row.x
    @forge.vec(r * @math.cos(angle), h * row.x, r * @math.sin(angle))
  }
}

///|
fn lathe(p : @forge.Params) -> @forge.Mesh raise {
  let m = @forge.Mesh::new()
  let rows = profile(p["profile"], "profile")
  let n = @forge.num(p, "sides").to_int()
  let h = @forge.num(p, "height")
  let vertex = lathe_vertex(p)
  let bore = @forge.num(p, "bore") * @forge.num(p, "radius")
  let c = @forge.color(p, "color")
  let accent = @forge.color(p, "accent")
  for i, row in rows {
    let shade = c.times(1 - row.z).plus(accent.times(row.z))
    for j in 0..<n {
      m.vertex(vertex(row, j), shade)
    }
    if i > 0 {
      for j in 0..<n {
        let a = (i - 1) * n + j
        let b = (i - 1) * n + (j + 1) % n
        m.quad(a, a + n, b + n, b)
      }
    }
  }
  let top = (rows.length() - 1) * n
  let offset = m.vertices.length()
  if bore == 0 {
    m.vertex(@forge.vec(0, 0, 0), m.colors[0])
    m.vertex(@forge.vec(0, h, 0), m.colors[top])
    for j in 0..<n {
      let k = (j + 1) % n
      m.faces.push((offset, j, k))
      m.faces.push((offset + 1, top + k, top + j))
    }
  } else {
    for i in 0..<2 {
      for j in 0..<n {
        let angle = TAU * j.to_double() / n.to_double()
        m.vertex(
          @forge.vec(
            bore * @math.cos(angle),
            h * i.to_double(),
            bore * @math.sin(angle),
          ),
          m.colors[i * top],
        )
      }
    }
    for j in 0..<n {
      let k = (j + 1) % n
      let a = offset + j
      let b = offset + k
      m.quad(j, k, b, a)
      m.quad(a, b, b + n, a + n)
      m.quad(top + j, a + n, b + n, top + k)
    }
  }
  m
}

///|
/// Sample the outer wall at a fraction of a turn (+X towards +Z) and a
/// fraction of the total height. Only two rings are needed, even for a
/// fluted or twisted part. No mesh is built during layout.
pub fn lathe_surface(input : @forge.Params) -> @forge.Surface raise {
  let p = lathe_entry().resolve(input, "lathe")
  ignore(lathe_bounds(p))
  let rows = profile(p["profile"], "profile")
  let n = @forge.num(p, "sides").to_int()
  let vertex = lathe_vertex(p)
  // Surface requests the position and both tangents separately. Reuse
  // their common intersection within that sample, never across parts.
  let mut last = None
  fn hit(u : Double, v : Double) -> (@forge.Vec, @forge.Vec, @forge.Vec) raise {
    if last is Some((x, y, result)) && u == x && v == y {
      return result
    }
    let mut i = 1
    while i < rows.length() - 1 && v >= rows[i].x {
      i += 1
    }
    let low = rows[i - 1]
    let high = rows[i]
    let t = (v - low.x) / (high.x - low.x)
    let angle = if u == 1 { 0.0 } else { TAU * u }
    let dx = @math.cos(angle)
    let dz = @math.sin(angle)
    fn side(q : @forge.Vec) -> Double {
      dx * q.z - dz * q.x
    }
    fn slice(a : @forge.Vec, b : @forge.Vec) -> @forge.Vec {
      a.times(1 - t).plus(b.times(t))
    }
    let mut furthest = 0.0
    let mut chosen = None
    fn intersect(
      a : @forge.Vec,
      b : @forge.Vec,
      du : @forge.Vec,
      diagonal : @forge.Vec,
    ) -> Unit {
      let left = side(a)
      let right = side(b)
      // Half-open segments give one definite face at a crease.
      guard left <= 0 && right > 0 && side(du) > 0 else { return }
      let f = -left / (right - left)
      let point = a.times(1 - f).plus(b.times(f))
      let r = dx * point.x + dz * point.z
      guard r > furthest else { return }
      // Eliminate the azimuthal component of the diagonal. This tangent
      // rises in the radial plane and lies in the selected triangle.
      let dv = diagonal.plus(du.times(-side(diagonal) / side(du)))
      chosen = Some((point, du, dv))
      furthest = r
    }
    let mut a = vertex(low, 0)
    let mut c = vertex(high, 0)
    let mut start = slice(a, c)
    for j in 0..<n {
      let k = (j + 1) % n
      let b = vertex(low, k)
      let d = vertex(high, k)
      // Mesh.quad(a,c,d,b) splits along a--d. Interpolate on each
      // triangle, including the final wrap to the first ring vertex.
      let mid = slice(a, d)
      let end = slice(b, d)
      let diagonal = d.plus(a.times(-1))
      intersect(start, mid, d.plus(c.times(-1)), diagonal)
      intersect(mid, end, b.plus(a.times(-1)), diagonal)
      start = end
      a = b
      c = d
    }
    guard chosen is Some(result) else {
      raise @forge.Invalid(
        "旋转体外侧没有可用接点，请调整取样角度或高度",
      )
    }
    last = Some((u, v, result))
    result
  }
  @forge.Surface::new((u, v) => hit(u, v).0, tangents=(u, v) => {
    let (_, du, dv) = hit(u, v)
    (du, dv)
  })
}

///|
/// A circle inscribed in a local rectangle. Circumscribed unit circles
/// protect the outer edge. Adjacent slots use the two sector boundaries.
fn ring(
  area : @forge.Area,
  unit : @forge.Footprint,
  p : @forge.Params,
  _seed : Int32,
) -> @forge.Plan raise {
  let r = match (unit.radius, unit.size) {
    (Some(r), _) => r
    (_, Some(s)) => @math.hypot(s.x, s.z) / 2
    _ => raise @forge.Invalid("ring needs a footprint")
  }
  let count = @forge.num(p, "count").to_int()
  let phase = @forge.num(p, "phase")
  let turn = @forge.num(p, "turn")
  let orbit = area.width.min(area.depth) / 2 - r
  // Keep each unit inside its angular sector. The support on either
  // bisector is much smaller than the diagonal for thin radial spokes.
  let half = TAU / 2 / count.to_double()
  let required = match (unit.radius, unit.size) {
    (None, Some(s)) => {
      fn support(a : Double) -> Double {
        (@math.cos(a).abs() * s.x + @math.sin(a).abs() * s.z) / 2
      }
      let theta = turn * TAU / 360
      support(theta + half).max(support(theta - half))
    }
    _ => r
  }
  if orbit < 0 || (count > 1 && orbit * @math.sin(half) + 1.0e-9 < required) {
    raise @forge.Invalid("params.count: ring too small for unit clearance")
  }
  let placements : Array[@forge.Placement] = []
  for j in 0..<count {
    let degrees = phase + 360.0 * j.to_double() / count.to_double()
    let a = degrees * TAU / 360
    let point = @forge.vec(
      area.width / 2 + orbit * @math.sin(a),
      0,
      area.depth / 2 + orbit * @math.cos(a),
    )
    placements.push({
      key: "slot\{j}",
      pose: @forge.transform(point, yaw=degrees + turn),
    })
  }
  { placements, warnings: [], }
}

///|
fn lathe_entry() -> @forge.Entry {
  {
    id: "forge/lathe@1.0.0",
    purpose: "绕 Y 轴旋转截面，生成车削实体、空心套环或扭纹构件",
    tags: ["旋转体", "lathe", "轮廓", "柱", "球", "环"],
    contract: "底部中心，按半径排布，分区按实际高度的圆柱包围体检查。截面高度从 0 递增至 1，开孔需要直轴且小于最窄半径。外壁挂接用 mount 和 at:[周向比例,高度比例]，从 +X 向 +Z 转，orient 选 surface 可贴合面法向。",
    fields: {
      "radius": @forge.field(
        Numeric(0.001, 100),
        0.4,
        "占地与最大半径（米）",
      ),
      "height": @forge.field(Numeric(0.001, 100), 1, "总高（米）"),
      "profile": @forge.field(
        Structured("2..48 × [0..1, 0.001..1, 0..1]", (j, path) => {
          ignore(profile(j, path))
        }),
        [[0, 1, 0], [1, 1, 0]],
        "按高度递增的 [相对高度, 半径比例, 辅色权重]",
      ),
      "sides": @forge.field(Count(3, 128), 32, "每圈分段数"),
      "bore": @forge.field(Numeric(0, 0.999), 0, "贯穿孔半径比例"),
      "cut": @forge.field(Numeric(0, 0.95), 0, "凹槽深度比例"),
      "ribs": @forge.field(
        Count(1, 64),
        8,
        "周向槽数，最多为分段数的一半",
      ),
      "twist": @forge.field(
        Numeric(-720, 720),
        0,
        "总扭转角，相邻截面不超过 75 度",
      ),
      "color": @forge.field(RGB, [42, 80, 99], "主色", appearance=true),
      "accent": @forge.field(
        RGB,
        [231, 177, 82],
        "辅色。profile 每行第三个数是辅色权重，全为 0 时只用主色",
        appearance=true,
      ),
    },
    algorithm: Generator(lathe_bounds, (p, _) => lathe(p)),
  }
}

///|
fn register_radial(book : @forge.Catalog) -> Unit raise {
  @forge.register(book, lathe_entry())
  @forge.register(book, {
    id: "forge/ring@1.0.0",
    purpose: "沿内切圆等距排列并朝向圆心",
    tags: ["ring", "路径", "圆环", "环形", "放射"],
    contract: "矩形或圆形占地，外沿按外接圆留空，每个单元须放入自己的扇区",
    fields: {
      "count": @forge.field(Count(1, 2048), 6, "单元数"),
      "phase": @forge.field(Numeric(-360, 360), 0, "起点角度，0 位于 +Z"),
      "turn": @forge.field(Numeric(-360, 360), 0, "相对朝向圆心的偏角"),
    },
    algorithm: Rule(ring),
  })
}

///|
/// Revolve a meridian. Each station is (relative height, radius fraction,
/// accent weight), using the same validation and geometry as forge/lathe.
pub fn revolve(
  stations : Array[@forge.Vec],
  radius~ : Double,
  height~ : Double,
  color~ : @forge.Vec,
  accent~ : @forge.Vec = color,
  sides~ : Int32 = 32,
  bore~ : Double = 0,
  cut~ : Double = 0,
  ribs~ : Int32 = 8,
  twist~ : Double = 0,
) -> @forge.Mesh raise {
  let p : @forge.Params = {
    "profile": stations.map(row => row.to_json()),
    "radius": radius,
    "height": height,
    "color": color.to_json(),
    "accent": accent.to_json(),
    "sides": sides,
    "bore": bore,
    "cut": cut,
    "ribs": ribs,
    "twist": twist,
  }
  let e = lathe_entry()
  let resolved = e.resolve(p, "revolve")
  ignore(lathe_bounds(resolved))
  lathe(resolved)
}
