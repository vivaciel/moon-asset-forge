///|
const PATCH_MIN : Double = 0.74

///|
const PATCH_VARIATION : Double = 0.42

///|
const MAX_PATCH_SCALE : Double = PATCH_MIN + PATCH_VARIATION

///|
/// Texture-sized input, real editable instances. The cover is evaluated on
/// the same world cells as roads, before any loading boundary is applied.
priv struct GroundGrass {
  surface : @land.Surface
  cells : Array[Bool]
  asset : Json
  spacing : Double
  radius : Double
  roots : Double
  tuft : Double
  pair : (Double, Obj)?
  grades : Array[Double]
  contacts : Map[Int32, Array[@library.GroundContact]]
  blade : Double
  mut work : Int32
  seed : Int32
}

///|
fn Landscape::ground_grass(
  self : Landscape,
  raw : Obj,
  calls : Map[String, Obj],
  book : @forge.Catalog,
) -> GroundGrass? raise {
  let choice = self.options.get_or_default("grass", false)
  if choice == false {
    return None
  }
  if calls.contains("groundGrass") ||
    arr(raw, "assets", "plan").any(v => {
      v is Object(def) && def.get("id") == Some("groundGrass")
    }) {
    raise @forge.Invalid("land.grass reserves asset and batch id groundGrass")
  }
  let s = self.surface
  let seed = @forge.derive_seed(seed(raw, "plan"), "land/grass")
  let mask : Json = if choice == true { [[255]] } else { choice }
  // Reuse the existing 1..128 grayscale validator, even on a blocked map.
  ignore(
    @forge.lookup(book, "forge/mask@1", "land.grass").resolve(
      { "grid": mask },
      "land.grass",
    ),
  )
  guard mask is Array(rows) &&
    rows[0] is Array(first) &&
    first.length() <= s.nx &&
    rows.length() <= s.nz else {
    raise @forge.Invalid(
      "land.grass: mask exceeds terrain grid, reduce land.step or use a coarser mask",
    )
  }
  let cells = Array::make(s.nx * s.nz, false)
  for j in 0..<s.nz {
    guard rows[(2 * j + 1) * rows.length() / (2 * s.nz)] is Array(weights) else {
      raise @forge.Invalid("land.grass: expected mask row")
    }
    for i in 0..<s.nx {
      guard weights[(2 * i + 1) * first.length() / (2 * s.nx)]
        is Number(weight, ..) else {
        raise @forge.Invalid("land.grass: expected mask weight")
      }
      cells[j * s.nx + i] = s.obstacle(i, j) == "" &&
        weight > 0 &&
        (weight == 255 || @forge.sample(seed, "mask/r\{j}c\{i}") < weight / 255)
    }
  }
  let source = "forge/grass@1.1.0"
  // Choose once for the whole map, independent of seams, roads and masks.
  // On broad ground use the generator's single-segment blades, with room
  // for slope tufts and other scene geometry in the normal zone budgets.
  let broad = s.width * s.depth > 256.0
  let spacing = if broad { 0.42 } else { 0.32 }
  let params : Obj = if broad {
    { "length": 0.42, "spread": 0.34, "lean": 1.04, "detail": 0.22 }
  } else {
    { "length": 0.29, "spread": 0.29, "lean": 0.68, "detail": 0.27 }
  }
  // The same generator with zero lean gives a conservative root radius.
  // Measuring it here keeps blade width and growth defaults in the library.
  let runtime = @forge.Runtime::new(book)
  fn measure(params : Obj) -> Double raise {
    let patch = runtime.run("land.grass", source, params, seed)
    guard patch.bounds.radius is Some(radius) && radius > 0 else {
      raise @forge.Invalid("land.grass: expected grass with a disc footprint")
    }
    radius
  }
  let radius = measure(params)
  let roots = measure(merge(params, { "lean": 0 }))
  let tuft = measure(merge(params, { "lean": 0, "spread": 0 }))
  let pair = if broad {
    // Two closely spaced tufts fill moderate slopes. Fall back to one
    // on steep faces where burying a pair would hide most of the tips.
    let compact : Obj = { "spread": 0.19 }
    Some((measure(merge(merge(params, compact), { "lean": 0 })), compact))
  } else {
    None
  }
  let grades = Array::make(cells.length(), -1.0)

  let asset : Json = {
    "id": "groundGrass",
    "source": source,
    "params": Json::object(params),
  }
  Some({
    surface: s,
    cells,
    seed,
    asset,
    spacing,
    radius,
    roots,
    tuft,
    pair,
    grades,
    contacts: Map([]),
    blade: @forge.num(params, "length"),
    work: 0,
  })
}

///|
/// Local indices follow tile.roads even if a seam clips a cell in half.
/// Recover the integer grid origin from the crop, not a floor at the seam.
fn GroundGrass::mark(
  self : GroundGrass,
  tile : Json,
  p : @forge.Vec,
) -> Unit raise {
  let s = self.surface
  let m = obj(tile, "tile", "")
  let h = arr(m, "heights", "tile")
  guard h[0] is Array(top) &&
    arr(m, "x", "tile")[2] is Number(crop_x, ..) &&
    arr(m, "z", "tile")[2] is Number(crop_z, ..) else {
    raise @forge.Invalid("land.grass: invalid terrain tile")
  }
  let x = ((p.x - s.origin.x - crop_x) / s.dx + 0.5).floor().to_int()
  let z = ((p.z - s.origin.z - crop_z) / s.dz + 0.5).floor().to_int()
  let width = top.length() - 1
  let bare = []
  for j in 0..<(h.length() - 1) {
    for i in 0..<width {
      if !self.cells[(z + j) * s.nx + x + i] &&
        !s.obstacle(x + i, z + j).has_prefix("road/") {
        bare.push(Json::number((j * width + i).to_double()))
      }
    }
  }
  m["bare"] = Json::array(bare)
}

///|
/// Bound the height drop under a set of roots by the maximum grade of
/// the actual ground triangles. Cache one probe per touched terrain cell.
fn GroundGrass::grade(
  self : GroundGrass,
  x : Double,
  z : Double,
  reach : Double,
) -> Double raise {
  let s = self.surface
  let mut grade = 0.0
  for j in s.row(z - reach)..<(s.row(z + reach) + 1) {
    for i in s.column(x - reach)..<(s.column(x + reach) + 1) {
      let k = j * s.nx + i
      if self.grades[k] < 0 {
        let cx = s.origin.x + (i.to_double() + 0.5) * s.dx
        let cz = s.origin.z + (j.to_double() + 0.5) * s.dz
        guard s.probe(cx, cz) is Object(row) &&
          row["maxCellGrade"] is Number(n, ..) else {
          raise @forge.Invalid("land.grass: invalid terrain grade")
        }
        self.grades[k] = n
      }
      grade = grade.max(self.grades[k])
    }
  }
  grade
}

///|
fn GroundGrass::call(self : GroundGrass) -> Obj {
  {
    "id": "groundGrass",
    "asset": "groundGrass",
    "reserve": Json::number(self.radius),
  }
}

///|
/// World keys and jitter are independent of partition order. The same
/// point can occur in two clipped cells but has exactly one half-open owner.
/// Allow neighbouring grass patches to overlap. Only shrink patches against
/// real edges, using the generator's checked reservation (not a copy).
fn GroundGrass::slots(
  self : GroundGrass,
  zone : Zone,
  styles : Obj,
) -> Array[@forge.Placement] raise {
  let s = self.surface
  let spacing = self.spacing
  let nx = (s.width / spacing).ceil()
  let nz = (s.depth / spacing).ceil()
  if nx * nz > 2000000 {
    raise @forge.Invalid("land.grass: sampling budget exceeded, split the plan")
  }
  let dx = s.width / nx
  let dz = s.depth / nz
  let x0 = zone.frame.position.x
  let z0 = zone.frame.position.z
  let x1 = x0 + zone.area.width
  let z1 = z0 + zone.area.depth
  let slots : Array[@forge.Placement] = []
  let left = ((x0 - s.origin.x) / dx).floor().max(0).to_int()
  let back = ((z0 - s.origin.z) / dz).floor().max(0).to_int()
  let right = ((x1 - s.origin.x) / dx).ceil().min(nx).to_int()
  let front = ((z1 - s.origin.z) / dz).ceil().min(nz).to_int()
  for j in back..<front {
    for i in left..<right {
      let cx = s.origin.x + (i.to_double() + 0.5) * dx
      let cz = s.origin.z + (j.to_double() + 0.5) * dz
      let grade = self.grade(
        cx,
        cz,
        spacing * 0.5 + self.roots * MAX_PATCH_SCALE,
      )
      // Four independently grounded tufts replace a broad horizontal
      // patch on steeper slopes, retaining the same declared reservation.
      let k = if grade * self.roots > 0.064 { 2 } else { 1 }
      for q in 0..<(k * k) {
        let key = if k == 1 { "r\{j}c\{i}" } else { "r\{j}c\{i}t\{q}" }
        let seed = @forge.derive_seed(self.seed, key)
        let x = s.origin.x +
          (
            i.to_double() +
            ((q % k).to_double() + 0.08 + 0.84 * @forge.sample(seed, "x")) /
            k.to_double()
          ) *
          dx
        let z = s.origin.z +
          (
            j.to_double() +
            ((q / k).to_double() + 0.08 + 0.84 * @forge.sample(seed, "z")) /
            k.to_double()
          ) *
          dz
        if x < x0 ||
          x >= x1 ||
          z < z0 ||
          z >= z1 ||
          !self.cells[s.row(z) * s.nx + s.column(x)] {
          continue
        }
        let radius = self.radius *
          (PATCH_MIN + PATCH_VARIATION * @forge.sample(seed, "size"))
        let mut reach = radius
          .min(x - s.origin.x)
          .min(s.origin.x + s.width - x)
          .min(z - s.origin.z)
          .min(s.origin.z + s.depth - z)
        for r in s.row(z - reach)..<(s.row(z + reach) + 1) {
          for c in s.column(x - reach)..<(s.column(x + reach) + 1) {
            if !self.cells[r * s.nx + c] {
              let u = s.origin.x + c.to_double() * s.dx - x
              let v = s.origin.z + r.to_double() * s.dz - z
              reach = reach.min(u.max(-u - s.dx).max(v).max(-v - s.dz))
            }
          }
        }
        if !self.contacts.is_empty() {
          reach = self.clearance(x, z, reach)
        }
        if reach < self.radius * 0.08 {
          continue
        }
        // A new loading seam can reduce a patch's scale, not its ID,
        // position in XZ or seed. Skip only an unrepresentable transform.
        let scale = reach.min(x - x0).min(x1 - x).min(z - z0).min(z1 - z) /
          self.radius
        if scale < 1.0e-8 {
          continue
        }
        if slots.length() >= 20000 {
          raise @forge.Invalid(
            "land.grass: max 20000 nodes per zone, split " + zone.id,
          )
        }
        let root = if k == 1 {
          self.roots
        } else if self.pair is Some((pair, compact)) && grade * pair < 0.10 {
          styles["groundGrass/" + key] = Json::object(compact.copy())
          pair
        } else {
          styles["groundGrass/" + key] = { "spread": 0 }
          self.tuft
        }
        let y = s.height(x, z) - grade * root * scale
        let pose = @forge.transform(
          @forge.vec(x, y, z),
          yaw=360 * @forge.sample(seed, "turn"),
          scale~,
        )
        slots.push({ key, pose, })
      }
    }
  }
  slots
}
