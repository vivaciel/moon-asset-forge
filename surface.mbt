///|
/// Convert right-handed column vectors to XYZW. Choose the largest
/// diagonal when the rotation is close to a half-turn.
pub fn Transform::from_basis(
  x : Vec,
  y : Vec,
  z : Vec,
  position : Vec,
) -> Transform raise {
  guard (dot(x, x) - 1).abs() <= 1.0e-8 &&
    (dot(y, y) - 1).abs() <= 1.0e-8 &&
    (dot(z, z) - 1).abs() <= 1.0e-8 &&
    dot(x, y).abs() <= 1.0e-8 &&
    dot(y, z).abs() <= 1.0e-8 &&
    dot(z, x).abs() <= 1.0e-8 &&
    dot(cross(x, y), z) > 0 &&
    position.finite() else {
    raise Invalid("expected right-handed orthonormal basis")
  }
  let trace = x.x + y.y + z.z
  let (axis, w) = if trace > 0 {
    let s = (1.0 + trace).sqrt() * 2
    (vec(y.z - z.y, z.x - x.z, x.y - y.x).times(1 / s), s / 4)
  } else if x.x >= y.y && x.x >= z.z {
    let s = (1.0 + x.x - y.y - z.z).sqrt() * 2
    (vec(s / 4, (y.x + x.y) / s, (z.x + x.z) / s), (y.z - z.y) / s)
  } else if y.y >= z.z {
    let s = (1.0 + y.y - x.x - z.z).sqrt() * 2
    (vec((x.y + y.x) / s, s / 4, (z.y + y.z) / s), (z.x - x.z) / s)
  } else {
    let s = (1.0 + z.z - x.x - y.y).sqrt() * 2
    (vec((x.z + z.x) / s, (y.z + z.y) / s, s / 4), (x.y - y.x) / s)
  }
  { position, axis, w, scale: 1, }
}

///|
fn dot(a : Vec, b : Vec) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
/// Functions operate in anchor coordinates on the unit parameter square.
/// Tangents can be supplied analytically or estimated from the same point function.
struct Surface {
  point : (Double, Double) -> Vec raise
  tangents : ((Double, Double) -> (Vec, Vec) raise)?
}

///|
pub fn Surface::new(
  point : (Double, Double) -> Vec raise,
  tangents? : (Double, Double) -> (Vec, Vec) raise,
) -> Surface {
  { point, tangents, }
}

///|
/// Both parameter directions are kept, even on an oblique grid. Frame +X
/// points along du, +Y along dv cross du, and +Z is the orthogonalized dv.
pub struct SurfaceSample {
  frame : Transform
  du : Vec
  dv : Vec
  normal : Vec
}

///|
/// Center the stencil in the interior. At an edge use three points on
/// the same side to stay inside the domain without losing second order.
fn surface_difference(
  f : (Double) -> Vec raise,
  x : Double,
  center : Vec,
) -> Vec raise {
  let h = 1.0e-5
  if x >= h && x <= 1.0 - h {
    return f(x + h).plus(f(x - h).times(-1)).times(0.5 / h)
  }
  let d = if x < h { h } else { -h }
  f(x + d)
  .plus(center.times(-1))
  .times(4)
  .plus(center.plus(f(x + 2 * d).times(-1)))
  .times(0.5 / d)
}

///|
pub fn Surface::sample(
  self : Surface,
  u : Double,
  v : Double,
  path~ : String = "surface",
) -> SurfaceSample raise {
  guard u.is_finite() && v.is_finite() && u >= 0 && u <= 1 && v >= 0 && v <= 1 else {
    raise Invalid("\{path}: expected surface [u,v] in [0,1], got [\{u},\{v}]")
  }
  try {
    let position = (self.point)(u, v)
    guard position.finite() else { raise Invalid("nonfinite surface position") }
    let (a, b) = match self.tangents {
      Some(tangent) => tangent(u, v)
      None =>
        (
          surface_difference(x => (self.point)(x, v), u, position),
          surface_difference(y => (self.point)(u, y), v, position),
        )
    }
    let du = a.unit() catch {
      _ => raise Invalid("degenerate surface tangent U")
    }
    let dv = b.unit() catch {
      _ => raise Invalid("degenerate surface tangent V")
    }
    let n = cross(dv, du)
    guard dot(n, n) > 1.0e-20 else {
      raise Invalid("parallel surface tangents, undefined normal")
    }
    let normal = n.unit()
    let frame = Transform::from_basis(
      du,
      normal,
      cross(du, normal).unit(),
      position,
    )
    { frame, du, dv, normal, }
  } catch {
    Invalid(msg) => raise Invalid("\{path} [\{u},\{v}]: \{msg}")
    err => raise err
  }
}

///|
pub fn Part::sample(self : Part, u : Double, v : Double) -> SurfaceSample raise {
  guard self.surface is Some(surface) else {
    raise Invalid(self.path + ": no surface provider")
  }
  surface.sample(u, v, path=self.path)
}
