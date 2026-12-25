///|
/// Block every touched cell before planning any road. Half-open rectangles
/// keep exact shared edges free on the other side.
pub fn Surface::block(self : Surface, rects : Array[Json]) -> Unit raise {
  let mut work = 0
  for i, rect in rects {
    guard rect is Array([x0, z0, x1, z1]) else {
      raise @forge.Invalid("land.blocks: expected [x0,z0,x1,z1]")
    }
    fn coord(v : Json) -> Double raise {
      @forge.number(v, "land.blocks", -1.0e6, 1.0e6)
    }
    let a = coord(x0)
    let b = coord(z0)
    let c = coord(x1)
    let d = coord(z1)
    if a >= c ||
      b >= d ||
      a < self.origin.x ||
      b < self.origin.z ||
      c > self.origin.x + self.width ||
      d > self.origin.z + self.depth {
      raise @forge.Invalid(
        "land.blocks: expected positive rectangle inside terrain",
      )
    }
    let hi = ((c - self.origin.x) / self.dx - 1.0e-10)
      .ceil()
      .to_int()
      .min(self.nx)
      .max(self.column(a) + 1)
    let end = ((d - self.origin.z) / self.dz - 1.0e-10)
      .ceil()
      .to_int()
      .min(self.nz)
      .max(self.row(b) + 1)
    work += (hi - self.column(a)) * (end - self.row(b))
    if work > 4000000 {
      raise @forge.Invalid("land.blocks: cell budget exceeded")
    }
    for z in self.row(b)..<end {
      for x in self.column(a)..<hi {
        self.cells[z * self.nx + x] = "block/\{i}"
      }
    }
  }
}

///|
fn Surface::cell(self : Surface, point : Json) -> Int32 raise {
  guard point is Array([x, z]) else {
    raise @forge.Invalid("land.roads: expected [x,z] point")
  }
  let u = @forge.number(x, "road.x", self.origin.x, self.origin.x + self.width)
  let v = @forge.number(z, "road.z", self.origin.z, self.origin.z + self.depth)
  self.row(v) * self.nx + self.column(u)
}

///|
/// Integer grid traversal. At corner ties take X first, giving a connected
/// band even for a road only one cell wide.
fn Surface::line(self : Surface, a : Int32, b : Int32) -> Array[Int32] {
  let dx = b % self.nx - a % self.nx
  let dz = b / self.nx - a / self.nx
  let path = [a]
  let mut p = a
  let mut x = 0
  let mut z = 0
  while p != b {
    if (2 * x + 1) * dz.abs() <= (2 * z + 1) * dx.abs() {
      p += if dx > 0 { 1 } else { -1 }
      x += 1
    } else {
      p += if dz > 0 { self.nx } else { -self.nx }
      z += 1
    }
    path.push(p)
  }
  path
}

///|
/// Shortest four-neighbour detour through cells with room for the full road.
fn Surface::detour(
  self : Surface,
  a : Int32,
  b : Int32,
  free : (Int32) -> Bool,
  id : String,
) -> Array[Int32] raise {
  let back = Array::make(self.cells.length(), -1)
  let queue = [a]
  back[a] = a
  let mut head = 0
  while head < queue.length() && back[b] == -1 {
    let p = queue[head]
    head += 1
    for q in [p + 1, p + self.nx, p - 1, p - self.nx] {
      if q < 0 ||
        q >= back.length() ||
        back[q] != -1 ||
        (p % self.nx - q % self.nx).abs() + (p / self.nx - q / self.nx).abs() !=
        1 ||
        !free(q) {
        continue
      }
      back[q] = p
      queue.push(q)
    }
  }
  if back[b] == -1 {
    raise @forge.Invalid(id + ": no route around blocks")
  }
  let mut p = b
  let path = [b]
  while p != a {
    p = back[p]
    path.push(p)
  }
  return Array::makei(path.length(), i => path[path.length() - 1 - i])
}

///|
pub fn Surface::pave(
  self : Surface,
  roads : Array[Json],
  keepout~ : Array[Json] = [],
  max_grade? : Double,
) -> Unit raise {
  if roads.is_empty() {
    return
  }
  if roads.length() > 1024 || roads.length() * self.cells.length() > 16777216 {
    raise @forge.Invalid("land.roads: route budget exceeded")
  }
  // A protected building occupies the routing mask only. It must not
  // subsequently conflict with itself during the placement pass.
  let mask = { ..self, cells: self.cells.copy(), }
  mask.block(keepout)
  if max_grade is Some(g) && (!g.is_finite() || g < 0) {
    raise @forge.Invalid("land.maxGrade: expected finite nonnegative grade")
  }
  fn steep(x : Int32, z : Int32) -> Bool {
    guard max_grade is Some(limit) else { return false }
    let (a, b) = self.grades(x, z)
    a.max(b) > limit
  }
  // Rectangular prefix sums give a constant-time clearance check even
  // when a single road covers many columns. Roads may meet or cross.
  let stride = self.nx + 1
  let sums = Array::make(stride * (self.nz + 1), 0)
  for z in 0..<self.nz {
    let mut row = 0
    for x in 0..<self.nx {
      if mask.obstacle(x, z).has_prefix("block/") || steep(x, z) {
        row += 1
      }
      sums[(z + 1) * stride + x + 1] = row + sums[z * stride + x + 1]
    }
  }
  let ids = Map([])
  let mut budget = 16777216
  for road in roads {
    guard road is Object(m) &&
      m.get("id") is Some(String(id)) &&
      id != "" &&
      id.length() <= 256 &&
      !ids.contains(id) &&
      m.get("points") is Some(Array(points)) &&
      points.length() >= 2 &&
      points.length() <= 262144 else {
      raise @forge.Invalid(
        "land.roads: expected unique id and 2..262144 points",
      )
    }
    ids[id] = true
    for key, _ in m {
      if !["id", "points", "width", "mode"].contains(key) {
        raise @forge.Invalid("land.roads: unknown field " + key)
      }
    }
    let mode = m.get_or_default(
      "mode",
      if points.length() == 2 {
        "auto"
      } else {
        "line"
      },
    )
    if mode != "line" && !(mode == "auto" && points.length() == 2) {
      raise @forge.Invalid(
        id + ": use auto with two endpoints or line with a polyline",
      )
    }
    let width = @forge.number(
      m.get_or_default("width", Json::number(self.dx.min(self.dz))),
      "road.width",
      0.000001,
      self.width.min(self.depth),
    )
    let (rx, rz) = self.road_radii(width)
    fn free(p : Int32) -> Bool {
      let x = p % self.nx
      let z = p / self.nx
      let l = x - rx
      let r = x + rx + 1
      let t = z - rz
      let b = z + rz + 1
      l >= 0 &&
      t >= 0 &&
      r <= self.nx &&
      b <= self.nz &&
      sums[b * stride + r] -
      sums[b * stride + l] -
      sums[t * stride + r] +
      sums[t * stride + l] ==
      0
    }
    let path = []
    let mut a = self.cell(points[0])
    if !free(a) {
      raise @forge.Invalid(id + ": blocked or out-of-bounds road start")
    }
    path.push(a)
    for i in 1..<points.length() {
      let b = self.cell(points[i])
      if !free(b) {
        raise @forge.Invalid(id + ": blocked or out-of-bounds road point")
      }
      let direct = self.line(a, b)
      let part = if direct.all(free) {
        direct
      } else if mode == "auto" {
        self.detour(a, b, free, id)
      } else {
        raise @forge.Invalid(id + ": line crosses a blocked cell")
      }
      if path.length() + part.length() - 1 > 262144 {
        raise @forge.Invalid(id + ": road length budget exceeded")
      }
      for j in 1..<part.length() {
        path.push(part[j])
      }
      a = b
    }
    if path.length() < 2 {
      raise @forge.Invalid(id + ": road needs at least two distinct cells")
    }
    let resolved = []
    for p in path {
      let x = p % self.nx
      let z = p / self.nx
      budget -= (2 * rx + 1) * (2 * rz + 1)
      if budget < 0 {
        raise @forge.Invalid(id + ": road cover budget exceeded")
      }
      for j in (z - rz)..<(z + rz + 1) {
        for i in (x - rx)..<(x + rx + 1) {
          self.cells[j * self.nx + i] = "road/" + id
        }
      }
      let point : Json = [
        self.origin.x + (x.to_double() + 0.5) * self.dx,
        self.origin.z + (z.to_double() + 0.5) * self.dz,
      ]
      resolved.push(point)
    }
    self.routes.push({
      "id": id,
      "width": width,
      "points": resolved,
      "mode": "line",
    })
  }
}

///|
fn Surface::road_radii(self : Surface, width : Double) -> (Int32, Int32) {
  let rx = ((width / self.dx - 1) / 2 - 1.0e-10).ceil().to_int().max(0)
  let rz = ((width / self.dz - 1) / 2 - 1.0e-10).ceil().to_int().max(0)
  (rx, rz)
}

///|
/// Maximum projected half-width of the rectangular paved cells along a path.
pub fn Surface::road_path(
  self : Surface,
  points : Array[@forge.Vec],
  width : Double,
  gap : Double,
) -> @forge.Polyline raise {
  let path = @forge.Polyline::new(points)
  guard width.is_finite() && width > 0 && width <= self.width.min(self.depth) else {
    raise @forge.Invalid("invalid road width")
  }
  let (rx, rz) = self.road_radii(width)
  let x = (rx.to_double() + 0.5) * self.dx
  let z = (rz.to_double() + 0.5) * self.dz
  let mut half = 0.0
  for i in 1..<points.length() {
    let d = points[i].plus(points[i - 1].times(-1))
    let horizontal = @math.hypot(d.x, d.z)
    if horizontal > 0 {
      half = half.max((x * d.z.abs() + z * d.x.abs()) / horizontal)
    }
  }
  path.with_clearance(half, gap)
}

///|
/// Return only one resolved path and its actual cell coverage.
pub fn Surface::road(self : Surface, id : String) -> Json raise {
  for v in self.routes {
    if v is Object(row) && row.get("id") == Some(Json::string(id)) {
      let m = row.copy()
      let (x, z) = self.road_radii(@forge.num(m, "width"))
      m["pavedXZ"] = [
        (2 * x + 1).to_double() * self.dx,
        (2 * z + 1).to_double() * self.dz,
      ]
      m["cell"] = [self.dx, self.dz]
      return Json::object(m)
    }
  }
  raise @forge.Invalid("missing road " + id)
}
