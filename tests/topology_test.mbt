///|
test "snapshot binds shared edges to actual quarter turns and rejects overlap" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  fn plan(x : Double) -> Json {
    {
      "format": 1,
      "seed": 5,
      "zones": [
        { "id": "base", "width": 4, "depth": 4 },
        {
          "id": "turn",
          "width": 2,
          "depth": 1,
          "position": [x, 0, 4],
          "yaw": 90,
          "scale": 2,
        },
        { "id": "corner", "width": 2, "depth": 2, "position": [4, 0, 4] },
      ],
      "assets": [{ "id": "unit", "source": "forge/brick@1.0.0" }],
      "scene": [
        {
          "id": "row",
          "asset": "unit",
          "slots": [{ "key": "a", "position": [5, 0, 1] }],
        },
      ],
    }
  }
  let ordinary = project.world_plan(plan(4), book)
  let (_, snapshot, routes) = project.plan_snapshot(plan(4), book)
  assert_true(ordinary.index is None && routes.is_empty())
  assert_eq(ordinary.world, snapshot.world)
  assert_eq(ordinary.slots, snapshot.slots)
  assert_eq(ordinary.recipes, snapshot.recipes)
  guard snapshot.index is Some(Object(m)) &&
    m["zones"] is Object(z) &&
    z["turn"] is Object(t) &&
    z["base"] is Object(b) else {
    fail("missing index")
  }
  assert_eq(t["rect"], [4, 0, 6, 4])
  assert_eq(t["neighbors"], ["base", "corner"])
  assert_eq(b["neighbors"], ["turn"])
  let rejected = try {
    ignore(project.plan_snapshot(plan(3.9), book))
    false
  } catch {
    @forge.Invalid(msg) => msg.contains("zone overlap")
    e => raise e
  }
  assert_true(rejected)
}

///|
test "snapshot follows resolved road aliases, bands and nested assets" {
  let input : Json = {
    "format": 1,
    "seed": 1,
    "zones": { "width": 64, "depth": 32, "columns": 2, "rows": 1 },
    "land": {
      "roads": [
        { "id": "lane", "points": [[4, 12], [26, 12]] },
        { "id": "cross", "points": [[24, 2], [24, 24]] },
        { "id": "far", "points": [[44, 2], [44, 24]] },
      ],
      "bands": { "lamps": [{ "road": "far", "range": [0, 100] }] },
    },
    "spaces": [{ "id": "alias", "road": "lane" }],
    "assets": [
      { "id": "post", "source": "studio/marker@1" },
      { "id": "stone", "source": "forge/brick@1.0.0" },
      {
        "id": "cap",
        "size": [0.24, 0.06, 0.12],
        "children": [{ "id": "top", "asset": "stone" }],
      },
    ],
    "scene": [
      {
        "id": "lamps",
        "asset": "post",
        "space": "alias",
        "rule": "studio/frontage@1",
      },
      { "id": "base", "asset": "cap", "follow": "lamps" },
    ],
  }
  let (_, plan, _) = @recipe.Project::new().plan_snapshot(
    input,
    @project.catalog(),
  )
  guard plan.index is Some(Object(m)) &&
    m["roads"] is Object(roads) &&
    roads["lane"] is Object(lane) &&
    roads["far"] is Object(far) &&
    m["batches"] is Object(batches) &&
    batches["base"] is Object(base) else {
    fail("incomplete topology")
  }
  assert_eq(batches.length(), 2)
  assert_eq(lane["contacts"], ["cross"])
  assert_eq(lane["zones"], ["r0c0"])
  assert_eq(far["contacts"], [])
  assert_eq(base["assets"], ["cap", "stone"])
  assert_eq(base["roads"], ["far", "lane"])
}
