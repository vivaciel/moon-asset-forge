///|
fn reference(id : String) -> Json {
  {
    "format": 1,
    "seed": 5,
    "assets": [{ "id": "local", "ref": id }],
    "scene": [{ "id": "solo", "asset": "local" }],
  }
}

///|
test "qualified project names, transitive dependencies and freeze" {
  let index = @recipe.Project::new()
  let data : Json = {
    "version": "3",
    "assets": [
      { "id": "tile", "source": "forge/brick@1.0.0" },
      {
        "id": "pair",
        "size": [1, 1, 1],
        "children": [{ "id": "left", "asset": "tile" }],
      },
    ],
  }
  index.add(data, "alpha", "a.json")
  index.add(data, "beta", "b.json")
  let book = @library.catalog()
  assert_eq(index.search("pair", book).length(), 2)
  let frozen = index.expand(reference("alpha:pair@3"))
  let scene = @recipe.build(frozen, book)
  assert_eq(scene.count(), 2)
  assert_true(scene.layout().stringify().contains("alpha:tile@3"))
  let duplicate = try {
    index.add(data, "beta", "c.json")
    false
  } catch {
    @forge.Invalid(msg) => msg.contains("duplicate")
    e => raise e
  }
  assert_true(duplicate)
  let missing = try {
    ignore(index.expand(reference("alpha:pair@2")))
    false
  } catch {
    @forge.Invalid(msg) => msg.contains("assets[0].ref")
    e => raise e
  }
  assert_true(missing)
}

///|
test "import cycle is rejected before scene expansion" {
  let index = @recipe.Project::new()
  index.add(reference("b:local@1"), "a", "a")
  index.add(reference("a:local@1"), "b", "b")
  let cycle = try {
    ignore(index.expand(reference("a:local@1")))
    false
  } catch {
    @forge.Invalid(msg) => msg.contains("cycle")
    e => raise e
  }
  assert_true(cycle)
}

///|
test "mix references inside an imported group keep the whole candidate set" {
  let index = @recipe.Project::new()
  let data : Json = {
    "assets": [
      { "id": "first", "source": "forge/brick@1.0.0" },
      { "id": "second", "source": "forge/rounded-box@1" },
      {
        "id": "row",
        "size": [10, 1, 1],
        "anchor": [5, 0, 0.5],
        "children": [
          {
            "id": "tiles",
            "rule": "forge/pave@1.0.0",
            "mix": [{ "asset": "first" }, { "asset": "second" }],
            "width": 10,
            "depth": 1,
            "reserve": [1, 1, 1],
          },
        ],
      },
    ],
  }
  index.add(data, "tile", "test")
  let frozen = index.expand(reference("tile:row@1"))
  let scene = @recipe.build(frozen, @library.catalog())
  assert_eq(scene.count(), 11)
  assert_eq(scene.asset_table().length(), 3)
  assert_true(!scene.find("tile:first@1").is_empty())
  assert_true(!scene.find("tile:second@1").is_empty())
}

///|
test "collect exports shared local dependencies once and keeps live project refs" {
  let book = @library.catalog()
  let index = @recipe.Project::new()
  let base : Json = {
    "assets": [{ "id": "brick", "source": "forge/brick@1.0.0" }],
  }
  index.add(base, "tiles", "base")
  let mix : Json = {
    "id": "line",
    "size": [1, 1, 1],
    "anchor": [0.5, 0, 0.5],
    "children": [
      {
        "id": "floor",
        "rule": "forge/pave@1.0.0",
        "mix": [{ "asset": "thin" }, { "asset": "other" }],
        "reserve": [1, 1, 1],
        "width": 1,
        "depth": 1,
      },
    ],
  }
  let live : Json = {
    "id": "thin",
    "ref": "tiles:brick@1",
    "params": { "height": 0.04 },
  }
  let second : Json = { "id": "other", "source": "forge/rounded-box@1" }
  let group : Json = {
    "id": "pair",
    "size": [2, 1, 2],
    "children": [
      { "id": "row", "asset": "line" },
      { "id": "trim", "asset": "thin" },
    ],
  }
  let doc : Json = {
    "namespace": "old",
    "version": "4",
    "about": {
      "pair": { "tags": ["实验隔板"] },
      "thin": { "purpose": "薄砖" },
      "unused": { "tags": ["旧件"] },
    },
    "assets": [
      group,
      live,
      { "id": "unused", "ref": "missing:none@1" },
      mix,
      second,
    ],
    "scene": [{ "id": "old", "asset": "pair" }],
    "edits": [
      { "id": "old/trim", "asset": "thin", "params": { "height": 0.05 } },
    ],
  }
  let original = doc.stringify()
  let library = index.collect(doc, "expo", ["line", "pair", "line"], book)
  let expected : Json = {
    "format": 1,
    "seed": 42,
    "namespace": "expo",
    "version": "4",
    "about": {
      "pair": { "tags": ["实验隔板"] },
      "thin": { "purpose": "薄砖" },
    },
    "assets": [group, live, mix, second],
    "scene": [],
  }
  assert_eq(library, expected)
  assert_eq(doc.stringify(), original)
  assert_true(index.search("expo:", book).is_empty())
  index.add(library, "expo", "expo.json")
  assert_eq(index.search("实验隔板", book).length(), 1)
  let frozen = index.expand(reference("expo:pair@4"))
  assert_eq(@recipe.build(frozen, book).asset_table().length(), 4)
  assert_true(!frozen.stringify().contains("\"ref\""))
}

///|
test "collect rejects missing, cyclic, ambiguous and invalid definitions without registration" {
  let book = @library.catalog()
  let index = @recipe.Project::new()
  fn fails(data : Json, needle : String) -> Unit raise {
    let failed = try {
      ignore(index.collect(data, "suite", ["unit"], book))
      false
    } catch {
      @forge.Invalid(msg) => msg.contains(needle)
      e => raise e
    }
    assert_true(failed)
    assert_true(index.search("suite:", book).is_empty())
  }
  fails({ "assets": [] }, "missing local asset unit")
  fails({ "assets": [{ "id": "unit" }, { "id": "unit" }] }, "duplicate unit")
  fails(
    {
      "assets": [
        {
          "id": "unit",
          "size": [1, 1, 1],
          "children": [{ "id": "a", "asset": "lost" }],
        },
      ],
    },
    "missing local asset lost",
  )
  fails(
    {
      "assets": [
        {
          "id": "unit",
          "size": [1, 1, 1],
          "children": [{ "id": "a", "asset": "unit" }],
        },
      ],
    },
    "cycle",
  )
  fails(
    { "assets": [{ "id": "unit", "ref": "missing:part@1" }] },
    "missing exact",
  )
  fails(
    {
      "assets": [
        {
          "id": "unit",
          "source": "forge/brick@1.0.0",
          "params": { "width": -1 },
        },
      ],
    },
    "width",
  )
}
