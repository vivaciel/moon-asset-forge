///|
test "a frozen group and a new variant share only identical imported definitions" {
  let catalog = @recipe.Project::new()
  let unit : Json = { "id": "lab:cell@1", "source": "forge/block@1" }
  catalog.add(
    {
      "assets": [
        { "id": "cell", "source": "forge/block@1" },
        {
          "id": "rack",
          "size": [4, 6, 4],
          "children": [{ "id": "a", "asset": "cell" }],
        },
      ],
    },
    "lab",
    "lab.json",
  )
  fn variant(old : Json) -> Json {
    {
      "format": 1,
      "seed": 3,
      "assets": [old, { "id": "new", "ref": "lab:rack@1" }],
      "scene": [{ "id": "bench", "asset": "new" }],
    }
  }
  let raw = variant(unit)
  let book = @project.catalog()
  let scene = @recipe.build(catalog.expand(raw), book)
  assert_eq(scene.count(), 2)
  guard scene.explain("bench/a", raw, book) is Object(m) else {
    fail("missing explanation")
  }
  assert_true(m.get("swapRoot") == Some(Json::string("bench")))
  assert_true(
    m.get("implementation") == Some(Json::string("library/block.mbt")),
  )
  fails_with(
    () => {
      ignore(
        catalog.expand(
          variant({ "id": "lab:cell@1", "source": "studio/case@1" }),
        ),
      )
    },
    "conflicting frozen",
  )
}
