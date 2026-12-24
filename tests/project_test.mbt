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
