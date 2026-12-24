///|
fn survey_layout(
  p : @forge.Params,
  extra~ : Array[Json] = [],
) -> Map[String, Json] raise {
  let edits : Array[Json] = [
    {
      "id": "sample/line/mark1",
      "asset": "forge/rounded-box@1",
      "params": { "color": [9, 77, 93] },
    },
  ]
  edits.append(extra)
  let scene = @recipe.build(
    {
      "format": 1,
      "seed": 42,
      "assets": [
        { "id": "unit", "source": "studio/survey@1", "params": Json::object(p) },
      ],
      "scene": [{ "id": "sample", "asset": "unit" }],
      "edits": edits,
    },
    @project.catalog(),
  )
  guard scene.layout() is Object(doc) && doc["instances"] is Array(rows) else {
    raise @forge.Invalid("missing layout")
  }
  let table : Map[String, Json] = Map([])
  for row in rows {
    guard row is Object(item) && item["id"] is String(id) else {
      raise @forge.Invalid("missing id")
    }
    table[id] = row
  }
  table
}

///|
test "survey palette, scale and cluster reflow leave the loading line and its edit intact" {
  let a = survey_layout({})
  let b = survey_layout({ "primary": [22, 5, 88], "accent": [22, 5, 88] })
  let c = survey_layout({ "minScale": 1, "maxScale": 1 })
  let d = survey_layout({ "count": 0 })
  let moved = survey_layout({ "count": 23, "spread": 6 })
  assert_true(moved.length() > a.length())
  assert_eq(a.length(), b.length())
  assert_eq(a.length(), c.length())
  assert_true(a.length() > d.length())
  let mut line = 0
  for key, row in a {
    if key.has_prefix("sample/line/") {
      line += 1
      for result in [b, c, d, moved] {
        assert_eq(result.get(key), Some(row))
      }
      if key == "sample/line/mark1" {
        assert_true(
          row is Object(x) &&
          x["params"] is Object(p) &&
          p["color"] == [9, 77, 93],
        )
      }
    } else if key.has_prefix("sample/field/") {
      guard row is Object(x) && b[key] is Object(y) && c[key] is Object(z) else {
        raise @forge.Invalid("drift " + key)
      }
      for k in ["position", "rotation", "asset", "seed", "parent"] {
        assert_eq(x[k], y[k])
        assert_eq(x[k], z[k])
      }
      assert_eq(x["scale"], y["scale"])
      assert_eq(x["params"], z["params"])
      if x["parent"] == "sample" {
        assert_true(y["params"] is Object(p) && p["color"] == [22, 5, 88])
        assert_eq(z["scale"], [1, 1, 1])
      }
    }
  }
  assert_eq(line + 1, d.length())
  let edit : Json = {
    "id": "sample/field/p9",
    "asset": "forge/rounded-box@1",
    "params": { "color": [13, 55, 69] },
  }
  let edited = survey_layout({ "primary": [0, 0, 0] }, extra=[edit])
  assert_true(
    edited["sample/field/p9"] is Object(x) &&
    x["params"] is Object(p) &&
    p["color"] == [13, 55, 69],
  )
  fails_with(
    () => ignore(survey_layout({ "count": 0 }, extra=[edit])),
    "sample/field/p9",
  )
}

///|
test "survey uses one disk per shared slot and clears earlier scaled items" {
  let book = @project.catalog()
  let rt = @forge.Runtime::new(book)
  let parts = rt.run("sample", "studio/survey@1", {}, 42).children
  assert_true(parts.length() > 8)
  for i, part in parts {
    let s = part.bounds.box_size()
    let r = (s.x * s.x + s.z * s.z).sqrt() * part.pose.scale / 2
    let a = part.pose.position
    if i < 8 {
      assert_eq(a.x, -8.75 + i.to_double() * 2.5)
      assert_eq(a.z, 0.0)
      assert_eq(part.pose.scale, 1.0)
      continue
    }
    assert_true(a.x.abs() + r <= 10 && a.z.abs() + r <= 6)
    for j in 0..<i {
      let b = parts[j]
      let dim = b.bounds.box_size()
      let rb = (dim.x * dim.x + dim.z * dim.z).sqrt() * b.pose.scale / 2
      let dx = a.x - b.pose.position.x
      let dz = a.z - b.pose.position.z
      let gap = if j < 8 { 0.25 } else { 0.15 }
      assert_true((dx * dx + dz * dz).sqrt() >= r + rb + gap)
    }
  }
  let obstacle = rt.run("post", "studio/marker@1", { "radius": 1 }, 42)
  let keep = @library.avoid(
    [obstacle.place(@forge.transform(@forge.vec(0, 0, 0), scale=2))],
    gap=0.25,
  )
  assert_false(keep(@forge.at(3, 0, 0), @forge.footprint(radius=1)))
  assert_true(keep(@forge.at(3.25, 0, 0), @forge.footprint(radius=1)))
  fails_with(
    () => {
      ignore(
        keep(
          @forge.transform(@forge.vec(0, 0, 0), pitch=30),
          @forge.footprint(radius=1),
        ),
      )
    },
    "upright",
  )
}

///|
test "scaled variation enforces edited extent and cluster reports saturation" {
  let book = @project.catalog()
  @forge.register(
    book,
    component("demo/scale@1", (c, _) => {
      let batch = c.mix(
        "batch",
        "forge/pave@1.0.0",
        Rect({ width: 1, depth: 1, }),
        [(c.bind("forge/rounded-box@1"), 1.0)],
        reserve=@forge.footprint(size=@forge.vec(1, 1, 1)),
        vary=(_, _, _) => (2.0, { "width": 0.5 }),
      )
      c.part(@forge.footprint(), children=batch.items)
    }),
  )
  let row = @forge.Runtime::new(book).run("root", "demo/scale@1", {}, 10)
  assert_eq(row.children[0].pose.scale, 2.0)
  let bad = @forge.Runtime::new(book, patch=(_, _) => { "width": 0.51 })
  fails_with(
    () => ignore(bad.run("root", "demo/scale@1", {}, 10)),
    "root/batch/r0c0: exceeds reservation",
  )
  let cluster = @forge.lookup(book, "forge/cluster@1", "rule")
  let space = @forge.Space::Rect({ width: 20, depth: 20, })
  let plan = cluster.plan(
    space,
    @forge.footprint(radius=0.3),
    { "count": 40, "spread": 0, "groups": 1 },
    20,
    "group",
  )
  assert_eq(plan.placements.length(), 1)
  assert_eq(plan.warnings, ["placed 1 of 40"])
  fails_with(
    () => ignore(cluster.plan(space, @forge.footprint(), {}, 20, "group")),
    "ground radius",
  )
}
