///|
/// Identity orientation, unit scale, optional translation.
pub fn at(x : Double, y : Double, z : Double) -> Transform {
  transform(vec(x, y, z))
}

///|
pub fn Transform::inverse(self : Transform) -> Transform raise {
  self.validate("inverse")
  let r : Transform = {
    position: vec(0, 0, 0),
    axis: self.axis.times(-1),
    w: self.w,
    scale: 1.0 / self.scale,
  }
  { ..r, position: r.apply(self.position.times(-1)), }
}

///|
pub fn Transform::validate(self : Transform, path : String) -> Unit raise {
  let q = self.axis
  let d = q.x * q.x + q.y * q.y + q.z * q.z + self.w * self.w
  if !d.is_finite() ||
    (d - 1).abs() > 1.0e-8 ||
    !self.scale.is_finite() ||
    self.scale <= 0 ||
    !self.position.finite() {
    raise Invalid(
      path + ": expected finite TRS, unit quaternion and positive scale",
    )
  }
}

///|
pub fn Vec::finite(self : Vec) -> Bool {
  self.x.is_finite() && self.y.is_finite() && self.z.is_finite()
}

///|
/// Append a transformed copy, rebasing triangle indices. Validate before
/// touching the destination, including when both meshes alias each other.
pub fn Mesh::append(
  self : Mesh,
  other : Mesh,
  pose~ : Transform = at(0, 0, 0),
) -> Unit raise {
  let start = self.vertices.length()
  let n = other.vertices.length()
  let count = other.faces.length()
  pose.validate("mesh pose")
  if n != other.colors.length() ||
    start + n > 500000 ||
    self.faces.length() + count > 1000000 {
    raise Invalid("mesh: invalid colors or budget exceeded")
  }
  for f in other.faces {
    let (a, b, c) = f
    if a < 0 || b < 0 || c < 0 || a >= n || b >= n || c >= n {
      raise Invalid("mesh: invalid index")
    }
  }
  for i in 0..<n {
    if !pose.apply(other.vertices[i]).finite() || !other.colors[i].finite() {
      raise Invalid("mesh: nonfinite vertex or color")
    }
  }
  for i in 0..<n {
    self.vertex(pose.apply(other.vertices[i]), other.colors[i])
  }
  for i in 0..<count {
    let (a, b, c) = other.faces[i]
    self.faces.push((a + start, b + start, c + start))
  }
}

///|
pub fn Mesh::transformed(self : Mesh, pose : Transform) -> Mesh raise {
  let result = Mesh::new()
  result.append(self, pose~)
  result
}

///|
/// Return an independent mesh. The callback receives local position and RGB.
pub fn Mesh::map_vertices(
  self : Mesh,
  edit : (Vec, Vec) -> (Vec, Vec) raise?,
) -> Mesh raise {
  let result = self.transformed(at(0, 0, 0))
  for i, p in self.vertices {
    let (v, c) = edit(p, self.colors[i])
    if !v.finite() || !c.finite() {
      raise Invalid("nonfinite vertex edit")
    }
    result.vertices[i] = v
    result.colors[i] = c
  }
  result
}

///|
/// A piecewise linear path parameterized by distance, in metres.
struct Polyline {
  points : Array[Vec]
  distances : Array[Double]
  corridor : (Double, Double)
}

///|
/// Horizontal half width of the reserved strip and requested gap in metres.
pub fn Polyline::clearance(self : Polyline) -> (Double, Double) {
  self.corridor
}

///|
pub fn Polyline::with_clearance(
  self : Polyline,
  half_width : Double,
  gap : Double,
) -> Polyline raise {
  guard half_width.is_finite() && gap.is_finite() && half_width >= 0 && gap >= 0 else {
    raise Invalid("path: expected finite nonnegative width and gap")
  }
  { ..self, corridor: (half_width, gap), }
}

///|
pub fn Polyline::new(points : Array[Vec]) -> Polyline raise {
  if points.length() < 2 || points.length() > 20001 {
    raise Invalid("polyline: expected 2..20001 points")
  }
  let distances = [0.0]
  for i in 1..<points.length() {
    let d = points[i].plus(points[i - 1].times(-1))
    let step = @math.hypot(@math.hypot(d.x, d.y), d.z)
    let total = distances[i - 1] + step
    if !total.is_finite() || total <= distances[i - 1] || step < 1.0e-9 {
      raise Invalid("polyline[\{i}]: invalid segment")
    }
    distances.push(total)
  }
  { points: points.copy(), distances, corridor: (0, 0), }
}

///|
pub fn Polyline::length(self : Polyline) -> Double {
  self.distances[self.distances.length() - 1]
}

///|
pub(all) struct PathSample {
  position : Vec
  tangent : Vec
  pose : Transform
}

///|
/// Use the outgoing segment at interior knots. Local -Z follows the path.
pub fn Polyline::sample(self : Polyline, distance : Double) -> PathSample raise {
  if !distance.is_finite() || distance < 0 || distance > self.length() {
    raise Invalid("polyline: distance outside path")
  }
  let mut lo = 0
  let mut hi = self.points.length() - 1
  while hi - lo > 1 {
    let mid = (hi + lo) / 2
    if self.distances[mid] <= distance {
      lo = mid
    } else {
      hi = mid
    }
  }
  let a = self.points[lo]
  let d = self.points[hi].plus(a.times(-1))
  let t = d.times(1.0 / (self.distances[hi] - self.distances[lo]))
  let position = if distance == self.length() {
    self.points[hi]
  } else {
    a.plus(t.times(distance - self.distances[lo]))
  }
  let horizontal = @math.hypot(t.x, t.z)
  let degrees = 180.0 / 3.141592653589793
  let yaw = if horizontal == 0 {
    0.0
  } else {
    @math.atan2(-t.x, -t.z) * degrees
  }
  {
    position,
    tangent: t,
    pose: transform(
      position,
      yaw~,
      pitch=@math.atan2(t.y, horizontal) * degrees,
    ),
  }
}
