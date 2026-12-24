///|
test "registry lathe creates solid caps and a through bore" {
  let e = @forge.lookup(@library.catalog(), "forge/lathe@1.0.0", "lathe")
  guard e.algorithm is Generator(describe, make) else {
    raise @forge.Invalid("lathe")
  }
  let p = e.resolve({ "sides": 12 }, "lathe")
  let a = make(p, 0)
  assert_eq(a.vertices.length(), 26)
  assert_eq(a.faces.length(), 48)
  let hollow = e.refine(p, { "bore": 0.8 }, "edit", describe(p))
  let b = make(hollow, 0)
  assert_eq(b.faces.length(), 96)
  for v in b.vertices {
    assert_true(v.x * v.x + v.z * v.z > 0.1)
  }
}

///|
test "profile validation and contradictory lathe settings" {
  let e = @forge.lookup(@library.catalog(), "forge/lathe@1.0.0", "lathe")
  guard e.algorithm is Generator(describe, _) else {
    raise @forge.Invalid("lathe")
  }
  let bad : Array[@forge.Params] = [
    { "profile": [[0, 1, 0], [0.4, 0.5, 0], [0.3, 1, 0], [1, 1, 1]] },
    { "profile": [[0, 0, 0], [1, 1, 0]] },
    { "bore": 0.8, "cut": 0.4 },
    { "bore": 0.8, "twist": 10 },
    { "ribs": 12, "sides": 8, "cut": 0.2 },
  ]
  for input in bad {
    let failed = try {
      ignore(describe(e.resolve(input, "test")))
      false
    } catch {
      @forge.Invalid(_) => true
      err => raise err
    }
    assert_true(failed)
  }
}

///|
test "ring sector accepts radial spokes and rejects sideways collisions" {
  let e = @forge.lookup(@library.catalog(), "forge/ring@1.0.0", "rule")
  guard e.algorithm is Rule(run) else { raise @forge.Invalid("ring") }
  let area : @forge.Area = { width: 3.44, depth: 3.44, }
  let spoke = @forge.footprint(size=@forge.vec(0.045, 0.02, 0.93))
  let p = e.resolve({ "count": 24 }, "test")
  let plan = run(area, spoke, p, 42)
  assert_eq(plan.placements.length(), 24)
  assert_eq(plan.placements[12].key, "slot12")
  p["turn"] = 90
  let failed = try {
    ignore(run(area, spoke, p, 42))
    false
  } catch {
    @forge.Invalid(_) => true
    err => raise err
  }
  assert_true(failed)
}
