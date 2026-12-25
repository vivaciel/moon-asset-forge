///|
test "external placements round-trip precise poses and reuse rule checks" {
  let pose = @forge.transform(@forge.vec(3, 2, 5), yaw=47, pitch=19, scale=1.25)
  let items : Array[@forge.Placement] = [{ key: "s17", pose, }]
  let slots = @recipe.slots_json(items)
  items.push(items[0])
  fails_with(() => ignore(@recipe.slots_json(items)), "duplicate placement s17")
  fails_with(
    () => ignore(@recipe.slots_json([{ key: "..", pose, }])),
    "reserved slot key",
  )
  fails_with(
    () => {
      ignore(@recipe.slots_json([{ key: "bad", pose: { ..pose, w: 2.0, }, }]))
    },
    "unit quaternion",
  )
  let book = @project.catalog()
  let mut draws = 0
  @forge.register(
    book,
    component("demo/probe@1", (c, _) => {
      c.part(@forge.footprint(size=@forge.vec(1, 1, 1)), draw=() => {
        draws += 1
        @library.box(@forge.vec(1, 1, 1), @forge.vec(1, 2, 3))
      })
    }),
  )
  let doc : Json = {
    "format": 1,
    "seed": 11,
    "assets": [{ "id": "box", "source": "demo/probe@1" }],
    "scene": [
      { "id": "placed", "asset": "box", "slots": slots, "reserve": [3, 3, 3] },
      {
        "id": "next",
        "asset": "box",
        "follow": "placed",
        "position": [1, 0, 0],
      },
    ],
  }
  let scene = @recipe.build(doc, book)
  assert_eq(scene.count(), 2)
  assert_eq(draws, 0)
  guard scene.layout() is Object(m) &&
    m["instances"] is Array([Object(first), Object(second)]) else {
    raise @forge.Invalid("expected two instances")
  }
  assert_eq(first["id"], "placed/s17")
  assert_eq(first["rotation"], [pose.axis.x, pose.axis.y, pose.axis.z, pose.w])
  assert_eq(second["position"], pose.apply(@forge.vec(1, 0, 0)).to_json())
  assert_eq(second["scale"], [1.25, 1.25, 1.25])
  ignore(scene.mesh())
  assert_eq(draws, 2)
}

///|
test "nested explicit slots keep batch provenance, anchors and envelope checks" {
  let book = @project.catalog()
  fn group(x : Double) -> Json {
    {
      "format": 1,
      "seed": 11,
      "assets": [
        { "id": "a", "source": "forge/brick@1.0.0" },
        {
          "id": "group",
          "size": [4, 2, 4],
          "anchor": [1, 0, 1],
          "children": [
            {
              "id": "run",
              "asset": "a",
              "slots": [{ "key": "p9", "position": [x, 0, 1] }],
            },
            { "id": "echo", "asset": "a", "follow": "run", "scale": 0.9 },
          ],
        },
      ],
      "scene": [{ "id": "root", "asset": "group", "position": [4, 0, 5] }],
    }
  }
  let data = group(2.0)
  let scene = @recipe.build(data, book)
  let found = @recipe.Project::new().locate(scene, data, book, {
    "batch": "root/echo",
  })
  guard found is Object(row) && row["hits"] is Array([Object(hit)]) else {
    raise @forge.Invalid("expected one batch member")
  }
  assert_eq(hit["id"], "root/echo/p9")
  assert_eq(hit["position"], [5, 0, 5])
  fails_with(
    () => ignore(@recipe.build(group(9.0), book)),
    "exceeds group size",
  )
}
