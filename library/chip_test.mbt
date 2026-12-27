///|
test "brick 1.2: probability gates a stable cut independently of shade" {
  let book = @library.catalog()
  let old = @forge.lookup(book, "forge/brick@1.1.0", "test")
  let entry = @forge.lookup(book, "forge/brick@1.2.0", "test")
  guard old.algorithm is Generator(_, before) else { fail("old brick") }
  guard entry.algorithm is Generator(describe, make) else { fail("new brick") }
  let style : @forge.Params = {
    "color": [247, 125, 23],
    "variation": 42,
    "highlight": 17,
  }
  let old_p = old.resolve(style, "test")
  let chipped = entry.resolve(style, "test")
  let size = describe(chipped)
  assert_eq(@forge.num(chipped, "chipProbability"), 1.0)
  let intact = entry.refine(chipped, { "chipProbability": 0 }, "edit", size)
  let half = entry.refine(chipped, { "chipProbability": 0.5 }, "edit", size)
  let mut hits = 0
  for seed in 0..<128 {
    let base = before(old_p, seed)
    let whole = make(intact, seed)
    assert_eq(whole.vertices, base.vertices)
    assert_eq(whole.colors, base.colors)
    assert_eq(whole.faces, base.faces)
    let cut = make(chipped, seed)
    assert_eq(cut.vertices.length(), 10)
    assert_eq(cut.colors[0], base.colors[0])
    assert_eq(cut.colors[8], base.colors[4])
    let trial = make(half, seed)
    let expected = if @forge.sample(seed, "chip.hit") < 0.5 {
      hits += 1
      cut
    } else {
      whole
    }
    assert_eq(trial.vertices, expected.vertices)
    assert_eq(trial.faces, expected.faces)
    assert_eq(trial.colors, expected.colors)
  }
  assert_true(hits > 0 && hits < 128)
  let plain = entry.resolve({ "chipProbability": 1 }, "test")
  assert_eq(make(plain, 42).vertices, make(chipped, 42).vertices)
  assert_true(make(plain, 43).vertices != make(plain, 42).vertices)
}

///|
test "brick 1.2: closed outward cut, intact footprint at size extremes" {
  let entry = @forge.lookup(@library.catalog(), "forge/brick@1.2.0", "test")
  guard entry.algorithm is Generator(describe, make) else { fail("brick") }
  let corners : Map[Int32, Bool] = Map([])
  for
    size in [
      @forge.vec(0.24, 0.06, 0.12),
      @forge.vec(0.001, 0.001, 0.001),
      @forge.vec(100, 0.001, 100),
      @forge.vec(0.001, 100, 0.001),
    ] {
    let p = entry.resolve(
      { "width": size.x, "height": size.y, "depth": size.z },
      "test",
    )
    assert_eq(describe(p).size, Some(size))
    assert_eq(describe(p).anchor, @forge.vec(0, 0, 0))
    for seed in 0..<32 {
      let mesh = make(p, seed)
      assert_eq(mesh.vertices.length(), 10)
      assert_eq(mesh.colors.length(), 10)
      assert_eq(mesh.faces.length(), 16)
      let mut remaining = 0
      for i, v in mesh.vertices {
        assert_true(v.x.abs() <= size.x / 2 && v.z.abs() <= size.z / 2)
        assert_true(v.y >= 0 && v.y <= size.y)
        assert_true((mesh.colors[i].x - (97 + 8 * v.y / size.y)).abs() < 1.0e-9)
        if i < 4 {
          assert_eq(v.y, 0.0)
          assert_eq(v.x.abs(), size.x / 2)
          assert_eq(v.z.abs(), size.z / 2)
          if mesh.vertices.contains(@forge.vec(v.x, size.y, v.z)) {
            remaining += 1
          } else {
            corners[i] = true
          }
        }
      }
      assert_eq(remaining, 3)
      // 每条边恰有两个反向使用。相对内点的有向体积同时核验绕序与退化面。
      let edges : Map[(Int32, Int32), Bool] = Map([])
      let mut volume = 0.0
      for (i, j, k) in mesh.faces {
        for edge in [(i, j), (j, k), (k, i)] {
          assert_false(edges.contains(edge))
          edges[edge] = true
        }
        let a = mesh.vertices[i]
        let u = mesh.vertices[j].plus(a.times(-1))
        let v = mesh.vertices[k].plus(a.times(-1))
        let six = a.x * (u.y * v.z - u.z * v.y) +
          (a.y - size.y / 2) * (u.z * v.x - u.x * v.z) +
          a.z * (u.x * v.y - u.y * v.x)
        assert_true(six > 0)
        volume += six / 6
      }
      for edge, _ in edges {
        assert_true(edges.contains((edge.1, edge.0)))
      }
      let ratio = volume / (size.x * size.y * size.z)
      assert_true(ratio > 0.98 && ratio < 0.999)
    }
  }
  assert_eq(corners.length(), 4)
}

///|
test "brick chipProbability: validate edits and keep old schemas closed" {
  let book = @library.catalog()
  for version in ["1.0.0", "1.1.0", "1.2.0"] {
    let e = @forge.lookup(book, "forge/brick@" + version, "test")
    let bad : Array[Json] = if version == "1.2.0" {
      [-0.01, 1.01, "0.5", true, null]
    } else {
      [0.5]
    }
    for value in bad {
      let rejected = try {
        ignore(
          e.resolve({ "chipProbability": value }, "edit", override_only=true),
        )
        false
      } catch {
        @forge.Invalid(msg) => msg.contains("edit.chipProbability")
        err => raise err
      }
      assert_true(rejected)
    }
  }
}
