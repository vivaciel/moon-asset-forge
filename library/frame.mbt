///|
/// Interpolate centres on the actual sampled spine, never on the raw
/// control polygon. Transport V through the same turn as the ring builder.
fn Sweep::frame(self : Sweep, fraction : Double) -> @forge.Transform raise {
  let fraction = if self.looped && fraction == 1.0 { 0.0 } else { fraction }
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
  let (u, v) = turn_section(
    u,
    sweep_cross(z, u).unit(),
    self.twist * (fraction - a.fraction),
  )
  @forge.Transform::from_basis(
    u,
    v,
    z,
    mix_point(a.p, b.p, t).plus(self.origin.times(-1)),
  )
}
