///|
/// Match XZ anchors in the same coordinate frame returned by locate.
priv struct Near {
  x : Double
  z : Double
  radius : Double
}

///|
fn read_near(q : Obj) -> Near? raise {
  guard q.get("near") is Some(data) else { return None }
  guard data is Array([x, z, radius]) else {
    raise @forge.Invalid("locate.near: expected [x, z, radius]")
  }
  Some({
    x: @forge.number(x, "locate.near.x", -1.0e12, 1.0e12),
    z: @forge.number(z, "locate.near.z", -1.0e12, 1.0e12),
    radius: @forge.number(radius, "locate.near.radius", 0, 1.0e12),
  })
}

///|
fn Near::contains(
  self : Near,
  x : Double,
  z : Double,
  margin~ : Double = 0.0,
) -> Bool {
  let dx = x - self.x
  let dz = z - self.z
  let r = self.radius + margin + 1.0e-8
  dx * dx + dz * dz <= r * r
}

///|
/// Manifest zones allow quarter turns only. Test the nearest point on
/// their world rectangles before loading any template. Include edge ties.
fn Near::intersects(self : Near, z : Zone) -> Bool {
  let a = z.frame.position
  let b = z.frame.apply(@forge.vec(z.area.width, 0, z.area.depth))
  self.contains(
    self.x.max(a.x.min(b.x)).min(a.x.max(b.x)),
    self.z.max(a.z.min(b.z)).min(a.z.max(b.z)),
    margin=z.frame.scale * 1.0e-8,
  )
}
