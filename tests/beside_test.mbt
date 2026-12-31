///|
test "beside follows the placed family, including the winning retry and gap" {
  let book = @project.catalog()
  let project = @recipe.Project::new()
  let plan : Json = {
    "format": 1,
    "seed": 10,
    "zones": { "width": 20, "depth": 20, "rows": 1, "columns": 1 },
    "land": {
      "step": 1,
      "gap": 1,
      "blocks": [[2, 2, 4, 4], [3, 10, 4, 11]],
      "intent": {
        "homes/a": {
          "onFail": "error",
          "try": [{ "position": [8, 0.25, 11], "scale": 0.5 }],
        },
      },
    },
    "assets": [
      {
        "id": "house",
        "source": "forge/block@1",
        "params": { "size": [2, 4, 6] },
      },
    ],
    "scene": [
      {
        "id": "homes",
        "asset": "house",
        "slots": [{ "key": "a", "position": [3, 0, 3], "yaw": 90 }],
      },
      {
        "id": "neighbors",
        "asset": "house",
        "slots": [{ "key": "b", "position": [13, 0, 11] }],
      },
    ],
  }
  let query : Json = { "beside": "homes/a" }
  let before = plan.stringify()
  guard project.query_space(plan, query, book) is Object(res) &&
    res["results"] is Array([Object(l), Object(r), Object(b), Object(f)]) &&
    res["referencePose"] is Object(pose) else {
    fail("expected four sides")
  }
  assert_eq(plan.stringify(), before)
  assert_eq(res["positionKind"], "anchor")
  assert_eq(res["referenceBounds"], [6.5, 10.5, 9.5, 11.5])
  assert_eq(res["size"], [3, 1])
  assert_eq(res["gap"], 1)
  assert_eq(res["freeTested"], 2)
  assert_eq([l["direction"], r["direction"], b["direction"], f["direction"]], [
    "-X", "+X", "-Z", "+Z",
  ])
  assert_eq(l["blockedBy"], "block/1")
  assert_eq(r["blockedBy"], "neighbors/b")
  assert_false(l.contains("slotPosition"))
  assert_eq(b["slotPosition"], [8, 0.25, 9])
  assert_eq(f["position"], [8, 0.25, 13])
  assert_eq(pose["scale"], 0.5)
  for
    (request, message) in [
      (Json::object({ "beside": "homes" }), "BATCH/KEY"),
      ({ "beside": "homes/no" }, "no placed leader homes/no"),
      ({ "beside": "homes/a", "size": [1] }, "space.size"),
      ({ "beside": "homes/a", "gap": 0.5 }, "space.gap"),
      ({ "beside": "homes/a", "points": [[1, 1]] }, "only with size and gap"),
      ({ "beside": "homes/a", "rect": [0, 0, 1, 1] }, "only with size and gap"),
      ({ "beside": "homes/a", "separate": false }, "only with size and gap"),
    ] {
    fails_with(() => ignore(project.query_space(plan, request, book)), message)
  }
  guard plan is Object(data) else { fail("missing plan") }
  data["land"] = { "omit": ["homes/a"] }
  fails_with(
    () => ignore(project.query_space(plan, query, book)),
    "no placed leader",
  )
}

///|
test "beside replays off-centre anchors and followers, or tests a new centred footprint" {
  let book = @project.catalog()
  let project = @recipe.Project::new()
  let plan : Json = {
    "format": 1,
    "seed": 13,
    "zones": {
      "width": 32,
      "depth": 32,
      "rows": 1,
      "columns": 1,
      "position": [0, 2, 0],
    },
    "land": { "terrain": [[0, 32], [0, 32]], "gap": 1 },
    "assets": [
      {
        "id": "unit",
        "source": "forge/block@1",
        "params": { "size": [2, 4, 2] },
      },
    ],
    "scene": [
      {
        "id": "homes",
        "asset": "unit",
        "slots": [{ "key": "a", "position": [13, 0.5, 14], "pitch": 90 }],
      },
      {
        "id": "bay",
        "asset": "unit",
        "follow": "homes",
        "position": [0, 1, 0],
        "scale": 0.5,
      },
    ],
  }
  let query : Json = { "beside": "homes/a", "gap": 2 }
  guard project.query_space(plan, query, book) is Object(res) &&
    res["results"] is Array([_, Object(r), _, _]) &&
    res["referencePose"] is Object(pose) else {
    fail("missing anchor")
  }
  assert_eq(r["slotPosition"], [17, 0.5, 14])
  assert_eq(r["position"], [17, 19.5, 14])
  assert_not_eq(r["point"], [17, 14])
  guard project.query_space(
      plan,
      { "beside": "homes/a", "size": [1, 2], "gap": 2 },
      book,
    )
    is Object(other) &&
    other["results"] is Array([_, _, _, Object(front)]) else {
    fail("missing centre")
  }
  assert_eq(other["positionKind"], "center")
  assert_eq(front["slotPosition"], [13, 0, 21])
  assert_eq(front["position"], [13, 15, 21])
  fails_with(
    () => ignore(project.query_space(plan, { "beside": "bay/a" }, book)),
    "query leader homes/a",
  )
  guard plan is Object(data) &&
    data["scene"] is Array([Object(batch), _]) &&
    batch["slots"] is Array(slots) &&
    data["land"] is Object(land) else {
    fail("missing slots")
  }
  land["absolute"] = ["homes"]
  guard project.query_space(plan, query, book) is Object(air) &&
    air["results"] is Array([_, Object(right), _, _]) else {
    fail("missing absolute")
  }
  assert_eq(right["position"], [17, 0.5, 14])
  land.remove("absolute")
  let old = project.world_plan(plan, book)
  slots.push({
    "key": "b",
    "position": r["slotPosition"],
    "rotation": pose["rotation"],
    "scale": pose["scale"],
  })
  let next = project.world_plan(plan, book)
  assert_eq(next.slots[0], old.slots[0])
  assert_eq(next.slots[2], old.slots[1])
  guard next.slots[1] is Object(home) &&
    home["world"] is Object(world) &&
    next.slots[3] is Object(layer) else {
    fail("missing copy")
  }
  assert_eq(world["position"], r["position"])
  assert_eq(layer["id"], "bay/b")
  data.remove("land")
  guard project.query_space(plan, query, book) is Object(plain) &&
    plain["results"] is Array([Object(left), Object(taken), _, _]) else {
    fail("missing plan")
  }
  assert_eq(left["position"], [9, 0.5, 14])
  assert_eq(taken["blockedBy"], "homes/b")
}
