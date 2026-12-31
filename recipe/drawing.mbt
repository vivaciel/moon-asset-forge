///|
/// Convert points on the line to cubic handles. Short neighbours limit
/// each other so a short stroke beside a long one keeps its local bend.
fn drawing_handles(
  points : Array[@forge.Vec],
  closed~ : Bool,
) -> Array[@forge.Vec] raise {
  let n = points.length()
  let edges = Array::makei(if closed { n } else { n - 1 }, i => {
    points[(i + 1) % n].plus(points[i].times(-1))
  })
  let lengths = Array::makei(edges.length(), i => {
    let d = edges[i]
    let length = (d.x * d.x + d.y * d.y + d.z * d.z).sqrt()
    guard length >= 1.0e-9 else {
      raise @forge.Invalid(
        "smooth 请去掉相邻重复点 [\{i}] 和 [\{(i + 1) % n}]",
      )
    }
    length
  })
  let result = []
  for i in 0..<n {
    let a = if !closed && i == 0 { 0 } else { (i + n - 1) % n }
    let b = i.min(edges.length() - 1)
    let handle = edges[a]
      .times(lengths[b])
      .plus(edges[b].times(lengths[a]))
      .times(1 / (3 * (lengths[a] + lengths[b])))
    if handle == @forge.vec(0, 0, 0) {
      raise @forge.Invalid(
        "smooth 遇到原路折返，请移动转折点 [\{i}] 或分两笔画",
      )
    }
    result.push(handle)
  }
  result
}

///|
/// Preserve the first corner and the authored edge labels under reversal.
/// The sweep accepts a polygon, so sample only the closed contour here.
fn draw_outline(p : Obj, smooth : Bool) -> Unit raise {
  guard !p.contains("profiles") && !p.contains("width") else {
    raise @forge.Invalid(
      "outline 已指定截面，请勿同时传 profiles 或 width",
    )
  }
  let points = arr(p, "outline", "--params")
  if points.length() > 1 && points[0] == points[points.length() - 1] {
    ignore(points.pop())
  }
  let n = points.length()
  guard n >= 3 && n <= 96 else {
    raise @forge.Invalid("outline 需要 3 到 96 个 [x,y] 顶点")
  }
  let xy = Array::makei(points.length(), i => {
    guard points[i] is Array([x, y]) else {
      raise @forge.Invalid("outline 请用 [x,y] 顶点，检查 outline[\{i}]")
    }
    @forge.vec(
      @forge.number(x, "outline[\{i}][0]", -1000, 1000),
      @forge.number(y, "outline[\{i}][1]", -1000, 1000),
      0,
    )
  })
  let mut area = 0.0
  for i, a in xy {
    let b = xy[(i + 1) % n]
    area += a.x * b.y - a.y * b.x
  }
  // Report unsmoothed points before the source order is lost. Walk the
  // same winding and triples as check_section, including the closing edge.
  if !smooth {
    fn original(i : Int32) -> Int32 {
      if area < 0 {
        (n - i % n) % n
      } else {
        i % n
      }
    }
    for k in 0..<n {
      let i = original(k)
      let j = original(k + 1)
      let l = original(k + 2)
      let a = xy[i]
      let b = xy[j]
      let c = xy[l]
      if ((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)).abs() < 1.0e-12 {
        let prefix = "profiles.main[\{(k+1)%n}]: duplicate or collinear neighbours"
        if a == b || b == c {
          let (x, y) = if a == b { (i, j) } else { (j, l) }
          raise @forge.Invalid(
            prefix +
            "，原稿 outline[\{x.min(y)}] 与 outline[\{x.max(y)}] 重复 \{points[x].stringify()}，拼接时只保留一个端点",
          )
        }
        raise @forge.Invalid(
          prefix +
          "，原稿 outline[\{i}]、outline[\{j}] \{points[j].stringify()}、outline[\{l}] 共线或过近，请检查中间点",
        )
      }
    }
  }
  let steps = if smooth { (96 / n).min(6) } else { 1 }
  if smooth && steps < 2 {
    raise @forge.Invalid(
      "平滑轮廓最多 48 个点。已有密集轮廓可直接去掉 smooth",
    )
  }
  if p.get("bands") is Some(Array(names)) && !names.is_empty() {
    guard names.length() == n else {
      raise @forge.Invalid("bands 请按原轮廓每条边给一个名称")
    }
    p["bands"] = Json::array(
      Array::makei(n * steps, i => {
        names[if area < 0 { n - 1 - i / steps } else { i / steps }]
      }),
    )
  }
  let contour = if smooth {
    let h = drawing_handles(xy, closed=true)
    Array::makei(n * steps, k => {
      let i = k / steps
      let j = (i + 1) % n
      let t = (k % steps).to_double() / steps.to_double()
      let u = 1.0 - t
      let q = xy[i]
        .times(u * u * (1 + 2 * t))
        .plus(xy[j].times(t * t * (1 + 2 * u)))
        .plus(h[i].times(3 * t * u * u))
        .plus(h[j].times(-3 * t * t * u))
      ([q.x, q.y] : Json)
    })
  } else {
    points
  }
  let count = contour.length()
  p["profiles"] = if area < 0 {
    { "main": Array::makei(count, i => contour[(count - i) % count]) }
  } else {
    { "main": contour }
  }
  p.remove("outline")
}

///|
/// Width samples are in metres, equally spaced by travelled distance.
/// Use the sweep's existing stations for interpolation and validation.
fn draw_width(p : Obj, width : Json) -> Unit raise {
  guard !p.contains("profiles") else {
    raise @forge.Invalid(
      "width 已指定方形截面，请勿同时传 profiles",
    )
  }
  let size = if width is Array(rows) {
    guard rows.length() >= 2 && rows.length() <= 64 && !p.contains("stations") else {
      raise @forge.Invalid(
        "width 数组需要 2 到 64 个线宽，请勿同时传 stations",
      )
    }
    let values = Array::makei(rows.length(), i => {
      @forge.number(rows[i], "width[\{i}]", 0.00001, 2000)
    })
    // Two anchors already define a straight stroke. Stations insert the
    // exact width changes without the default eight subdivisions.
    if p.get("path") is Some(Array([_, _])) && !p.contains("steps") {
      p["steps"] = 1
    }
    let widest = values.fold(init=0.0, (a, b) => a.max(b))
    if values.any(v => v / widest < 0.0001) {
      raise @forge.Invalid("width 最细处至少为最宽处的万分之一")
    }
    p["stations"] = Json::array(
      Array::makei(values.length(), i => {
        let at = i.to_double() / (values.length() - 1).to_double()
        { "at": at, "profile": "main", "scale": values[i] / widest }
      }),
    )
    widest
  } else {
    @forge.number(width, "width", 0.00001, 2000)
  }
  let a = Json::number(-size / 2)
  let b = Json::number(size / 2)
  p["profiles"] = { "main": [[a, a], [b, a], [b, b], [a, b]] }
  p.remove("width")
}

///|
/// A flat stroke uses the existing loft. U is left of a forward XY stroke,
/// V is depth. Keep the original centreline available to mounted ornaments.
fn draw_band(p : Obj, width : Json) -> Unit raise {
  guard !p.contains("profiles") && !p.contains("stations") else {
    raise @forge.Invalid("宽厚简写与 profiles、stations 选一种")
  }
  let offset = @forge.number(
    p.get_or_default("offset", 0),
    "offset",
    -1000,
    1000,
  )
  let depth = p.get_or_default("depth", width)
  fn samples(v : Json, key : String) -> Array[Double] raise {
    if v is Array(rows) {
      guard rows.length() >= 2 && rows.length() <= 32 else {
        raise @forge.Invalid(key + " 请用一个数或 2 到 32 个采样值")
      }
      rows.map(x => @forge.number(x, key, 0.00001, 2000))
    } else {
      [@forge.number(v, key, 0.00001, 2000)]
    }
  }
  let widths = samples(width, "width")
  let depths = samples(depth, "depth")
  let count = widths.length().max(depths.length())
  guard widths.length() == 1 ||
    depths.length() == 1 ||
    widths.length() == depths.length() else {
    raise @forge.Invalid(
      "宽厚同时渐变时请给相同数量的采样值，也可固定其中一项",
    )
  }
  let profiles : Obj = Map([])
  let stations : Array[Json] = []
  for i in 0..<count {
    let w = widths[i.min(widths.length() - 1)] / 2
    let d = depths[i.min(depths.length() - 1)] / 2
    let key = if i == 0 { "main" } else { "band\{i}" }
    let a = offset - w
    let b = offset + w
    profiles[key] = [[a, -d], [b, -d], [b, d], [a, d]]
    if count > 1 {
      stations.push({
        "at": i.to_double() / (count - 1).to_double(),
        "profile": key,
      })
    }
  }
  p["profiles"] = Json::object(profiles)
  if count > 1 {
    p["stations"] = Json::array(stations)
  }
  if !p.contains("bands") {
    p["bands"] = ["face", "rim", "face", "rim"]
  }
  for key in ["depth", "width", "offset"] {
    p.remove(key)
  }
}

///|
/// Keep +Y for every previously valid 3D stroke. At a loop seam the
/// starting tangent bisects the incoming and outgoing segment directions.
fn drawing_up(p : Obj) -> Unit raise {
  guard !p.contains("up") &&
    p.get("path") is Some(Array(rows)) &&
    rows.length() >= 2 else {
    return
  }
  fn point(i : Int32) -> @forge.Vec raise {
    @forge.vector(rows[i], "path[\{i}]", -10000, 10000)
  }
  // Leave invalid segments to the path validator, which reports the index.
  fn usable(d : @forge.Vec) -> Bool {
    d.x * d.x + d.y * d.y + d.z * d.z >= 1.0e-18
  }
  let a = point(0)
  let first = point(1).plus(a.times(-1))
  guard usable(first) else { return }
  let mut tangent = first.unit()
  if rows[0] == rows[rows.length() - 1] && rows.length() >= 4 {
    let last = a.plus(point(rows.length() - 2).times(-1))
    guard usable(last) else { return }
    let both = last.unit().plus(tangent)
    guard usable(both) else { return }
    tangent = both.unit()
  }
  if tangent.x * tangent.x + tangent.z * tangent.z < 1.0e-18 {
    p["up"] = [0, 0, 1]
  }
}

///|
fn sweep_drawing(p : Obj) -> Unit raise {
  let smooth = match p.get("smooth") {
    Some(True) => true
    Some(False) | None => false
    _ => raise @forge.Invalid("smooth 请用 true 或 false")
  }
  p.remove("smooth")
  let bend = match p.get("bend") {
    Some(value) => {
      guard !smooth && p.get_or_default("bezier", false) == false else {
        raise @forge.Invalid(
          "bend 请用折线 path，与 smooth、bezier 选一种",
        )
      }
      guard p.contains("path") else {
        raise @forge.Invalid("bend 需要折线 path")
      }
      p.remove("bend")
      @forge.number(value, "bend", 0.00001, 10000)
    }
    None => 0.0
  }
  if p.get("diameter") is Some(diameter) {
    guard p.contains("path") &&
      !["width", "depth", "offset", "outline", "profiles"].any(k => {
        p.contains(k)
      }) else {
      raise @forge.Invalid(
        "diameter 请搭配 path，勿重复给 width、depth、offset、outline 或 profiles",
      )
    }
    let r = @forge.number(diameter, "diameter", 0.0001, 2000) / 2
    if bend > 0 && bend <= r {
      raise @forge.Invalid(
        "bend 是中心线半径，必须大于管半径 \{r} 米",
      )
    }
    p["profiles"] = {
      "main": Array::makei(32, i => {
        let angle = i.to_double() * 3.141592653589793 / 16
        ([r * @math.cos(angle), r * @math.sin(angle)] : Json)
      }),
    }
    if bend == 0 &&
      !smooth &&
      p.get_or_default("bezier", false) == false &&
      !p.contains("steps") {
      p["steps"] = 1
    }
    p.remove("diameter")
  } else if bend > 0 &&
    p.get("path") is Some(Array([Array([_, _]), _, _, ..])) &&
    p.get("width") is Some(Number(w, ..)) &&
    !["offset", "up", "stations"].any(k => p.contains(k)) &&
    bend <= w / 2 {
    // With the default XY drawing frame, width lies in the bend plane.
    // General 3D and tapered profiles use the sweep's actual fold check.
    raise @forge.Invalid("bend 必须大于弯曲方向的半宽 \{w / 2} 米")
  }
  let outline = p.contains("outline")
  if outline {
    draw_outline(p, smooth)
  } else if smooth &&
    (!p.contains("path") || p.get_or_default("bezier", false) != false) {
    raise @forge.Invalid(
      "smooth 需要经过的点。已有贝塞尔控制点请只用 bezier",
    )
  }
  if p.contains("path") &&
    p.get("width") is Some(width) &&
    (p.contains("depth") || p.contains("offset")) {
    draw_band(p, width)
  } else if p.get("depth") is Some(depth) {
    guard !p.contains("path") && p.get_or_default("bezier", false) == false else {
      raise @forge.Invalid(
        "depth 已指定直线拉伸，请勿同时指定路径或开启 bezier",
      )
    }
    ignore(@forge.number(depth, "depth", 0.000001, 10000))
    p["path"] = [[0, 0, 0], [0, 0, depth]]
    if !p.contains("steps") {
      p["steps"] = 1
    }
    p.remove("depth")
  }
  if p.get("width") is Some(width) {
    draw_width(p, width)
  }
  if p.get("path") is Some(Array([Array([_, _]), ..])) {
    let rows = arr(p, "path", "--params")
    p["path"] = Json::array(
      Array::makei(rows.length(), i => {
        guard rows[i] is Array([x, y]) else {
          raise @forge.Invalid(
            "path 请统一用 [x,y] 或 [x,y,z]，检查 path[\{i}]",
          )
        }
        [x, y, 0]
      }),
    )
    if !p.contains("up") {
      p["up"] = [0, 0, 1]
    }
  }
  if bend > 0 {
    draw_bends(p, bend)
  } else if smooth && !outline {
    let rows = arr(p, "path", "--params")
    guard rows.length() >= 2 && rows.length() <= 86 else {
      raise @forge.Invalid("平滑曲线需要 2 到 86 个经过点")
    }
    let points = Array::makei(rows.length(), i => {
      @forge.vector(rows[i], "path[\{i}]", -10000, 10000)
    })
    let closed = points[0] == points[points.length() - 1]
    if closed {
      guard points.length() >= 4 else {
        raise @forge.Invalid(
          "path[0] 闭环需要至少三个不同点后再回到首点",
        )
      }
      ignore(points.pop())
    }
    if points.length() == 2 {
      return drawing_up(p)
    }
    let h = drawing_handles(points, closed~)
    let controls = [rows[0]]
    for i in 1..<rows.length() {
      let j = i % points.length()
      controls.push(points[i - 1].plus(h[i - 1]).to_json())
      controls.push(points[j].plus(h[j].times(-1)).to_json())
      controls.push(rows[i])
    }
    p["path"] = Json::array(controls)
    p["bezier"] = true
  }
  drawing_up(p)
}
