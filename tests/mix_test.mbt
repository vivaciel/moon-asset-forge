///|
test "nested mixed layout plans once and preserves sibling identities across edits" {
  let book = @project.catalog()
  @forge.register(
    book,
    component("demo/row@1", (c, _) => {
      let batch = c.mix(
        "tiles",
        "forge/pave@1.0.0",
        Rect({ width: 12, depth: 1, }),
        [
          (c.bind("forge/brick@1.0.0"), 3.0),
          (c.bind("forge/rounded-box@1"), 1.0),
        ],
        reserve=@forge.footprint(size=@forge.vec(1, 1, 1)),
      )
      c.part(@forge.footprint(size=@forge.vec(12, 1, 1)), children=batch.items)
    }),
  )
  @forge.register(
    book,
    component("demo/block@1", (c, _) => {
      c.part(@forge.footprint(), children=[c.make("row", "demo/row@1")])
    }),
  )
  let first = @forge.Runtime::new(book).run("block", "demo/block@1", {}, 42)
  let row = first.children[0].children
  assert_eq(row.length(), 12)
  assert_true(row.iter().any(p => p.source == "forge/rounded-box@1"))
  assert_true(row.iter().any(p => p.source == "forge/brick@1.0.0"))
  let changed = @forge.Runtime::new(book, patch=(id, _) => {
    if id == row[3].path {
      { "width": 0.75 }
    } else {
      Map([])
    }
  }).run("block", "demo/block@1", {}, 42)
  for i, a in row {
    let b = changed.children[0].children[i]
    assert_eq(a.path, "block/row/tiles/r0c" + i.to_string())
    assert_eq(a.pose, b.pose)
    assert_eq(a.source, b.source)
    assert_eq(a.seed, b.seed)
    if i == 3 {
      assert_eq(b.bounds.box_size().x, 0.75)
    } else {
      assert_eq(a.config, b.config)
    }
  }
  let bad = @forge.Runtime::new(book, patch=(id, _) => {
    if id == row[3].path {
      { "width": 1.1 }
    } else {
      Map([])
    }
  })
  fails_with(
    () => ignore(bad.run("block", "demo/block@1", {}, 42)),
    "r0c3: exceeds reservation",
  )
}

///|
test "mix custom selection and errors even before any slots fit" {
  let book = @project.catalog()
  for mode in ["ok", "index", "weight", "size"] {
    @forge.register(
      book,
      component("demo/" + mode + "@1", (c, _) => {
        let batch = c.mix(
          "flat",
          "forge/pave@1.0.0",
          Rect({ width: if mode == "size" { 0 } else { 2 }, depth: 1, }),
          [
            (
              c.bind("forge/brick@1.0.0"),
              if mode == "weight" {
                0.0
              } else {
                1.0
              },
            ),
            (c.bind("forge/rounded-box@1"), 1.0),
          ],
          reserve=@forge.footprint(
            size=@forge.vec(if mode == "size" { 0.1 } else { 1 }, 1, 1),
          ),
          pick=(slot, _) => {
            if mode == "index" {
              2
            } else if slot.key == "r0c0" {
              1
            } else {
              0
            }
          },
        )
        c.part(@forge.footprint(), children=batch.items)
      }),
    )
  }
  let rt = @forge.Runtime::new(book)
  let parts = rt.run("x", "demo/ok@1", {}, 4).children
  assert_eq(parts[0].source, "forge/rounded-box@1")
  assert_eq(parts[1].source, "forge/brick@1.0.0")
  fails_with(
    () => ignore(rt.run("x", "demo/index@1", {}, 4)),
    "invalid candidate index",
  )
  fails_with(
    () => ignore(rt.run("x", "demo/weight@1", {}, 4)),
    "invalid weight",
  )
  fails_with(
    () => ignore(rt.run("x", "demo/size@1", {}, 4)),
    "exceeds reservation",
  )
}
