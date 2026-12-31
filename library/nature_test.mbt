///|
test "foliage, grass and boulders: seeded shape, stable footprint and independent finish" {
  let book = @library.catalog()
  for
    (id, paint) in [
      ("forge/tree@1.2.0", "crownColor"),
      ("forge/tree@1.3.0", "crownColor"),
      ("forge/tree@1.4.0", "trunkColor"),
      ("forge/tree@1.5.0", "crownColor"),
      ("forge/grass@1.1.0", "color"),
      ("forge/rock@1", "color"),
    ] {
    let e = @forge.lookup(book, id, "nature")
    guard e.algorithm is Generator(measure, draw) else {
      raise @forge.Invalid(id)
    }
    let p = e.resolve({}, "nature")
    let box = measure(p)
    let base = draw(p, 27)
    assert_eq(base.vertices, draw(p, 27).vertices)
    assert_true(base.vertices != draw(p, 28).vertices)
    let patch : @forge.Params = Map([])
    patch[paint] = [121, 54, 170]
    let after = draw(e.refine(p, patch, "paint", box), 27)
    assert_eq(after.vertices, base.vertices)
    assert_eq(after.faces, base.faces)
    assert_true(after.colors != base.colors)
    let light = e.refine(p, { "detail": 0 }, "far", box)
    let fine = e.refine(p, { "detail": 1 }, "near", box)
    assert_true(draw(light, 27).faces.length() < base.faces.length())
    assert_true(draw(fine, 27).faces.length() > base.faces.length())
    for cfg in [p, light, fine] {
      let footprint = measure(cfg)
      assert_eq(footprint.anchor, box.anchor)
      assert_eq(footprint.radius, box.radius)
      assert_eq(footprint.size, box.size)
      for seed in 1..<5 {
        let mesh = draw(cfg, seed)
        let mut valid = true
        for v in mesh.vertices {
          if v.y < -0.000001 {
            valid = false
          }
          if box.radius is Some(r) && v.x * v.x + v.z * v.z > r * r + 0.000001 {
            valid = false
          }
          if box.size is Some(b) &&
            (
              2.0 * v.x.abs() > b.x + 0.000001 ||
              2.0 * v.z.abs() > b.z + 0.000001 ||
              v.y > b.y + 0.000001
            ) {
            valid = false
          }
          if box.cylinder_height is Some(h) && v.y > h + 0.000001 {
            valid = false
          }
        }
        assert_true(valid)
        for (i, j, k) in mesh.faces {
          let a = mesh.vertices[j].plus(mesh.vertices[i].times(-1))
          let b = mesh.vertices[k].plus(mesh.vertices[i].times(-1))
          if a.x * b.y == a.y * b.x &&
            a.y * b.z == a.z * b.y &&
            a.x * b.z == a.z * b.x {
            valid = false
          }
        }
        assert_true(valid)
      }
    }
    let rejected = try {
      ignore(e.resolve({ "detail": 1.001 }, "nature"))
      false
    } catch {
      @forge.Invalid(msg) => msg.contains("nature.detail")
      err => raise err
    }
    assert_true(rejected)
  }
}

///|
test "canopy upgrade keeps the planting contract and trims the close mesh" {
  let book = @library.catalog()
  let old = @forge.lookup(book, "forge/tree@1.2.0", "tree")
  let next = @forge.lookup(book, "forge/tree@1.4.0", "tree")
  guard old.algorithm is Generator(before, legacy) else {
    raise @forge.Invalid("old tree")
  }
  guard next.algorithm is Generator(after, layered) else {
    raise @forge.Invalid("new tree")
  }
  let params : @forge.Params = {
    "height": 5,
    "radius": 3.05,
    "taper": 0.23,
    "detail": 0.94,
  }
  let a = old.resolve(params, "old")
  let b = next.resolve(params, "new")
  assert_eq(before(a).anchor, after(b).anchor)
  assert_eq(before(a).radius, after(b).radius)
  assert_eq(before(a).cylinder_height, after(b).cylinder_height)
  for seed in [27, 811, 5221] {
    assert_true(
      layered(b, seed).faces.length() < legacy(a, seed).faces.length(),
    )
  }
}

///|
test "single tuft, reusable low-detail patches and bare rock" {
  let book = @library.catalog()
  let grass = @forge.lookup(book, "forge/grass@1.1.0", "grass")
  guard grass.algorithm is Generator(_, draw) else {
    raise @forge.Invalid("grass")
  }
  let one = grass.resolve({ "spread": 0, "lean": 0, "detail": 0 }, "one")
  let patch = grass.resolve({ "detail": 0 }, "patch")
  assert_true(draw(one, 1).vertices.length() < draw(patch, 1).vertices.length())
  assert_eq(draw(patch, 1).vertices, draw(patch, 17).vertices)
  let rock = @forge.lookup(book, "forge/rock@1", "rock")
  guard rock.algorithm is Generator(_, stone) else {
    raise @forge.Invalid("rock")
  }
  let a = stone(rock.resolve({ "moss": 0 }, "bare"), 1)
  let b = stone(rock.resolve({ "moss": 1 }, "green"), 1)
  let c = stone(
    rock.resolve({ "moss": 0, "mossColor": [80, 25, 70] }, "bare"),
    1,
  )
  assert_eq(a.vertices, b.vertices)
  assert_eq(a.colors, c.colors)
  assert_true(a.colors != b.colors)
}

///|
/// The meadow oak previously read as a pole when viewed along its fork.
/// Use disjoint colors to measure wood alone, below the main leaf mass.
test "wide oak has lateral support all the way around the stem" {
  let e = @forge.lookup(@library.catalog(), "forge/tree@1.5.0", "oak")
  guard e.algorithm is Generator(_, draw) else { raise @forge.Invalid("oak") }
  let p = e.resolve(
    {
      "height": 5,
      "radius": 3.05,
      "taper": 0.23,
      "trunkColor": [140, 0, 0],
      "crownColor": [0, 120, 0],
    },
    "oak",
  )
  let details : Array[Json] = [0.0, 0.94]
  for detail in details {
    let params = p.copy()
    params["detail"] = detail
    let mesh = draw(params, 302544302)
    // Opposite views have the same span.
    for j in 0..<12 {
      let a = j.to_double() * 3.141592653589793 / 12
      let dx = @math.cos(a)
      let dz = @math.sin(a)
      let mut lo = 10.0
      let mut hi = -10.0
      for i, v in mesh.vertices {
        if mesh.colors[i].x > 0 && v.y > 0.94 && v.y < 2.25 {
          let u = dx * v.x + dz * v.z
          lo = lo.min(u)
          hi = hi.max(u)
        }
      }
      assert_true(hi - lo > 1.0)
    }
  }
}

///|
test "pin shape across placements without changing an unpinned recipe" {
  let book = @library.catalog()
  for id in ["forge/tree@1.5.0", "forge/grass@1.1.0", "forge/rock@1"] {
    let e = @forge.lookup(book, id, "natural")
    guard e.algorithm is Generator(measure, draw) else { fail(id) }
    let cfg = e.resolve({}, "natural")
    assert_false(cfg.contains("shapeSeed"))
    for seed in [0, 31894, 2147483647] {
      let copy = e.refine(
        cfg,
        { "shapeSeed": Json::number(seed.to_double()) },
        "copy",
        measure(cfg),
      )
      let src = draw(cfg, seed)
      let dest = draw(copy, 49)
      assert_eq(src.vertices, dest.vertices)
      assert_eq(src.colors, dest.colors)
      assert_eq(src.faces, dest.faces)
    }
    for invalid in ([Json::null(), -1, 2.2, 2147483648] : Array[Json]) {
      let rejected = try {
        ignore(e.resolve({ "shapeSeed": invalid }, "test"))
        false
      } catch {
        @forge.Invalid(msg) => msg.contains("test.shapeSeed")
        err => raise err
      }
      assert_true(rejected)
    }
  }
}
