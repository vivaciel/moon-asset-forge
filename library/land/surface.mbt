///|
/// A single world lattice, independent of loading boundaries. Heights are
/// offsets from origin.y. A road changes the cover of a cell, not its height.
pub struct Surface {
  origin : @forge.Vec
  width : Double
  depth : Double
  nx : Int32
  nz : Int32
  dx : Double
  dz : Double
  priv heights : Array[Array[Double]]
  priv cells : Array[String]
  priv routes : Array[Json]
}

///|
fn samples(
  v : Json,
  path : String,
  low : Double,
  high : Double,
) -> Array[Array[Double]] raise {
  guard v is Array(rows) &&
    rows.length() >= 2 &&
    rows.length() <= 2049 &&
    rows[0] is Array(first) &&
    first.length() >= 2 &&
    first.length() <= 2049 &&
    (rows.length() - 1) * (first.length() - 1) <= 262144 else {
    raise @forge.Invalid(
      path +
      ": expected rectangular vertex grid, 2..2049 vertices per side, at most 262144 cells",
    )
  }
  rows.map(row => {
    guard row is Array(values) && values.length() == first.length() else {
      raise @forge.Invalid(path + ": ragged height rows")
    }
    values.map(n => @forge.number(n, path, low, high))
  })
}

///|
pub fn Surface::new(
  origin : @forge.Vec,
  width : Double,
  depth : Double,
  seed : Int32,
  terrain~ : Json = "flat",
  step~ : Double = 2,
  relief~ : Double = 3,
) -> Surface raise {
  if !origin.finite() ||
    !width.is_finite() ||
    !depth.is_finite() ||
    width < 0.001 ||
    depth < 0.001 ||
    width > 200000 ||
    depth > 200000 ||
    !step.is_finite() ||
    step < 0.01 ||
    !relief.is_finite() ||
    relief < 0 ||
    relief > 4000 {
    raise @forge.Invalid("land: invalid extent, step or relief")
  }
  let heights = if terrain is Array(_) {
    samples(terrain, "land.terrain", -4000, 4000)
  } else {
    guard terrain == "flat" || terrain == "hills" else {
      raise @forge.Invalid("land.terrain: use flat, hills or a height grid")
    }
    let nx = (width / step).ceil().to_int().max(1)
    let nz = (depth / step).ceil().to_int().max(1)
    if nx > 2048 || nz > 2048 || nx * nz > 262144 {
      raise @forge.Invalid(
        "land: more than 2048 cells per side or 262144 cells, increase step",
      )
    }
    let phase = @forge.sample(seed, "land/phase") * 6.283185307179586
    Array::makei(nz + 1, r => {
      Array::makei(nx + 1, c => {
        let x = c.to_double() * width / nx.to_double()
        let z = r.to_double() * depth / nz.to_double()
        if terrain == "flat" {
          0.0
        } else {
          relief *
          (
            0.5 +
            0.32 * @math.sin(x / 11 + phase) * @math.cos(z / 13 - phase) +
            0.18 * @math.sin((x + z) / 6 + phase)
          )
        }
      })
    })
  }
  let nx = heights[0].length() - 1
  let nz = heights.length() - 1
  {
    origin,
    width,
    depth,
    nx,
    nz,
    dx: width / nx.to_double(),
    dz: depth / nz.to_double(),
    heights,
    cells: Array::make(nx * nz, ""),
    routes: [],
  }
}

///|
pub fn Surface::column(self : Surface, x : Double) -> Int32 {
  ((x - self.origin.x) / self.dx)
  .floor()
  .max(0.0)
  .min((self.nx - 1).to_double())
  .to_int()
}

///|
pub fn Surface::row(self : Surface, z : Double) -> Int32 {
  ((z - self.origin.z) / self.dz)
  .floor()
  .max(0.0)
  .min((self.nz - 1).to_double())
  .to_int()
}

///|
/// Sample the very same two triangles that the tile component draws.
/// The common diagonal is the one from (0,0) to (1,1).
pub fn Surface::height(self : Surface, x : Double, z : Double) -> Double raise {
  let u = (x - self.origin.x) / self.dx
  let v = (z - self.origin.z) / self.dz
  if !u.is_finite() ||
    !v.is_finite() ||
    u < -1.0e-8 ||
    v < -1.0e-8 ||
    u > self.nx.to_double() + 1.0e-8 ||
    v > self.nz.to_double() + 1.0e-8 {
    raise @forge.Invalid("land: point outside terrain")
  }
  let i = self.column(x)
  let j = self.row(z)
  let a = u - i.to_double()
  let b = v - j.to_double()
  let h = self.heights
  let mid = if a >= b { (a - b) * h[j][i + 1] } else { (b - a) * h[j + 1][i] }
  self.origin.y + (1 - a.max(b)) * h[j][i] + mid + a.min(b) * h[j + 1][i + 1]
}

///|
pub fn Surface::expanded(self : Surface) -> Json {
  { "terrain": self.heights, "roads": self.routes }
}

///|
pub fn Surface::obstacle(self : Surface, x : Int32, z : Int32) -> String {
  self.cells[z * self.nx + x]
}

///|
/// Grades of the two rendered triangles, below and above the XZ diagonal.
fn Surface::grades(self : Surface, x : Int32, z : Int32) -> (Double, Double) {
  let a = self.heights[z][x]
  let b = self.heights[z + 1][x]
  let c = self.heights[z + 1][x + 1]
  let d = self.heights[z][x + 1]
  (
    @math.hypot((d - a) / self.dx, (c - d) / self.dz),
    @math.hypot((c - b) / self.dx, (b - a) / self.dz),
  )
}

///|
pub fn Surface::probe(self : Surface, x : Double, z : Double) -> Json raise {
  let y = self.height(x, z)
  let i = self.column(x)
  let j = self.row(z)
  let (a, b) = self.grades(i, j)
  let lower = (x - self.origin.x) / self.dx - i.to_double() >=
    (z - self.origin.z) / self.dz - j.to_double()
  let ox = self.origin.x + self.dx * i.to_double()
  let oz = self.origin.z + self.dz * j.to_double()
  let obstacle = self.obstacle(i, j)
  {
    "point": [x, z],
    "height": y,
    "grade": if lower {
      a
    } else {
      b
    },
    "maxCellGrade": a.max(b),
    "bounds": [ox, oz, ox + self.dx, oz + self.dz],
    "obstacle": if obstacle == "" {
      Json::null()
    } else {
      Json::string(obstacle)
    },
  }
}
