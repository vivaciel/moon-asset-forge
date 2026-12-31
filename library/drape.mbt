///|
/// Static folds over a surface. U crosses the folds, V runs from the rail
/// toward the hem. In the hanging sketch pitch = 90 brings +V down.
priv struct Drape {
  folds : Int32
  height : Double
  sag : Double
  scallop : Double
}

///|
fn drape(p : @forge.Params, span : Double, depth : Double) -> Drape? raise {
  let folds = if p.contains("folds") {
    @forge.num(p, "folds").to_int()
  } else if p.contains("foldDepth") || p.contains("sag") {
    5
  } else {
    0
  }
  if folds == 0 {
    return None
  }
  let height = if p.contains("foldDepth") {
    @forge.num(p, "foldDepth")
  } else {
    (0.4 * span / folds.to_double()).min(0.18 * depth)
  }
  let sag = if p.contains("sag") { @forge.num(p, "sag") } else { 0.05 * depth }
  if sag > 0.4 * depth {
    raise @forge.Invalid(
      "sag 不可超过 depth 的 40%，请减小下垂或增加布长",
    )
  }
  let hem_width = span * (1 - @forge.num(p, "taper"))
  let scallop = (0.09 * sag).min(0.06 * hem_width / folds.to_double())
  Some({ folds, height, sag: sag / depth, scallop: scallop / depth, })
}

///|
/// The base is convex in t. The smooth ramp below is bounded by
/// min(3t, 1). The sum therefore peaks at an endpoint or their join.
fn Drape::envelope(
  self : Drape,
  rise : Double,
  back : Double,
  lift : Double,
) -> Double {
  (rise + back).max(
    self.height + lift.max(4 * rise / 9 + (2 * back + lift) / 3),
  )
}

///|
fn Drape::surface(
  self : Drape,
  base : (Double, Double) -> @forge.Vec,
  width : (Double) -> Double,
) -> @forge.Surface {
  let pi = 3.141592653589793
  let count = self.folds.to_double()
  let span = width(0.5)
  @forge.Surface::new((u, v) => {
    let x = 2.0 * u - 1
    let a = pi * count * x
    // Shorten the flanks and scallop the hem. The centre keeps the
    // original drop. dt/dv >= 0.2 even at the largest allowed sag.
    let hem = self.sag * x * x + self.scallop * (1 - x * x) * (1 - @math.cos(a))
    let t = v - v * v * hem
    // Broad, slightly wandering ridges. Both deformations and their
    // derivatives vanish at the rail, including at intermediate hooks.
    let drift = (0.2 * count).min(1.15) *
      (
        1.35 * @math.sin(pi * x) * @math.cos(2.5 * t + 0.8 * x - 0.4) +
        0.75 * @math.sin(pi * t) * @math.cos(5 * x + 0.2)
      )
    let wave = 0.5 - 0.5 * @math.cos(a + drift)
    let strength = 0.84 + 0.16 * @math.cos(2 * pi * x + 0.9 - 2 * t)
    let f = (8.0 * t / 3).min(1)
    let gain = f * f * (3 - 2 * f)
    let h = self.height *
      width(t) /
      span *
      gain *
      strength *
      wave *
      (1.36 - 0.36 * wave)
    base(u, t).plus(@forge.vec(0, h, 0))
  })
}

///|
/// The packer asks by position, so the rim and the front/back share a
/// soft edge. The mesh and its normal table are both deferred until draw.
fn cloth_shading(
  draw : () -> @forge.Mesh raise,
  surface : @forge.Surface,
  nu : Int32,
  nv : Int32,
  thickness : Double,
) -> (() -> @forge.Mesh raise, (@forge.Vec) -> @forge.Vec raise) {
  let normals : Map[(Double, Double, Double), @forge.Vec] = Map([])
  fn render() -> @forge.Mesh raise {
    let mesh = draw()
    if normals.is_empty() {
      let offset = @forge.vec(0, -thickness, 0)
      let knots = surface_knots(nu)
      for v in surface_knots(nv) {
        for u in knots {
          let s = surface.sample(u, v)
          let mut edge = @forge.vec(0, 0, 0)
          if u == 0 || u == 1 {
            edge = @forge.vec(s.dv.z, 0, -s.dv.x).unit().times(2 * u - 1)
          }
          if v == 0 || v == 1 {
            edge = edge.plus(
              @forge.vec(-s.du.z, 0, s.du.x).unit().times(2 * v - 1),
            )
            edge = edge.unit()
          }
          let p = s.frame.position
          let q = p.plus(offset)
          normals[(p.x, p.y, p.z)] = edge.plus(s.normal).unit()
          normals[(q.x, q.y, q.z)] = edge.plus(s.normal.times(-1)).unit()
        }
      }
      // A severely tapered cell can face away from a smooth normal.
      // Correct the rim first. Changing Y on the skins preserves every
      // rim constraint, since the thickness is extruded parallel to Y.
      let p = mesh.vertices
      for i = mesh.faces.length() - 1; i >= 0; i = i - 1 {
        let (a, b, c) = mesh.faces[i]
        let f = sweep_cross(
          p[b].plus(p[a].times(-1)),
          p[c].plus(p[a].times(-1)),
        ).unit()
        for j in [a, b, c] {
          let key = (p[j].x, p[j].y, p[j].z)
          let n = normals[key]
          let miss = 1.0e-5 - sweep_dot(n, f)
          if miss > 0 {
            let correction = if f.y == 0 {
              f.times(miss)
            } else {
              @forge.vec(0, miss / f.y, 0)
            }
            normals[key] = n.plus(correction).unit()
          }
        }
      }
    }
    mesh
  }
  fn normal(point : @forge.Vec) -> @forge.Vec raise {
    if normals.is_empty() {
      ignore(render())
    }
    guard normals.get((point.x, point.y, point.z)) is Some(n) else {
      raise @forge.Invalid("folds 需要挂布网格上的顶点")
    }
    n
  }
  (render, normal)
}
