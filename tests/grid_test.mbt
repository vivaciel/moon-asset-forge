///|
test "automatic world cuts use resolved slot bounds and never resample or draw" {
  let book = @project.catalog()
  let mut calls = 0
  let mut draws = 0
  @forge.register(book, {
    ..center(),
    id: "example/grid@1",
    algorithm: Rule((_, _, _, _) => {
      calls += 1
      {
        placements: [
          { key: "a", pose: @forge.at(5, 0, 5), },
          { key: "b", pose: @forge.at(7, 0, 2), },
        ],
        warnings: [],
      }
    }),
  })
  @forge.register(
    book,
    component("example/probe@1", (c, _) => {
      let size = @forge.vec(0.5, 1, 0.5)
      c.part(@forge.footprint(size~), draw=() => {
        draws += 1
        @library.box(size, @forge.vec(1, 1, 1))
      })
    }),
  )
  let project = @recipe.Project::new()
  let plan = project.world_plan(
    {
      "format": 1,
      "seed": 32,
      "zones": { "width": 10, "depth": 10, "columns": 2, "rows": 2 },
      "assets": [{ "id": "probe", "source": "example/probe@1" }],
      "scene": [
        {
          "id": "base",
          "asset": "probe",
          "width": 10,
          "depth": 10,
          "rule": "example/grid@1",
          "reserve": [2, 2, 2],
        },
        {
          "id": "detail",
          "asset": "probe",
          "follow": "base",
          "position": [0.6, 0, 0],
        },
      ],
    },
    book,
  )
  assert_eq(calls, 1)
  assert_eq(plan.positions, 2)
  assert_eq(plan.instances, 4)
  let world = @recipe.World::new(plan.world)
  assert_eq(world.zone("r1c1").frame.position.x, 4.0)
  assert_eq(world.zone("r1c1").frame.position.z, 4.0)
  assert_eq(world.zone("r0c1").frame.position.x, 5.0)
  let mut loads = 0
  let r = project.locate_world(
    world,
    book,
    { "near": [5.6, 5, 0], "batch": "detail" },
    file => {
      loads += 1
      plan.recipes[file]
    },
  )
  guard r is Object(m) else { fail("expected report") }
  assert_true(m["zone"] == "r1c1" && m["total"] == 1 && m["scannedZones"] == 1)
  assert_eq(loads, 1)
  assert_eq(calls, 1)
  assert_eq(draws, 0)
}

///|
test "near checks rotated scaled zone bounds before reading templates" {
  let world = @recipe.World::new({
    "format": 1,
    "seed": 7,
    "zones": [
      {
        "id": "west",
        "recipe": "west.json",
        "width": 5,
        "depth": 2,
        "position": [-12, 3, 0],
        "yaw": 90,
        "scale": 2,
      },
      { "id": "east", "recipe": "omitted.json", "width": 5, "depth": 2 },
    ],
  })
  let source : Json = {
    "format": 1,
    "seed": 2,
    "assets": [
      { "id": "stub", "external": "other/tree", "version": "2", "radius": 0.1 },
    ],
    "scene": [{ "id": "oak", "asset": "stub", "position": [2, 0, 1] }],
  }
  let project = @recipe.Project::new()
  let book = @project.catalog()
  fn query(q : Json) -> Json raise {
    project.locate_world(world, book, q, path => {
      if path != "west.json" {
        raise @forge.Invalid("unrelated template loaded")
      }
      source
    })
  }
  guard query({ "near": [-10, -4, 0] }) is Object(m) else {
    fail("missing report")
  }
  assert_true(m["zone"] == "west" && m["total"] == 1)
  assert_true(m["hits"] is Array([Object(hit)]) && hit["scale"] == 2)
  guard query({ "near": [-12, -9, 0.1] }) is Object(n) else {
    fail("missing report")
  }
  assert_true(n["total"] == 0 && n["scannedZones"] == 1)
  guard query({ "near": [990, 990, 1] }) is Object(o) else {
    fail("missing report")
  }
  assert_true(o["scannedZones"] == 0)
  fails_with(() => ignore(query({ "near": [0, 0, -1] })), "near.radius")
  fails_with(() => ignore(query({ "near": [0, 0] })), "expected [x, z, radius]")
}

///|
test "field uses the supplied reservation and leaves masked bands empty for rotated boxes" {
  let rule = @forge.lookup(@project.catalog(), "forge/field@1", "field")
  let unit = @forge.footprint(size=@forge.vec(3, 1, 4))
  let area : @forge.Space = Rect({ width: 30, depth: 20, })
  fn sample(p : @forge.Params) -> @forge.Plan raise {
    rule.plan(area, unit, p, 17, "plot")
  }
  let plan = sample({
    "rows": 2,
    "columns": 3,
    "grid": [[255, 0, 255]],
    "density": 1,
    "jitter": 1.25,
    "maxScale": 1.5,
  })
  assert_eq(plan.placements.length(), 4)
  for item in plan.placements {
    let t = item.pose
    let r = 2.5 * t.scale
    assert_true(t.position.x >= r && t.position.x <= 30 - r)
    assert_true(t.position.z >= r && t.position.z <= 20 - r)
    assert_true(t.position.x + r <= 10 || t.position.x - r >= 20)
  }
  assert_eq(sample({ "density": 0 }).placements.length(), 0)
  fails_with(
    () => {
      ignore(
        sample({ "rows": 2, "columns": 3, "jitter": 1.26, "maxScale": 1.5 }),
      )
    },
    "cell width",
  )
}

///|
test "hand authored rule can become editable slots without a second draw or a new seed" {
  let book = @project.catalog()
  let mut calls = 0
  @forge.register(book, {
    ..center(),
    id: "example/stagger@1",
    algorithm: Rule((_, _, _, seed) => {
      calls += 1
      let x = 2.0 + @forge.sample(seed, "a")
      { placements: [{ key: "a", pose: @forge.at(x, 0, 1), }], warnings: [], }
    }),
  })
  let source : Json = {
    "format": 1,
    "seed": 17,
    "assets": [{ "id": "tree", "source": "forge/tree@1.0.0" }],
    "spaces": [
      {
        "id": "strip",
        "position": [3, 0, 2],
        "width": 6,
        "depth": 4,
        "yaw": 90,
        "scale": 2,
      },
    ],
    "scene": [
      {
        "id": "line",
        "asset": "tree",
        "rule": "example/stagger@1",
        "space": "strip",
        "seed": 22,
      },
    ],
    "edits": [{ "id": "line/a", "asset": "tree", "params": { "height": 3.4 } }],
  }
  let project = @recipe.Project::new()
  let editable = project.materialize_slots(source, "line", book)
  assert_eq(calls, 1)
  let after = @recipe.build(editable, book).layout()
  assert_eq(calls, 1)
  assert_eq(@recipe.build(source, book).layout(), after)
  assert_eq(calls, 2)
}
