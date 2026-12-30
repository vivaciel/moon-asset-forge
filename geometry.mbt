///|
#derive(Eq, Debug)
pub(all) struct Vec {
  x : Double
  y : Double
  z : Double
}

///|
pub fn vec(x : Double, y : Double, z : Double) -> Vec {
  { x, y, z, }
}

///|
pub fn Vec::to_json(self : Vec) -> Json {
  [self.x, self.y, self.z]
}

///|
pub fn Vec::plus(self : Vec, b : Vec) -> Vec {
  vec(self.x + b.x, self.y + b.y, self.z + b.z)
}

///|
pub fn Vec::times(self : Vec, s : Double) -> Vec {
  vec(self.x * s, self.y * s, self.z * s)
}

///|
fn cross(a : Vec, b : Vec) -> Vec {
  vec(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}

///|
#derive(Eq, Debug)
pub(all) struct Transform {
  position : Vec
  axis : Vec
  w : Double
  scale : Double
}

///|
/// Local roll about Z, then pitch about X, then yaw about Y, in degrees.
pub fn transform(
  position : Vec,
  yaw~ : Double = 0.0,
  pitch~ : Double = 0.0,
  roll~ : Double = 0.0,
  scale~ : Double = 1.0,
) -> Transform {
  let y = yaw * 3.141592653589793 / 360.0
  let x = pitch * 3.141592653589793 / 360.0
  let sy = @math.sin(y)
  let cy = @math.cos(y)
  let sx = @math.sin(x)
  let cx = @math.cos(x)
  let base : Transform = {
    position,
    axis: vec(cy * sx, sy * cx, -sy * sx),
    w: cy * cx,
    scale,
  }
  if roll == 0 {
    return base
  }
  let z = roll * 3.141592653589793 / 360.0
  base.compose({
    position: vec(0, 0, 0),
    axis: vec(0, 0, @math.sin(z)),
    w: @math.cos(z),
    scale: 1,
  })
}

///|
pub fn Transform::apply(self : Transform, v : Vec) -> Vec {
  let p = v.times(self.scale)
  let t = cross(self.axis, p).times(2.0)
  p.plus(t.times(self.w)).plus(cross(self.axis, t)).plus(self.position)
}

///|
pub(all) struct Mesh {
  vertices : Array[Vec]
  colors : Array[Vec]
  faces : Array[(Int32, Int32, Int32)]
}

///|
pub fn Mesh::new() -> Mesh {
  { vertices: [], colors: [], faces: [], }
}

///|
pub fn Mesh::vertex(self : Mesh, point : Vec, color : Vec) -> Unit {
  self.vertices.push(point)
  self.colors.push(color)
}

///|
pub fn Mesh::quad(
  self : Mesh,
  a : Int32,
  b : Int32,
  c : Int32,
  d : Int32,
) -> Unit {
  self.faces.push((a, b, c))
  self.faces.push((a, c, d))
}

///|
pub fn Transform::compose(self : Transform, child : Transform) -> Transform {
  let a = self.axis
  let b = child.axis
  {
    position: self.apply(child.position),
    axis: a.times(child.w).plus(b.times(self.w)).plus(cross(a, b)),
    w: self.w * child.w - (a.x * b.x + a.y * b.y + a.z * b.z),
    scale: self.scale * child.scale,
  }
}
