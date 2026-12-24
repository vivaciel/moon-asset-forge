///|
fn model(id : String, p : @forge.Params) -> @forge.Mesh raise {
  let entry = @forge.lookup(
    @library.catalog(),
    "forge/" + id + "@1.0.0",
    "test",
  )
  guard entry.algorithm is Generator(_, make) else { raise @forge.Invalid(id) }
  make(entry.resolve(p, "test"), 123)
}

///|
test "tile arc and thickness" {
  let m = model("tile", { "curve": 0.08, "thickness": 0.02 })
  assert_eq(m.vertices.length(), 36)
  assert_eq(m.faces.length(), 68)
  assert_true((m.vertices[18].y - 0.1).abs() < 1.0e-9)
}

///|
test "tree part colors are independent" {
  let m = model("tree", { "crownColor": [255, 0, 0], "height": 3 })
  assert_eq(m.vertices[25].y, 3.0)
  assert_eq(m.colors[25], @forge.vec(255, 0, 0))
  assert_eq(m.colors[0], @forge.vec(104, 69, 40))
}

///|
test "lean controls tip offset" {
  let m = model("grass", { "lean": 0 })
  assert_eq(m.vertices[2].x, 0.0)
  assert_true(model("grass", { "lean": 1 }).vertices[2].x > 0)
}

///|
test "invalid model arguments" {
  for
    pair in [
      ("grass", "length"),
      ("tile", "curve"),
      ("tree", "height"),
      ("brick", "width"),
    ] {
    let (id, key) = pair
    let args : @forge.Params = Map([])
    args[key] = -1
    let rejected = try {
      ignore(model(id, args))
      false
    } catch {
      @forge.Invalid(msg) => msg.contains("test." + key)
      err => raise err
    }
    assert_true(rejected)
  }
}
