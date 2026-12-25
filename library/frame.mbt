///|
/// Convert right-handed column vectors to XYZW. Choose the largest
/// diagonal when the rotation is close to a half-turn.
fn basis(
  x : @forge.Vec,
  y : @forge.Vec,
  z : @forge.Vec,
  position : @forge.Vec,
) -> @forge.Transform {
  let trace = x.x + y.y + z.z
  let (axis, w) = if trace > 0 {
    let s = (1.0 + trace).sqrt() * 2
    (@forge.vec(y.z - z.y, z.x - x.z, x.y - y.x).times(1 / s), s / 4)
  } else if x.x >= y.y && x.x >= z.z {
    let s = (1.0 + x.x - y.y - z.z).sqrt() * 2
    (@forge.vec(s / 4, (y.x + x.y) / s, (z.x + x.z) / s), (y.z - z.y) / s)
  } else if y.y >= z.z {
    let s = (1.0 + y.y - x.x - z.z).sqrt() * 2
    (@forge.vec((x.y + y.x) / s, s / 4, (z.y + y.z) / s), (z.x - x.z) / s)
  } else {
    let s = (1.0 + z.z - x.x - y.y).sqrt() * 2
    (@forge.vec((x.z + z.x) / s, (y.z + z.y) / s, s / 4), (x.y - y.x) / s)
  }
  { position, axis, w, scale: 1, }
}

///|
/// Interpolate centres on the actual sampled spine, never on the raw
/// control polygon. Transport V through the same turn as the ring builder.
fn Sweep::frame(self : Sweep, fraction : Double) -> @forge.Transform raise {
  let mut lo = 0
  let mut hi = self.frames.length() - 1
  while hi - lo > 1 {
    let mid = (lo + hi) / 2
    if self.frames[mid].fraction <= fraction {
      lo = mid
    } else {
      hi = mid
    }
  }
  let a = self.frames[lo]
  let b = self.frames[hi]
  let t = (fraction - a.fraction) / (b.fraction - a.fraction)
  let from = sweep_cross(a.u, a.v)
  let z = mix_point(from, sweep_cross(b.u, b.v), t).unit()
  let k = sweep_cross(from, z)
  let d = sweep_cross(k, a.v)
  let v = a.v
    .plus(d)
    .plus(sweep_cross(k, d).times(1 / (1 + sweep_dot(from, z))))
  let u = sweep_cross(v, z).unit()
  basis(
    u,
    sweep_cross(z, u).unit(),
    z,
    mix_point(a.p, b.p, t).plus(self.origin.times(-1)),
  )
}
