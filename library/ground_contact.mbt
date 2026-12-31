///|
/// A horizontal solid in world coordinates. Distance is positive outside
/// the footprint. The vertical interval is compared with the local terrain.
pub struct GroundContact {
  bottom : Double
  top : Double
  distance : (Double, Double) -> Double
}

///|
/// Even/odd containment and distance to the nearest edge. Concave banks
/// must keep their inlets, including when an outline is rotated or scaled.
fn bank_distance(ring : Array[@forge.Vec], x : Double, z : Double) -> Double {
  let mut inside = false
  let mut nearest = 1.0e30
  let mut a = ring[ring.length() - 1]
  for b in ring {
    let dx = b.x - a.x
    let dz = b.z - a.z
    let u = x - a.x
    let v = z - a.z
    if (a.z > z) != (b.z > z) && u < dx * v / dz {
      inside = !inside
    }
    let length = dx * dx + dz * dz
    if length > 0 {
      let t = ((u * dx + v * dz) / length).clamp(min=0, max=1)
      let rx = u - t * dx
      let rz = v - t * dz
      nearest = nearest.min(rx * rx + rz * rz)
    }
    a = b
  }
  if inside {
    -nearest.sqrt()
  } else {
    nearest.sqrt()
  }
}

///|
/// Use only resolved library parameters. A drawing extruded along local Z
/// can be laid flat by the caller, so test the actual rings in world space.
/// No mesh, cap triangulation, material or naming convention is needed.
fn bank_prism(p : @forge.Params, t : @forge.Transform) -> GroundContact? raise {
  guard p.get("path") is Some(Array([_, _])) else { return None }
  let guide = sweep_guide(p)
  let start = guide.frames[0]
  let end = guide.frames[guide.frames.length() - 1]
  let origin = guide.origin.times(-1)
  let bottom = t.apply(start.p.plus(origin)).y
  let top = t.apply(end.p.plus(origin)).y
  if (top - bottom).abs() < 1.0e-8 {
    return None
  }
  let section = start.section()
  let ring = section.map(q => t.apply(start.point(q).plus(origin)))
  for point in ring {
    if (point.y - bottom).abs() > 1.0e-8 {
      return None
    }
  }
  for frame in guide.frames {
    if frame.section() != section {
      return None
    }
  }
  Some({
    bottom: bottom.min(top),
    top: top.max(bottom),
    distance: (x, z) => bank_distance(ring, x, z),
  })
}

///|
/// Resolve a filled base from a validated instance without drawing it.
/// Open shells, organic shapes and group reservations are not solids.
pub fn ground_contact(
  source : String,
  p : @forge.Params,
  bounds : @forge.Footprint,
  t : @forge.Transform,
) -> GroundContact? raise {
  if source == "forge/sweep@1" {
    return bank_prism(p, t)
  }
  if t.axis.x.abs() + t.axis.z.abs() > 1.0e-8 {
    return None
  }
  let bottom = t.position.y
  if bounds.size is Some(size) &&
    (
      source.has_prefix("forge/brick@") ||
      source == "forge/block@1" ||
      source == "forge/rounded-box@1"
    ) {
    let inverse = t.inverse()
    let r = if source == "forge/rounded-box@1" {
      @forge.num(p, "bevel")
    } else {
      0.0
    }
    return Some({
      bottom,
      top: bottom + size.y * t.scale,
      distance: (x, z) => {
        let q = inverse.apply(@forge.vec(x, bottom, z))
        let dx = q.x.abs() - size.x / 2 + r
        let dz = q.z.abs() - size.z / 2 + r
        let edge = if dx > 0 && dz > 0 {
          @math.hypot(dx, dz)
        } else {
          dx.max(dz)
        }
        (edge - r) * t.scale
      },
    })
  }
  if source == "forge/lathe@1.0.0" &&
    bounds.cylinder_height is Some(h) &&
    p.get("bore") == Some(0) &&
    p.get("twist") == Some(0) {
    let rows = profile(p["profile"], "profile")
    guard rows.all(row => row.y == rows[0].y) else { return None }
    let vertex = lathe_vertex(p)
    let ring = Array::makei(@forge.num(p, "sides").to_int(), i => {
      t.apply(vertex(rows[0], i))
    })
    return Some({
      bottom,
      top: bottom + h * t.scale,
      distance: (x, z) => bank_distance(ring, x, z),
    })
  }
  None
}
