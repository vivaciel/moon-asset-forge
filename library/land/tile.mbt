///|
/// Only the samples needed by this zone travel to the zone template.
/// Include the shared edge vertices, even when a seam is inside a cell.
pub fn Surface::tile(
  self : Surface,
  origin : @forge.Vec,
  width : Double,
  depth : Double,
) -> (@forge.Vec, Json) raise {
  let x = origin.x
  let z = origin.z
  let l = self.column(x)
  let t = self.row(z)
  let r = ((x + width - self.origin.x) / self.dx).ceil().to_int().min(self.nx)
  let b = ((z + depth - self.origin.z) / self.dz).ceil().to_int().min(self.nz)
  if l >= r ||
    t >= b ||
    x < self.origin.x - 1.0e-8 ||
    z < self.origin.z - 1.0e-8 ||
    x + width > self.origin.x + self.width + 1.0e-8 ||
    z + depth > self.origin.z + self.depth + 1.0e-8 {
    raise @forge.Invalid("terrain: invalid tile bounds")
  }
  let mut floor_y = self.heights[t][l]
  let cover = []
  for j in t..<(b + 1) {
    for i in l..<(r + 1) {
      floor_y = floor_y.min(self.heights[j][i])
      if j < b && i < r && self.obstacle(i, j).has_prefix("road/") {
        cover.push((j - t) * (r - l) + i - l)
      }
    }
  }
  let rows = Array::makei(b - t + 1, j => {
    Array::makei(r - l + 1, i => self.heights[j + t][i + l] - floor_y)
  })
  let data : Json = {
    "x": [
      width,
      self.dx,
      (x - self.origin.x - l.to_double() * self.dx).max(0.0),
    ],
    "z": [
      depth,
      self.dz,
      (z - self.origin.z - t.to_double() * self.dz).max(0.0),
    ],
    "heights": rows,
    "roads": cover,
  }
  (@forge.vec(x + width / 2, self.origin.y + floor_y, z + depth / 2), data)
}

///|
priv struct Tile {
  x : @forge.Vec
  z : @forge.Vec
  h : Array[Array[Double]]
  roads : Array[Bool]
  size : @forge.Vec
}

///|
fn read_tile(v : Json, path : String) -> Tile raise {
  guard v is Object(m) &&
    m.length() == 4 &&
    m.get("x") is Some(xdata) &&
    m.get("z") is Some(zdata) &&
    m.get("heights") is Some(data) &&
    m.get("roads") is Some(Array(cover)) else {
    raise @forge.Invalid(path + ": expected x, z, heights and roads")
  }
  let h = samples(data, path, 0, 10000)
  let nx = h[0].length() - 1
  let nz = h.length() - 1
  fn axis(v : Json, count : Int32) -> @forge.Vec raise {
    let a = @forge.vector(v, path, 0, 200000)
    let end = a.x + a.z
    if a.x < 0.001 ||
      a.x > 10000 ||
      a.y <= 0 ||
      a.z > a.y + 1.0e-8 ||
      end > count.to_double() * a.y + 1.0e-8 ||
      end < (count - 1).to_double() * a.y - 1.0e-8 {
      raise @forge.Invalid(path + ": invalid terrain extent, stride or crop")
    }
    a
  }
  let x = axis(xdata, nx)
  let z = axis(zdata, nz)
  let roads = Array::make(nx * nz, false)
  for cell in cover {
    let n = @forge.number(cell, path, 0, (nx * nz - 1).to_double())
    if n != n.floor() {
      raise @forge.Invalid(path + ": expected integer road index")
    }
    roads[n.to_int()] = true
  }
  let mut top = 0.001
  for row in h {
    for y in row {
      top = top.max(y)
    }
  }
  { x, z, h, roads, size: @forge.vec(x.x, top, z.x), }
}

///|
/// Clip each face, rather than resampling the ground at a new resolution.
/// Interpolating the edge height keeps both sides of a shifted seam identical.
fn clip(
  poly : Array[@forge.Vec],
  x_axis : Bool,
  edge : Double,
  greater : Bool,
) -> Array[@forge.Vec] {
  guard poly.last() is Some(last) else { return [] }
  fn distance(v : @forge.Vec) -> Double {
    let d = (if x_axis { v.x } else { v.z }) - edge
    if greater {
      d
    } else {
      -d
    }
  }
  let result = []
  let mut a = last
  let mut d = distance(a)
  for b in poly {
    let next = distance(b)
    if (d < 0 && next > 0) || (d > 0 && next < 0) {
      let u = d / (d - next)
      let v = a.times(1 - u).plus(b.times(u))
      result.push(if x_axis { { ..v, x: edge, } } else { { ..v, z: edge, } })
    }
    if next >= 0 {
      result.push(b)
    }
    a = b
    d = next
  }
  result
}

///|
fn Tile::draw(
  self : Tile,
  base : @forge.Vec,
  road : @forge.Vec,
) -> @forge.Mesh raise {
  let mesh = @forge.Mesh::new()
  let nx = self.h[0].length() - 1
  let w = self.size.x / 2
  let d = self.size.z / 2
  fn vertex(i : Int32, j : Int32) -> @forge.Vec {
    @forge.vec(
      i.to_double() * self.x.y - self.x.z - w,
      self.h[j][i],
      j.to_double() * self.z.y - self.z.z - d,
    )
  }
  fn triangle(
    a : @forge.Vec,
    b : @forge.Vec,
    c : @forge.Vec,
    col : @forge.Vec,
  ) {
    let poly = clip(
      clip(
        clip(clip([a, b, c], true, -w, true), true, w, false),
        false,
        -d,
        true,
      ),
      false,
      d,
      false,
    )
    if poly.length() < 3 {
      return
    }
    let v = poly[0]
    for k in 2..<poly.length() {
      let p = poly[k - 1]
      let q = poly[k]
      if (p.z - v.z) * (q.x - v.x) - (p.x - v.x) * (q.z - v.z) <= 1.0e-18 {
        continue
      }
      let start = mesh.vertices.length()
      mesh.vertex(v, col)
      mesh.vertex(p, col)
      mesh.vertex(q, col)
      mesh.faces.push((start, start + 1, start + 2))
    }
  }
  for j in 0..<(self.h.length() - 1) {
    for i in 0..<nx {
      let a = vertex(i, j)
      let b = vertex(i, j + 1)
      let c = vertex(i + 1, j + 1)
      let e = vertex(i + 1, j)
      let col = if self.roads[j * nx + i] { road } else { base }
      if a.x >= -w && a.z >= -d && c.x <= w && c.z <= d {
        let start = mesh.vertices.length()
        for v in [a, b, c, e] {
          mesh.vertex(v, col)
        }
        mesh.quad(start, start + 1, start + 2, start + 3)
      } else {
        triangle(a, b, c, col)
        triangle(a, c, e, col)
      }
      if mesh.vertices.length() > 500000 {
        raise @forge.Invalid(
          "terrain: mesh budget exceeded, increase step or split zones",
        )
      }
    }
  }
  mesh
}

///|
pub fn register(book : @forge.Catalog) -> Unit raise {
  @forge.register(book, {
    id: "forge/terrain@1",
    purpose: "分区地形和贴地道路。整图规划与跨区避让用 forge land --example",
    tags: ["地形", "高度图", "道路", "避让", "terrain", "road"],
    contract: "底面中心，三角面高度与落点共用顶点，路面覆盖地格。用 land --example 从整图生成切片。",
    fields: {
      "tile": @forge.field(
        Structured("terrain tile", (v, path) => ignore(read_tile(v, path))),
        {
          "x": [4, 2, 0],
          "z": [4, 2, 0],
          "heights": [[0, 0, 1], [0, 1, 1], [0, 1, 2]],
          "roads": [1, 3],
        },
        "x、z 为 [范围,步长,裁切起点]。heights 为相对高度，roads 为行优先地格编号",
      ),
      "color": @forge.field(RGB, [93, 140, 81], "地面色", appearance=true),
      "roadColor": @forge.field(
        RGB,
        [183, 156, 114],
        "路面色",
        appearance=true,
      ),
    },
    algorithm: Component("library/land/tile.mbt", (c, p) => {
      let tile = read_tile(p["tile"], c.path)
      let base = @forge.color(p, "color")
      let road = @forge.color(p, "roadColor")
      c.part(@forge.footprint(size=tile.size), draw=() => tile.draw(base, road))
    }),
  })
}
