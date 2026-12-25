///|
pub fn Transform::fits_box(t : Transform, s : Vec, size : Vec) -> Bool {
  for x in [-s.x / 2, s.x / 2] {
    for y in [0.0, s.y] {
      for z in [-s.z / 2, s.z / 2] {
        let p = t.apply(vec(x, y, z))
        if p.x.abs() > size.x / 2 + 1.0e-8 ||
          p.z.abs() > size.z / 2 + 1.0e-8 ||
          p.y < -1.0e-8 ||
          p.y > size.y + 1.0e-8 {
          return false
        }
      }
    }
  }
  true
}

///|
/// The support of a projected disc along one world axis is the length
/// of that axis's components along the two rotated radial basis vectors.
/// Checking both caps bounds the entire convex cylinder without a mesh.
pub fn Transform::cylinder_inside(
  t : Transform,
  r : Double,
  h : Double,
  contains : (Vec) -> Bool,
) -> Bool {
  let radial = { ..t, position: vec(0, 0, 0), }
  let u = radial.apply(vec(r, 0, 0))
  let v = radial.apply(vec(0, 0, r))
  let extent = vec(
    (u.x * u.x + v.x * v.x).sqrt(),
    (u.y * u.y + v.y * v.y).sqrt(),
    (u.z * u.z + v.z * v.z).sqrt(),
  )
  for center in [t.position, t.apply(vec(0, h, 0))] {
    if !contains(center.plus(extent)) ||
      !contains(center.plus(extent.times(-1))) {
      return false
    }
  }
  true
}

///|
/// Test an actual footprint in the shared slot's local coordinates.
/// Slot positions and poses are relative to the instance's anchor.
pub fn Footprint::fits_slot(
  b : Footprint,
  t : Transform,
  slot : Footprint,
  path : String,
) -> Bool raise {
  t.validate(path)
  b.check(path)
  slot.check(path)
  if b.size is None && b.radius is None {
    return false
  }
  if slot.size is Some(s) {
    if b.size is Some(box) {
      return t.fits_box(box, s)
    }
    guard b.radius is Some(r) && b.cylinder_height is Some(h) else {
      raise Invalid(path + ": rectangular reservation requires cylinder height")
    }
    return t.cylinder_inside(r, h, p => {
      p.x.abs() <= s.x / 2 + 1.0e-8 &&
      p.z.abs() <= s.z / 2 + 1.0e-8 &&
      p.y >= -1.0e-8 &&
      p.y <= s.y + 1.0e-8
    })
  }
  // A radial slot has no ceiling. Account for tilted axes at both ends.
  guard slot.radius is Some(limit) else { return false }
  fn inside_disc(p : Vec, r : Double) -> Bool {
    (p.x * p.x + p.z * p.z).sqrt() + r <= limit + 1.0e-8
  }
  if b.size is Some(box) {
    for x in [-box.x / 2, box.x / 2] {
      for y in [0.0, box.y] {
        for z in [-box.z / 2, box.z / 2] {
          if !inside_disc(t.apply(vec(x, y, z)), 0) {
            return false
          }
        }
      }
    }
    return true
  }
  let radius = b.radius.unwrap() * t.scale
  if b.cylinder_height is Some(h) {
    if !inside_disc(t.apply(vec(0, h, 0)), radius) {
      return false
    }
  } else if t.axis.x.abs() + t.axis.z.abs() > 1.0e-8 {
    return false
  }
  inside_disc(t.position, radius)
}

///|
/// Reuse the retained slots from arrange/mix. The offset is local to a
/// slot, independent of the first layer's chosen model or scale variation.
pub fn Binding::follow(
  self : Binding,
  name : String,
  source : Batch,
  offset~ : Transform = at(0, 0, 0),
) -> Batch raise {
  let owner = self.owner
  let id = owner.path + "/" + name
  valid_key(name, owner.path)
  if !physical_equal(source.owner, owner) {
    raise Invalid(id + ": batch belongs to another call")
  }
  let unit = self.measure()
  if !unit.fits_slot(offset, source.reserve, id) {
    raise Invalid(id + ": layer exceeds shared reservation")
  }
  fn check(part : Part, relative : Transform) -> Unit raise {
    if (
        part.bounds.size is Some(_) ||
        part.bounds.radius is Some(_) ||
        part.draw is Some(_) ||
        part.external is Some(_)
      ) &&
      !part.bounds.fits_slot(relative, source.reserve, part.path) {
      raise Invalid(part.path + ": layer exceeds shared reservation")
    }
    for child in part.children {
      check(child, relative.compose(child.pose))
    }
  }
  let items = []
  let mut last = None
  for slot in source.slots {
    let part = self
      .spawn(name + "/" + slot.key)
      .place(slot.pose.compose(offset))
    part.bounds.check_slot(unit, part.path)
    check(part, offset)
    items.push(part)
    last = Some(part.pose)
  }
  { ..source, items, last, warnings: [], }
}
