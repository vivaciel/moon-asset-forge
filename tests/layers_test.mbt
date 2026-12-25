///|
test "SDK follows retained keys from one custom rule, before per-unit variation" {
  let book = @project.catalog()
  let mut calls = 0
  let mut draws = 0
  let unit = @forge.footprint(size=@forge.vec(1, 1, 1))
  @forge.register(book, {
    ..center(),
    id: "demo/slots@1",
    algorithm: Rule((_, _, _, _) => {
      calls += 1
      {
        placements: [
          { key: "skip", pose: @forge.at(0, 0, 0), },
          { key: "key", pose: @forge.transform(@forge.vec(1, 0, 0), yaw=90), },
        ],
        warnings: [],
      }
    }),
  })
  @forge.register(
    book,
    component("demo/unit@1", (c, _) => {
      c.part(unit, draw=() => {
        draws += 1
        @library.box(@forge.vec(1, 1, 1), @forge.vec(1, 2, 3))
      })
    }),
  )
  let offset = @forge.transform(@forge.vec(0.4, 0.2, 0), yaw=90, scale=0.5)
  @forge.register(
    book,
    component("demo/paired@1", (c, _) => {
      let binding = c.bind("demo/unit@1")
      let base = c.mix(
        "first",
        "demo/slots@1",
        Rect({ width: 3, depth: 2, }),
        [(binding, 1.0)],
        reserve=@forge.footprint(size=@forge.vec(2, 1, 2)),
        frame=@forge.at(4, 0, 0),
        keep=(t, _) => t.position.x > 4,
        vary=(_, _, _) => (0.6, {}),
      )
      let second = binding.follow("second", base, offset~)
      let third = binding.follow("third", base)
      c.part(
        @forge.footprint(),
        children=base.items + second.items + third.items,
      )
    }),
  )
  let root = @forge.Runtime::new(book).run("row", "demo/paired@1", {}, 42)
  assert_eq(calls, 1)
  assert_eq(draws, 0)
  assert_eq(root.children.length(), 3)
  let children = root.children
  assert_eq(children[1].path, "row/second/key")
  assert_eq(children[2].pose.position, @forge.vec(5, 0, 0))
  assert_eq(children[2].pose.scale, 1.0)
  assert_eq(children[0].pose.scale, 0.6)
  assert_eq(children[1].pose, children[2].pose.compose(offset))
  let doc : Json = {
    "format": 1,
    "seed": 1,
    "assets": [{ "id": "u", "source": "demo/unit@1" }],
    "scene": [
      {
        "id": "main",
        "asset": "u",
        "rule": "demo/slots@1",
        "width": 3,
        "depth": 2,
      },
      { "id": "follow", "asset": "u", "follow": "main" },
      { "id": "extra", "asset": "u", "follow": "main" },
    ],
  }
  let scene = @recipe.build(doc, book)
  assert_eq(scene.count(), 6)
  assert_eq(calls, 2)
  assert_eq(draws, 0)
  ignore(scene.mesh())
  assert_eq(draws, 6)
}

///|
test "SDK rejects overshoot even on an empty source, foreign calls and edited descendants" {
  let book = @project.catalog()
  let mut captured : @forge.Batch? = None
  @forge.register(
    book,
    component("demo/lead@1", (c, _) => {
      let base = c
        .bind("forge/brick@1.0.0")
        .arrange("lead", "forge/pave@1.0.0", Rect({ width: 0, depth: 0, }))
      captured = Some(base)
      ignore(
        c
        .bind("forge/brick@1.0.0")
        .follow("over", base, offset=@forge.at(0.01, 0, 0)),
      )
      c.part(@forge.footprint())
    }),
  )
  @forge.register(
    book,
    component("demo/foreign@1", (c, _) => {
      let other = c.bind("forge/brick@1.0.0").follow("other", captured.unwrap())
      c.part(@forge.footprint(), children=other.items)
    }),
  )
  @forge.register(
    book,
    component("demo/wrapped@1", (c, _) => {
      c.part(@forge.footprint(size=@forge.vec(1, 1, 1)), children=[
        c.make("leaf", "forge/brick@1.0.0"),
      ])
    }),
  )
  @forge.register(
    book,
    component("demo/row@1", (c, _) => {
      let base = c
        .bind("forge/brick@1.0.0")
        .arrange(
          "lead",
          "forge/pave@1.0.0",
          Rect({ width: 1, depth: 1, }),
          reserve=@forge.footprint(size=@forge.vec(1, 1, 1)),
        )
      let other = c.bind("demo/wrapped@1").follow("wrap", base)
      c.part(@forge.footprint(), children=base.items + other.items)
    }),
  )
  let rt = @forge.Runtime::new(book, patch=(id, _) => {
    if id == "x/wrap/r0c0/leaf" {
      { "width": 2 }
    } else {
      Map([])
    }
  })
  fails_with(
    () => ignore(rt.run("x", "demo/lead@1", {}, 1)),
    "exceeds shared reservation",
  )
  fails_with(
    () => ignore(rt.run("x", "demo/foreign@1", {}, 1)),
    "batch belongs to another call",
  )
  fails_with(
    () => ignore(rt.run("x", "demo/row@1", {}, 1)),
    "leaf: layer exceeds shared reservation",
  )
}
