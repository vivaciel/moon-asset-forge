///|
test "surface sampling follows rendered triangle diagonal and height origin" {
  let book = @project.catalog()
  let project = @recipe.Project::new()
  let source : Json = {
    "format": 1,
    "seed": 19,
    "zones": {
      "width": 10,
      "depth": 10,
      "rows": 1,
      "columns": 1,
      "position": [-5, 3, -5],
    },
    "land": { "terrain": [[0, 0], [0, 10]], "absolute": ["air"] },
    "assets": [{ "id": "tree", "source": "forge/tree@1.0.0" }],
    "scene": [
      {
        "id": "trees",
        "asset": "tree",
        "slots": [{ "key": "a", "position": [2, 0.5, -2] }],
      },
      {
        "id": "air",
        "asset": "tree",
        "slots": [{ "key": "b", "position": [-3, 17, 2] }],
      },
    ],
  }
  let sample = project.query_land(source, { "point": [2, -2] }, book)
  guard sample is Object(probe) else { fail("missing point") }
  assert_eq(probe["height"], 6)
  assert_eq(probe["grade"], 1)
  let ask = project.query_space(
    source,
    { "size": [1, 1], "points": [[2, -2], [1, 3]] },
    book,
  )
  guard ask is Object(data) &&
    data["results"] is Array([Object(busy), Object(free)]) else {
    fail("expected two answers")
  }
  assert_eq(busy["blockedBy"], "trees/a")
  assert_eq(free["slotPosition"], [1, 0, 3])
  guard project.preflight(source, book) is Object(report) else {
    fail("missing review")
  }
  assert_eq(report["placed"], 2)
  assert_eq(report["ok"], true)
  let result = project.world_plan(source, book)
  assert_eq(result.instances, 3)
  guard result.slots[0] is Object(tree) &&
    tree["world"] is Object(t) &&
    result.slots[1] is Object(air) &&
    air["world"] is Object(a) else {
    fail("missing poses")
  }
  assert_eq(t["position"], [2, 6.5, -2])
  assert_eq(a["position"], [-3, 17, 2])
  let expanded = project.expand_land(source, book)
  let replay = project.world_plan(expanded, book)
  assert_eq(result.slots, replay.slots)
  assert_eq(result.recipes, replay.recipes)
  let scene = @recipe.build(result.recipes["zones/r0c0.json"], book)
  assert_true(scene.mesh().faces.length() > 2)
}

///|
test "custom road avoids steep cells or fails without a legal detour" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  let source : Json = {
    "format": 1,
    "seed": 0,
    "assets": [],
    "scene": [],
    "zones": { "width": 5, "depth": 3, "columns": 1, "rows": 1 },
    "land": {
      "terrain": [
        [0, 0, 2, 0, 0, 0],
        [0, 0, 2, 0, 0, 0],
        [0, 0, 0, 0, 0, 0],
        [0, 0, 0, 0, 0, 0],
      ],
      "maxGrade": 0.5,
      "roads": [{ "id": "pass", "points": [[0.5, 0.5], [4.5, 0.5]] }],
    },
  }
  guard project.expand_land(source, book) is Object(expanded) &&
    expanded["land"] is Object(area) &&
    area["roads"] is Array([Object(route)]) &&
    route["points"] is Array(points) else {
    fail("no computed road")
  }
  assert_true(points.contains([1.5, 2.5]))
  assert_false(points.contains([1.5, 0.5]))
  guard source is Object(doc) && doc["land"] is Object(land) else {
    fail("missing source")
  }
  land["blocks"] = [[1, 2, 2, 3]]
  fails_with(() => ignore(project.world_plan(source, book)), "no route")
}

///|
test "custom rule is sampled once with terrain, and geometry stays deferred" {
  let book = @project.catalog()
  let mut calls = 0
  let mut draws = 0
  @forge.register(book, {
    ..center(),
    id: "example/track@1",
    algorithm: Rule((_, _, _, _) => {
      calls += 1
      {
        placements: [
          { key: "a", pose: @forge.at(3, 0, 3), },
          { key: "b", pose: @forge.at(7, 0, 7), },
        ],
        warnings: [],
      }
    }),
  })
  @forge.register(
    book,
    component("example/landprobe@1", (c, _) => {
      let size = @forge.vec(1, 1, 1)
      c.part(@forge.footprint(size~), draw=() => {
        draws += 1
        @library.box(size, @forge.vec(0, 0, 0))
      })
    }),
  )
  let source : Json = {
    "format": 1,
    "seed": 1,
    "zones": { "width": 10, "depth": 10, "rows": 1, "columns": 2 },
    "assets": [{ "id": "p", "source": "example/landprobe@1" }],
    "land": { "blocks": [[6, 6, 8, 8]] },
    "scene": [
      {
        "id": "rack",
        "rule": "example/track@1",
        "asset": "p",
        "width": 10,
        "depth": 10,
        "reserve": [2, 2, 2],
      },
      { "id": "layer", "asset": "p", "follow": "rack", "position": [0, 1, 0] },
    ],
  }
  let project = @recipe.Project::new()
  let result = project.world_plan(source, book)
  assert_eq(calls, 1)
  assert_eq(draws, 0)
  assert_eq(result.slots.length(), 4)
  guard result.land is Some(Object(m)) else { fail("expected report") }
  assert_eq(m["skipped"], [{ "id": "rack/b", "blockedBy": "block/0" }])
  guard project.land_candidates(source, book) is Object(info) &&
    info["candidates"] is Array([Object(first), _]) else {
    fail("expected candidates")
  }
  assert_eq(first["bounds"], [2, 2, 4, 4])
  assert_eq(draws, 0)
}
