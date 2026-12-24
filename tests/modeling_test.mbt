///|
test "mesh helpers transform copies, reject invalid input before appending" {
  let m = @library.box(@forge.vec(1, 2, 3), @forge.vec(1, 2, 3))
  let before = m.vertices[0]
  let n = m.map_vertices((v, _) => (v.times(2), @forge.vec(9, 8, 7)))
  assert_eq(m.vertices[0], before)
  assert_eq(n.vertices[0], before.times(2))
  m.append(m, pose=@forge.at(0, 2, 0))
  assert_eq(m.vertices.length(), 16)
  assert_eq(m.faces[12], (8, 9, 10))
  n.faces.push((0, 1, 100))
  let bad = try {
    m.append(n)
    false
  } catch {
    @forge.Invalid(_) => true
    e => raise e
  }
  assert_true(bad)
  assert_eq(m.vertices.length(), 16)
  let column = @library.revolve(
    [@forge.vec(0, 1, 0), @forge.vec(1, 1, 1)],
    radius=0.4,
    height=2,
    color=@forge.vec(60, 40, 20),
  )
  assert_eq(column.vertices.length(), 66)
}

///|
test "polyline uses outgoing tangent and local negative Z" {
  let path = @forge.Polyline::new([
    @forge.vec(0, 0, 0),
    @forge.vec(0, 0, 1),
    @forge.vec(3, 4, 1),
  ])
  assert_eq(path.length(), 6)
  for d in [0.0, 1.0, 6.0] {
    let s = path.sample(d)
    let p = s.pose.apply(@forge.vec(0, 0, -1))
    let delta = p.plus(s.position.plus(s.tangent).times(-1))
    assert_true(delta.x.abs() + delta.y.abs() + delta.z.abs() < 1.0e-9)
  }
  assert_true((path.sample(1).tangent.x - 0.6).abs() < 1.0e-9)
  let failed = try {
    ignore(path.sample(7))
    false
  } catch {
    @forge.Invalid(_) => true
    e => raise e
  }
  assert_true(failed)
}
