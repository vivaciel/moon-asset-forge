///|
test "world audit follows actual owner bindings, caches each template and never draws" {
  let mut draws = 0
  let mut loads = 0
  let book = @project.catalog()
  @forge.register(book, {
    ..diamond(),
    algorithm: Generator(_ => @forge.footprint(size=@forge.vec(1, 0.01, 1)), (
      _,
      _,
    ) => {
      draws += 1
      raise @forge.Invalid("audit must not draw")
    }),
  })
  let project = @recipe.Project::new()
  for name in ["kit", "other"] {
    project.add(
      { "assets": [{ "id": "leaf", "source": "demo/diamond@1" }] },
      name,
      name,
    )
  }
  let world = @recipe.World::new({
    "format": 1,
    "seed": 9,
    "zones": [
      { "id": "a", "recipe": "row.json", "width": 4, "depth": 3 },
      {
        "id": "b",
        "recipe": "row.json",
        "width": 4,
        "depth": 3,
        "position": [4, 0, 0],
      },
    ],
  })
  fn input(link : String) -> (Json, Json) raise {
    loads += 1
    let doc : Json = {
      "format": 1,
      "seed": 1,
      "assets": [
        { "id": "unit", "ref": link },
        {
          "id": "pair",
          "size": [2, 1, 2],
          "children": [{ "id": "leaf", "asset": "unit" }],
        },
      ],
      "scene": [{ "id": "item", "asset": "pair", "position": [2, 0, 1.5] }],
      "edits": [
        {
          "id": "item/leaf",
          "asset": "unit",
          "params": { "color": [9, 23, 76] },
        },
      ],
    }
    (doc, project.expand(doc))
  }
  let report = world.audit(
    world,
    book,
    _ => input("kit:leaf@1"),
    _ => input("other:leaf@1"),
    follow=true,
  )
  assert_eq(draws, 0)
  assert_eq(loads, 2)
  guard report is Object(m) && m["issues"] is Array([Object(first), _]) else {
    raise @forge.Invalid("expected both aliases to require review")
  }
  assert_eq(m["ok"], Json::boolean(false))
  assert_eq(m["complete"], Json::boolean(true))
  assert_eq(first["kind"], Json::string("identity"))
}
