///|
test "example_with keeps the live preset, exact dimensions, and old standalone example" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  let wall = "forge/wall@1.0.0"
  let baseline = @recipe.code_example(wall, book)
  project.add(
    {
      "assets": [
        {
          "id": "blue",
          "source": "forge/brick@1.0.0",
          "params": { "color": [83, 108, 125], "variation": 12 },
        },
      ],
    },
    "weave",
    "project",
  )
  let draft = project.example_with(wall, "weave:blue@1", book, size=(2.4, 1.2))
  assert_eq(draft, {
    "format": 1,
    "seed": 42,
    "assets": [{ "id": "unit", "ref": "weave:blue@1" }],
    "scene": [
      {
        "id": "group",
        "asset": "unit",
        "rule": wall,
        "width": 2.4,
        "depth": 1.2,
      },
    ],
  })
  let actual = @recipe.build(project.expand(draft), book)
  assert_eq(actual.count(), 190)
  assert_eq(actual.mesh().faces.length(), 2280)
  assert_eq(@recipe.code_example(wall, book), baseline)
}

///|
test "example_with external layout matches the pine and inherits no sample overrides" {
  let index = @recipe.Project::new()
  let book = @project.catalog()
  let rule = "forge/field@1"
  let external : Json = {
    "id": "unit",
    "external": "game/pine",
    "version": "2",
    "radius": 0.52,
    "anchor": [0, 0, 0],
  }
  let layout = index.example_with(rule, external, book)
  assert_eq(layout, {
    "format": 1,
    "seed": 42,
    "assets": [external],
    "scene": [
      { "id": "group", "asset": "unit", "rule": rule, "width": 24, "depth": 24 },
    ],
  })
  let native = index.example_with(rule, "forge/tree@1.0.0", book)
  guard index.materialize_slots(layout, "group", book) is Object(a) &&
    index.materialize_slots(native, "group", book) is Object(b) else {
    fail("missing slots")
  }
  assert_eq(a["scene"], b["scene"])
  guard layout is Object(doc) &&
    doc["assets"] is Array([Object(unit)]) &&
    unit["anchor"] is Array(anchor) &&
    external is Object(original) else {
    fail("missing asset")
  }
  anchor[0] = 1
  assert_eq(original["anchor"], [0, 0, 0])
  let scatter = "forge/scatter@1.0.0"
  let larger = index.example_with(scatter, external, book)
  let grove = @recipe.build(larger, book)
  assert_eq(grove.count(), 8)
  assert_true(grove.warnings.is_empty())
  fails_with(
    () => ignore(index.example_with(scatter, external, book, size=(1, 1))),
    "no placements",
  )
}

///|
/// Minimal subset of the shore fixture, with the nested lamp kept live.
test "example_with uses the actual path for project groups and components" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  project.add(
    {
      "assets": [
        {
          "id": "light",
          "source": "studio/lamp@1",
          "params": { "stemHeight": 2.72, "color": [255, 208, 121] },
        },
        {
          "id": "boulevard",
          "size": [1, 3, 1],
          "children": [
            {
              "id": "light",
              "asset": "light",
              "position": [-0.315, 0, -0.315],
              "scale": 0.63,
              "rule": "forge/pave@1.0.0",
              "width": 1,
              "depth": 1,
              "reserve": [1, 4, 1],
            },
          ],
        },
      ],
    },
    "harbor",
    "shore",
  )
  let rule = "studio/along@1"
  let lamp = project.example_with(rule, "studio/lamp@1", book)
  let row = project.example_with(rule, "harbor:boulevard@1", book)
  guard row is Object(a) &&
    lamp is Object(b) &&
    @recipe.code_example(rule, book) is Object(example) else {
    fail("missing path")
  }
  assert_eq(a["spaces"], example["spaces"])
  assert_eq(a["scene"], b["scene"])
  assert_eq(@recipe.build(lamp, book).count(), 15)
  assert_eq(@recipe.build(project.expand(row), book).count(), 18)
  let ring = "forge/ring@1.0.0"
  let lamps = project.example_with(ring, "harbor:boulevard@1", book)
  assert_eq(@recipe.build(project.expand(lamps), book).count(), 36)
  fails_with(
    () => {
      ignore(
        project.example_with(ring, "harbor:boulevard@1", book, size=(1, 1)),
      )
    },
    "ring too small",
  )
  let before = example["spaces"].stringify()
  guard a["spaces"] is Array([Object(path)]) &&
    path["points"] is Array([_, Array(end)]) else {
    fail("missing points")
  }
  end[0] = 45
  assert_eq(example["spaces"].stringify(), before)
  fails_with(
    () => ignore(project.example_with(rule, "studio/lamp@1", book, size=(2, 1))),
    "path",
  )
}

///|
test "automatic route spacing follows the actual unit and never relaxes explicit values" {
  let book = @project.catalog()
  let index = @recipe.Project::new()
  let row = index.example_with("studio/along@1", "forge/tree@1.5.0", book)
  guard row is Object(scene) && scene["scene"] is Array([Object(line)]) else {
    fail("missing tree row")
  }
  assert_eq(@recipe.build(row, book).count(), 2)
  line["params"] = { "spacing": 1.5 }
  fails_with(
    () => ignore(@recipe.build(row, book)),
    "spacing below unit length",
  )
  line["params"] = { "spacing": 4 }
  assert_eq(@recipe.build(row, book).count(), 1)
}

///|
test "example_with rejects infeasible or unknown inputs, without another asset or rule" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  let wall = "forge/wall@1.0.0"
  fn bad(asset : Json, reason : String) -> Unit raise {
    fails_with(() => ignore(project.example_with(wall, asset, book)), reason)
  }
  bad("forge/tree@1.0.0", "stackable")
  // A placed batch needs an explicit prototype. Follow the suggested
  // selection to ensure it names a real definition in the given file.
  let arranged = @recipe.code_example(wall, book)
  bad(arranged, "--asset unit")
  assert_eq(
    project.example_with(wall, arranged, book, selected="unit"),
    arranged,
  )
  bad("forge/brick@9", "missing exact version")
  bad("weave:blue@1", "missing exact project reference")
  bad({ "id": "bad", "external": "missing", "version": "1" }, "size")
  bad({ "source": "forge/brick@1.0.0" }, "id")
  fails_with(
    () => {
      ignore(project.example_with("forge/tree@1.0.0", "studio/lamp@1", book))
    },
    "placement rule",
  )
  fails_with(
    () => {
      ignore(
        project.example_with(wall, "forge/brick@1.0.0", book, size=(0.02, 1)),
      )
    },
    "no placements",
  )
}

///|
test "example_with keeps fitting sizes and grows defaults for a wide external panel" {
  let index = @recipe.Project::new()
  let book = @project.catalog()
  for id in ["forge/pave@1.0.0", "forge/wall@1.0.0", "forge/ring@1.0.0"] {
    assert_eq(
      index.example_with(id, "forge/brick@1.0.0", book),
      @recipe.code_example(id, book),
    )
  }
  let panel : Json = {
    "id": "panel",
    "external": "kits/panel",
    "version": "1",
    "size": [2.4, 0.05, 1.2],
  }
  let paving = index.example_with("forge/pave@1.0.0", panel, book)
  assert_eq(@recipe.build(paving, book).count(), 1)
  let mask = index.example_with("forge/mask@1", panel, book)
  assert_eq(@recipe.build(mask, book).count(), 1)
  fails_with(
    () => ignore(index.example_with("forge/scatter@1.0.0", panel, book)),
    "requires ground radius",
  )
}
