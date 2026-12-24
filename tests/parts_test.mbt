///|
fn component(
  id : String,
  f : (@forge.Call, @forge.Params) -> @forge.Part raise,
) -> @forge.Entry {
  {
    id,
    purpose: "fixture",
    tags: [],
    contract: "fixture",
    fields: Map([]),
    algorithm: Component("tests/parts_test.mbt", f),
  }
}

///|
fn fails_with(f : () -> Unit raise, message : String) -> Unit raise {
  let result = try {
    f()
    "unexpected success"
  } catch {
    @forge.Invalid(msg) => msg
    err => raise err
  }
  assert_true(result.contains(message), msg=result)
}

///|
test "SDK composes lazy leaves and external parts without drawing" {
  let book = @project.catalog()
  let mut drawings = 0
  let b = @forge.footprint(size=@forge.vec(1, 1, 1))
  @forge.register(
    book,
    component("demo/probe@1", (c, _) => {
      c.part(b, draw=() => {
        drawings += 1
        @library.box(@forge.vec(1, 1, 1), @forge.vec(80, 60, 40))
      })
    }),
  )
  @forge.register(
    book,
    component("demo/ext@1", (c, _) => c.part(b, external=("kit/other", "1"))),
  )
  @forge.register(
    book,
    component("demo/set@1", (c, _) => {
      let batch = c
        .bind("demo/probe@1")
        .arrange("slots", "forge/pave@1.0.0", Rect({ width: 2, depth: 1, }))
      let items = batch.items.copy()
      items.push(c.make("asset", "demo/ext@1").place(@forge.at(3, 0, 0)))
      c.part(@forge.footprint(), children=items)
    }),
  )
  let doc : Json = {
    "format": 1,
    "seed": 1,
    "assets": [{ "id": "u", "source": "demo/set@1" }],
    "scene": [{ "id": "row", "asset": "u" }],
  }
  let scene = @recipe.build(doc, book)
  assert_eq(scene.count(), 4)
  assert_true(
    scene.layout().stringify(escape_slash=false).contains("kit/other"),
  )
  assert_eq(drawings, 0)
  fails_with(() => ignore(scene.mesh()), "row/asset")
  assert_eq(drawings, 2)
}

///|
test "connection uses inverse local frame including rotation translation and scale" {
  let source = @forge.transform(
    @forge.vec(2, 3, 1),
    pitch=27,
    yaw=18,
    scale=1.2,
  )
  let target = @forge.transform(@forge.vec(-1, 4, 2), yaw=90, scale=0.5)
  let offset = @forge.at(0, 1, 0)
  let rt = @forge.Runtime::new(@project.catalog())
  let p = rt
    .run("fixture", "forge/brick@1.0.0", {}, 3)
    .with_socket("hook", source)
  let connected = p.attach("hook", target, offset~).socket("hook")
  for v in [@forge.vec(0, 0, 0), @forge.vec(1, 2, 3), @forge.vec(-3, 2, 0)] {
    let diff = connected
      .apply(v)
      .plus(target.compose(offset).apply(v).times(-1))
    assert_true(diff.x.abs() + diff.y.abs() + diff.z.abs() < 1.0e-8)
  }
  fails_with(() => ignore(p.socket("missing")), "fixture: missing socket")
  fails_with(
    () => ignore(p.place(@forge.transform(@forge.vec(0, 0, 0), scale=0))),
    "fixture",
  )
}

///|
test "component recursion, duplicate children, dropped children, unknown fields" {
  let book = @project.catalog()
  @forge.register(
    book,
    component("demo/loop@1", (c, _) => c.make("again", "demo/loop@1")),
  )
  @forge.register(
    book,
    component("demo/drop@1", (c, _) => {
      ignore(c.make("first", "studio/lamp@1"))
      c.part(@forge.footprint())
    }),
  )
  @forge.register(
    book,
    component("demo/dup@1", (c, _) => {
      let a = c.make("a", "studio/lamp@1")
      c.part(@forge.footprint(), children=[a, a])
    }),
  )
  let rt = @forge.Runtime::new(book)
  fails_with(() => ignore(rt.run("start", "demo/loop@1", {}, 0)), "cycle")
  fails_with(
    () => ignore(rt.run("start", "demo/drop@1", {}, 0)),
    "missing from result",
  )
  fails_with(() => ignore(rt.run("start", "demo/dup@1", {}, 0)), "duplicate")
  fails_with(
    () => ignore(rt.run("start", "studio/lamp@1", { "height": 3 }, 0)),
    "start.params.height",
  )
}

///|
test "pack respects SDK material slots and normal validation" {
  let book = @project.catalog()
  let sample : Json = {
    "format": 1,
    "seed": 8,
    "assets": [{ "id": "a", "source": "studio/case@1" }],
    "scene": [{ "id": "item", "asset": "a" }],
  }
  let pack = @recipe.build(sample, book).pack(style={
    "materials": { "metal": { "metallic": 0.7 } },
    "slots": { "trim": { "material": "metal" } },
  })
  assert_true(pack.manifest.stringify().contains("\"material\":\"metal\""))
  @forge.register(
    book,
    component("demo/bad-normal@1", (c, _) => {
      c.part(
        @forge.footprint(),
        draw=() => @library.box(@forge.vec(1, 1, 1), @forge.vec(5, 6, 7)),
        normal=_ => @forge.vec(0, 0, 0),
      )
    }),
  )
  let bad : Json = {
    "format": 1,
    "seed": 8,
    "assets": [{ "id": "a", "source": "demo/bad-normal@1" }],
    "scene": [{ "id": "bad", "asset": "a" }],
  }
  fails_with(
    () => ignore(@recipe.build(bad, book).pack()),
    "bad: invalid normal",
  )
}
