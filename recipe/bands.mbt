///|
priv struct Band {
  measure : (@forge.Vec) -> Double raise
  lower : Double
  upper : Double
  side : Bool?
  size : Array[(Double, Double)]
  density : Array[(Double, Double)]
  color : Array[(Double, @forge.Vec)]
  field : String
  cost : Int32
}

///|
fn curve_number(v : Json, at : String) -> Double raise {
  @forge.number(v, at, -1.0e12, 1.0e12)
}

///|
fn[T] curve(
  m : Obj,
  key : String,
  at : String,
  read : (Json, String) -> T raise,
) -> Array[(Double, T)] raise {
  if !m.contains(key) {
    return []
  }
  let path = at + "." + key
  let values = arr(m, key, at)
  guard values.length() >= 1 && values.length() <= 64 else {
    raise @forge.Invalid(path + ": expected 1..64 stops")
  }
  let result = []
  let mut last = -1.0e13
  for v in values {
    guard v is Array([x, y]) else {
      raise @forge.Invalid(path + ": expected [distance,value]")
    }
    let d = curve_number(x, path)
    if d <= last {
      raise @forge.Invalid(path + ": expected increasing stops")
    }
    result.push((d, read(y, path)))
    last = d
  }
  result
}

///|
fn[T] interpolate(
  stops : Array[(Double, T)],
  x : Double,
  blend : (T, T, Double) -> T,
) -> T {
  for i in 1..<stops.length() {
    let (a, u) = stops[i - 1]
    let (b, v) = stops[i]
    if x <= b {
      return blend(u, v, ((x - a) / (b - a)).max(0))
    }
  }
  stops[stops.length() - 1].1
}

///|
fn lerp(a : Double, b : Double, t : Double) -> Double {
  a + (b - a) * t
}

///|
fn band_points(values : Array[Json], at : String) -> Array[@forge.Vec] raise {
  values.map(v => {
    guard v is Array([x, z]) else {
      raise @forge.Invalid(at + ": expected [x,z]")
    }
    @forge.vec(curve_number(x, at), 0, curve_number(z, at))
  })
}

///|
/// Signed shortest distance for polygons, positive inside. Open paths
/// include the end caps and use actual segments, not sample vertices.
fn band_distance(
  p : @forge.Vec,
  points : Array[@forge.Vec],
  closed : Bool,
) -> Double {
  let mut inside = false
  let mut best = 1.0e30
  let mut a = points[if closed { points.length() - 1 } else { 0 }]
  for b in points {
    let x = b.x - a.x
    let z = b.z - a.z
    let u = p.x - a.x
    let v = p.z - a.z
    let length = x * x + z * z
    let t = if length > 0 {
      ((x * u + z * v) / length).max(0).min(1)
    } else {
      0.0
    }
    best = best.min((u - t * x) * (u - t * x) + (v - t * z) * (v - t * z))
    if (a.z > p.z) != (b.z > p.z) && u < x * v / z {
      inside = !inside
    }
    a = b
  }
  let distance = best.sqrt()
  if closed && !inside {
    -distance
  } else {
    distance
  }
}

///|
fn Landscape::read_band(
  self : Landscape,
  row : Json,
  at : String,
  paths : Map[String, Array[@forge.Vec]],
) -> Band raise {
  let m = obj(
    row, at, "metric road polygon point inside range scale density color",
  )
  guard ["metric", "road", "polygon", "point"]
    .filter(key => m.contains(key))
    .length() ==
    1 else {
    raise @forge.Invalid(at + ": use one metric, road, polygon or point")
  }
  let mut cost = 1
  let measure : (@forge.Vec) -> Double raise = if m.contains("road") {
    let id = str(m, "road", at)
    guard paths.get(id) is Some(points) else {
      raise @forge.Invalid(at + ": missing road " + id)
    }
    cost = points.length()
    p => band_distance(p, points, false)
  } else if m.contains("polygon") {
    let points = band_points(arr(m, "polygon", at), at)
    guard points.length() >= 3 && points.length() <= 4096 else {
      raise @forge.Invalid(at + ": expected 3..4096 polygon vertices")
    }
    cost = points.length()
    p => band_distance(p, points, true)
  } else if m.contains("point") {
    let points = band_points([m["point"]], at)
    p => band_distance(p, points, false)
  } else {
    match str(m, "metric", at) {
      "height" => p => self.surface.height(p.x, p.z)
      "slope" =>
        p => @forge.num(obj(self.surface.probe(p.x, p.z), at, ""), "grade")
      "boundary" =>
        p => {
          (p.x - self.boundary.left)
          .min(self.boundary.right - p.x)
          .min(p.z - self.boundary.back)
          .min(self.boundary.front - p.z)
        }
      _ => raise @forge.Invalid(at + ": metric height, slope or boundary")
    }
  }
  let side = m
    .get("inside")
    .map(v => {
      guard m.contains("polygon") && v is (true | false) else {
        raise @forge.Invalid(at + ": inside needs polygon and boolean")
      }
      v == true
    })
  let (lower, upper) = if m.contains("range") {
    guard m["range"] is Array([a, b]) else {
      raise @forge.Invalid(at + ": range [min,max]")
    }
    let start = curve_number(a, at)
    (start, @forge.number(b, at, start, 1.0e12))
  } else {
    (-1.0e12, 1.0e12)
  }
  let size = curve(m, "scale", at, (v, k) => @forge.number(v, k, 0.01, 100))
  let density = curve(m, "density", at, (v, k) => @forge.number(v, k, 0, 1))
  let tint = obj(
    m.get_or_default("color", Json::empty_object()),
    at + ".color",
    "field stops",
  )
  let field = if m.contains("color") {
    str(tint, "field", at + ".color")
  } else {
    ""
  }
  let color = curve(tint, "stops", at + ".color", (v, k) => {
    @forge.vector(v, k, 0, 255)
  })
  if field != "" && color.is_empty() {
    raise @forge.Invalid(at + ": missing color stops")
  }
  if !m.contains("range") &&
    side is None &&
    size.is_empty() &&
    density.is_empty() &&
    color.is_empty() {
    raise @forge.Invalid(at + ": missing filter or curve")
  }
  {
    measure,
    lower,
    upper,
    side,
    size,
    density,
    color,
    field,
    cost: cost + size.length() + density.length() + color.length(),
  }
}

///|
fn Landscape::apply_bands(
  self : Landscape,
  inputs : Array[RoutedSlot],
  calls : Map[String, Obj],
  grid : Grid,
) -> Landscape raise {
  if !self.options.contains("bands") {
    return self
  }
  let paths = Map([])
  for row in arr(obj(self.surface.expanded(), "land", ""), "roads", "land") {
    let m = obj(row, "road", "")
    paths[str(m, "id", "road")] = band_points(arr(m, "points", "road"), "road")
  }
  let fixed = self.names("protect", calls)
  let groups = self.groups
  for name, rows in params(self.options, "bands", "land") {
    let at = "land.bands." + name
    guard calls.get(name) is Some(call) &&
      !call.contains("follow") &&
      rows is Array(list) &&
      list.length() > 0 &&
      list.length() <= 16 else {
      raise @forge.Invalid(at + ": expected leader and 1..16 bands")
    }
    if fixed.contains(name) {
      raise @forge.Invalid(
        at + ": protect requires independent unmodified placements",
      )
    }
    let filters = []
    for i, v in list {
      filters.push(self.read_band(v, at + "[" + i.to_string() + "]", paths))
    }
    groups[name] = filters
  }
  let scaling : Map[String, (@forge.Vec, Double)] = Map([])
  let mut work = 0
  for i, item in inputs {
    let batch = item.batch
    let pose = item.item.pose
    let key = item.item.key
    if calls[batch].get("follow") is Some(String(leader)) {
      if scaling.get(leader + "/" + key) is Some((origin, factor)) {
        let point = origin.plus(
          pose.position.plus(origin.times(-1)).times(factor),
        )
        let next = { ..pose, position: point, scale: pose.scale * factor, }
        inputs[i] = { ..item, item: { ..item.item, pose: next, }, }
      }
      continue
    }
    guard groups.get(batch) is Some(filters) else { continue }
    let id = batch + "/" + key
    let locked = fixed.contains(id) ||
      (self.moves.get(id) is Some(Object(change)) && change.contains("pose"))
    let values : Array[Json] = []
    let patch : Obj = Map([])
    let mut factor = 1.0
    for n, band in filters {
      work += band.cost
      if work > 32000000 {
        raise @forge.Invalid(
          "land.bands: distance budget exceeded, split or simplify",
        )
      }
      let x = (band.measure)(pose.position)
      values.push(Json::number(x))
      let reason = "band/" + batch + "/" + n.to_string()
      if !band.permits(x) ||
        (
          !locked &&
          !band.density.is_empty() &&
          @forge.sample(item.branch, reason) >=
          interpolate(band.density, x, lerp)
        ) {
        self.filtered[id] = reason
        break
      }
      if !locked && !band.size.is_empty() {
        factor *= interpolate(band.size, x, lerp)
      }
      if !band.color.is_empty() {
        let rgb = interpolate(band.color, x, (a, b, t) => {
          a.times(1 - t).plus(b.times(t))
        })
        patch[band.field] = [rgb.x.round(), rgb.y.round(), rgb.z.round()]
      }
    }
    self.readings[id] = Json::array(values)
    if self.filtered.contains(id) {
      continue
    }
    if !patch.is_empty() {
      self.styles[id] = Json::object(patch)
    }
    if factor != 1 {
      let next = { ..pose, scale: pose.scale * factor, }
      if next.scale < 1.0e-8 || next.scale > 1.0e8 {
        raise @forge.Invalid(id + ": band scale out of range")
      }
      inputs[i] = { ..item, item: { ..item.item, pose: next, }, }
      scaling[id] = (pose.position, factor)
    }
  }
  { ..self, boxes: grid.envelopes(inputs, calls), }
}

///|
fn Band::permits(band : Band, x : Double) -> Bool {
  x >= band.lower - 1.0e-8 &&
  x <= band.upper + 1.0e-8 &&
  !(band.side is Some(inside) && (x >= -1.0e-8) != inside)
}
