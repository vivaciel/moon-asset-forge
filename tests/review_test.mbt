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

///|
test "swap uses the actual edited cylinder, retains the draft and rejects drift" {
  let book = @project.catalog()
  let raw : Json = {
    "format": 1,
    "seed": 12,
    "assets": [
      {
        "id": "slot",
        "source": "forge/block@1",
        "params": { "size": [0.12, 0.08, 0.12] },
      },
    ],
    "scene": [
      { "id": "left", "asset": "slot" },
      { "id": "right", "asset": "slot", "position": [1, 0, 0] },
    ],
  }
  let original = @recipe.build(raw, book)
  let (doc, _) = original.swap(raw, "left", {
    "use": "knob",
    "assets": [{ "id": "knob", "source": "studio/dial@1" }],
  })
  fn height(h : Double) -> @recipe.Scene raise {
    @recipe.build(
      @recipe.merge_edits(doc, [
        {
          "id": "left/cap",
          "asset": "forge/lathe@1.0.0",
          "params": { "height": h },
        },
      ]),
      book,
    )
  }
  let next = height(0.014)
  original.check_swap(next, "left")
  let hits = next.find("left/index", exact=true)
  guard hits is [Object(m)] &&
    m["worldPosition"] is Array([_, Number(y, ..), _]) else {
    fail("index position")
  }
  assert_true((y - 0.066).abs() < 1.0e-9)
  fails_with(() => ignore(height(0.04)), "available size [0.12,0.08,0.12]")
  let unexpected = @recipe.build(
    @recipe.merge_edits(doc, [
      { "id": "right", "asset": "slot", "params": { "color": [1, 2, 3] } },
    ]),
    book,
  )
  fails_with(
    () => original.check_swap(unexpected, "left"),
    "right: changed outside selection",
  )
  assert_eq(original.count(), 2)
}
