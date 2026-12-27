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

///|
test "tree and tile upgrade preserves pins, materials and the old shape at zero" {
  let book = @library.catalog()
  for spec in [("tree", "crownJitter", 0.1), ("tile", "archVariation", 1.0)] {
    let (name, field, max) = spec
    let old = @forge.lookup(book, "forge/" + name + "@1.0.0", "before")
    let next = @forge.lookup(book, "forge/" + name + "@1.1.0", "after")
    guard old.algorithm is Generator(before, original) &&
      next.algorithm is Generator(after, draw) else {
      raise @forge.Invalid(name)
    }
    assert_false(old.fields.contains(field))
    let saved = old.resolve({}, "saved")
    let p = next.resolve(saved, "upgrade")
    let old_box = before(saved)
    let box = after(p)
    assert_eq(box.anchor, old_box.anchor)
    assert_eq(box.radius, old_box.radius)
    assert_eq(box.cylinder_height, old_box.cylinder_height)
    assert_eq(box.size, old_box.size)
    let base = original(saved, 42)
    assert_eq(original(saved, 43).vertices, base.vertices)
    let patch : @forge.Params = Map([])
    patch[field] = 0
    let restored = draw(next.refine(p, patch, "edit", box), 43)
    assert_eq(restored.vertices, base.vertices)
    assert_eq(restored.colors, base.colors)
    assert_eq(restored.faces, base.faces)
    let changed = draw(p, 42)
    assert_eq(draw(p, 42).vertices, changed.vertices)
    assert_true(draw(p, 43).vertices != changed.vertices)
    assert_true(changed.vertices != base.vertices)
    assert_eq(changed.faces, base.faces)
    assert_eq(changed.colors, base.colors)
    for bad in [Json::number(max + 0.001), -0.001, true, "0"] {
      patch[field] = bad
      let rejected = try {
        ignore(next.refine(p, patch, "sample", box))
        false
      } catch {
        @forge.Invalid(msg) => msg.contains("sample." + field)
        err => raise err
      }
      assert_true(rejected)
    }
  }
}

///|
test "tree crown rings never cross or move the trunk and apex" {
  let e = @forge.lookup(@library.catalog(), "forge/tree@1.1.0", "test")
  guard e.algorithm is Generator(_, draw) else { raise @forge.Invalid("tree") }
  for shape in [(0.1, 10.0, 0.0), (50.0, 0.05, 0.95)] {
    let (h, r, taper) = shape
    let p = e.resolve(
      {
        "height": h,
        "radius": r,
        "taper": taper,
        "crownJitter": 0.1,
        "crownColor": [201, 92, 34],
        "trunkColor": [11, 22, 33],
      },
      "tree",
    )
    let fixed = draw(p, 0)
    for seed in 0..<32 {
      let m = draw(p, seed)
      assert_eq(m.colors[0], @forge.vec(11, 22, 33))
      assert_eq(m.colors[25], @forge.vec(201, 92, 34))
      assert_eq(m.vertices[25], @forge.vec(0, h, 0))
      for i, v in m.vertices {
        assert_true(v.x * v.x + v.z * v.z <= r * r + 1.0e-12)
        if i < 9 || i == 25 {
          assert_eq(v, fixed.vertices[i])
        } else {
          let y = if i < 17 { 0.46 } else { 0.75 }
          assert_true((v.y / h - y).abs() <= 0.1 + 1.0e-12)
        }
      }
    }
  }
}

///|
test "tile arch maintains thickness, crest, edges and flat limit" {
  let e = @forge.lookup(@library.catalog(), "forge/tile@1.1.0", "test")
  guard e.algorithm is Generator(_, draw) else { raise @forge.Invalid("tile") }
  for curve in [0.0, 0.3] {
    let p = e.resolve(
      { "curve": curve, "width": 0.01, "thickness": 0.001, "archVariation": 1 },
      "tile",
    )
    for seed in 0..<32 {
      let points = draw(p, seed).vertices
      assert_eq(points[0].y, 0.0)
      assert_eq(points[16].y, curve)
      assert_eq(points[32].y, 0.0)
      for i in 0..<9 {
        let y = points[i * 4].y
        assert_eq(y, points[(8 - i) * 4].y)
        if i < 4 {
          assert_true(y <= points[(i + 1) * 4].y)
        }
        for j in 0..<2 {
          assert_eq(points[i * 4 + j].y, y)
          assert_eq(points[i * 4 + 2 + j].y, y + 0.001)
        }
      }
    }
  }
}
