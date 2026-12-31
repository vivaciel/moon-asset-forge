///|
/// A project rule can use the resolved transform, without recalculating
/// a single slot. The policy ID tracks this implementation and its limits.
fn lens_detail_v1(item : @recipe.DetailTarget) -> Json raise {
  if item.source != "forge/rounded-box@1" || item.world.position.x > 2 {
    return {}
  }
  assert_eq(item.counts["segments"], 4)
  { "params": { "segments": 2 } }
}

///|
fn detail_boxes() -> Json {
  {
    "format": 1,
    "seed": 19,
    "assets": [
      {
        "id": "box",
        "source": "forge/rounded-box@1",
        "params": { "segments": 4 },
      },
    ],
    "scene": [
      { "id": "first", "asset": "box" },
      { "id": "second", "asset": "box", "position": [1, 0, 0] },
      { "id": "third", "asset": "box", "position": [3, 0, 0] },
      { "id": "fourth", "asset": "box", "position": [4, 0, 0] },
    ],
    "edits": [
      { "id": "second", "asset": "box", "params": { "segments": 4 } },
      { "id": "third", "asset": "box", "params": { "color": [255, 20, 10] } },
    ],
  }
}

///|
fn detail_rows(result : @recipe.DetailResult) -> Array[@forge.Params] raise {
  guard result.pack.manifest is Object(doc) &&
    doc.get("instances") is Some(Array(rows)) else {
    fail("instances")
  }
  rows.map(v => {
    guard v is Object(row) else { fail("row") }
    row
  })
}

///|
test "detail rule changes only authorized counts and preserves edits and source" {
  let book = @project.catalog()
  let data = detail_boxes()
  let saved = data.stringify()
  let policy : Json = {
    "id": "lens@1",
    "sources": { "forge/rounded-box@1": { "params": { "segments": 3 } } },
    "assets": { "box": { "params": { "segments": 1 } } },
    "paths": { "fourth": { "keep": true } },
  }
  let near = @recipe.build(data, book).pack()
  let result = @recipe.detail_pack(
    data,
    book,
    policy,
    level="far",
    choose=lens_detail_v1,
  )
  let items = detail_rows(result)
  for i, value in ([2, 4, 1, 4] : Array[Json]) {
    guard items[i].get("params") is Some(Object(p)) else { fail("params") }
    assert_eq(p["segments"], value)
    if i == 2 {
      assert_eq(p["color"], [255, 20, 10])
    }
  }
  assert_eq(items[1]["mesh"], items[3]["mesh"])
  assert_true(items[1]["mesh"] != items[0]["mesh"])
  assert_eq(result.pack.meshes.length(), 3)
  guard result.report is Object(info) else { fail("report") }
  assert_eq(info["protected"], [{ "id": "second", "field": "segments" }])
  assert_eq(info["custom"], true)
  assert_eq(data.stringify(), saved)
  let restored = @recipe.detail_pack(data, book, policy, choose=_ => {
    fail("unexpected callback")
  })
  assert_eq(near.manifest.stringify(), restored.pack.manifest.stringify())
  assert_true(near.meshes == restored.pack.meshes)
  fails_with(
    () => {
      ignore(
        @recipe.detail_pack(data, book, policy, level="far", choose=_ => {
          "params": { "width": 1 },
        }),
      )
    },
    "first.params.width",
  )
}

///|
test "detail skips hidden draws, keeps named edit exceptions and external bindings" {
  let book = @project.catalog()
  let mut calls = 0
  @forge.register(
    book,
    component("custom/button@1", (c, _) => {
      let size = @forge.vec(1, 1, 1)
      c.part(@forge.footprint(size~), draw=() => {
        calls += 1
        @library.box(size, @forge.vec(120, 70, 10))
      })
    }),
  )
  let doc = repeated_probe("custom/button@1", ["gold", "hidden"])
  let style : Json = {
    "materials": { "special": { "metallic": 1 } },
    "paths": { "gold": { "material": "special" } },
  }
  let policy : Json = {
    "id": "buttons@1",
    "assets": { "probe": { "hide": true } },
  }
  let result = @recipe.detail_pack(doc, book, policy, level="far", style~)
  let items = detail_rows(result)
  assert_eq(calls, 1)
  assert_eq(items[0]["material"], "special")
  assert_true(items[0].contains("mesh"))
  assert_false(items[1].contains("mesh"))
  assert_eq(items[1]["material"], "default")
  fails_with(
    () => {
      ignore(
        @recipe.detail_pack(doc, book, policy, level="far", style={
          "assets": {
            "probe": { "external": "host/collection", "version": "2" },
          },
        }),
      )
    },
    "cannot hide external",
  )
  assert_eq(calls, 1)
  let near = @recipe.detail_pack(doc, book, policy, style~)
  assert_eq(near.pack.meshes.length(), 1)
  assert_eq(calls, 3)
}

///|
test "detail refuses a custom Count field that moves a socket or changes a child" {
  let book = @project.catalog()
  for change in ["socket", "pose", "bounds", "id", "parameter"] {
    let source = "demo/" + change + "@1"
    let entry = component(source, (c, args) => {
      let low = args["steps"] == 1
      let x = if low && change == "pose" { 0.1 } else { 0.0 }
      let name = if low && change == "id" { "replaced" } else { "fixed" }
      let paint : Json = if low && change == "parameter" {
        [100, 0, 0]
      } else {
        [0, 0, 0]
      }
      let child = c.make(name, "forge/rounded-box@1", args={ "color": paint })
      let width = if low && change == "bounds" { 2.0 } else { 3.0 }
      let height = if low && change == "socket" { 0.75 } else { 1.0 }
      c.part(
        @forge.footprint(size=@forge.vec(width, 1, 1)),
        children=[child.place(@forge.at(x, 0, 0))],
        sockets={ "hook": @forge.at(0, height, 0) },
      )
    })
    @forge.register(book, {
      ..entry,
      fields: { "steps": @forge.field(Count(1, 5), 4, "采样") },
    })
    let data = repeated_probe(source, ["part"])
    let policy : Json = {
      "id": "constraint@1",
      "assets": { "probe": { "params": { "steps": 1 } } },
    }
    let expected = match change {
      "id" => "part/fixed: detail changed instance identity"
      "parameter" => "unrelated parameter color"
      _ => "detail changed placement, footprint or socket"
    }
    fails_with(
      () => ignore(@recipe.detail_pack(data, book, policy, level="far")),
      expected,
    )
  }
}

///|
test "detail budget retry must never swallow invalid geometry" {
  let book = @project.catalog()
  @forge.register(
    book,
    component("demo/broken@1", (c, _) => {
      c.part(@forge.footprint(size=@forge.vec(1, 1, 1)), draw=() => {
        raise @forge.Invalid("invalid geometry: mesh budget exceeded")
      })
    }),
  )
  let data = repeated_probe("demo/broken@1", ["v"])
  let policy : Json = {
    "id": "retry@1",
    "onExceed": "far",
    "assets": { "probe": { "hide": true } },
  }
  fails_with(
    () => ignore(@recipe.detail_pack(data, book, policy)),
    "invalid geometry",
  )
}

///|
test "detail can retry the pack hard limit only when explicitly permitted" {
  let book = @project.catalog()
  let size = @forge.vec(1, 1, 1)
  let shared = @library.box(size, @forge.vec(10, 20, 30))
  while shared.vertices.length() < 1000 {
    shared.vertex(shared.vertices[0], shared.colors[0])
  }
  @forge.register(
    book,
    component("custom/heavy@1", (c, _) => {
      c.part(@forge.footprint(size~), draw=() => shared)
    }),
  )
  let data = repeated_probe(
    "custom/heavy@1",
    Array::makei(501, i => "v" + i.to_string()),
  )
  fails_with(
    () => ignore(@recipe.detail_pack(data, book, { "id": "strict@1" })),
    "v500: mesh budget exceeded",
  )
  let result = @recipe.detail_pack(data, book, {
    "id": "limit@1",
    "onExceed": "far",
    "assets": { "probe": { "hide": true } },
    "paths": { "v0": { "keep": true } },
  })
  assert_eq(detail_rows(result).length(), 501)
  assert_eq(result.pack.encoded, 1)
  assert_eq(result.pack.reused, 0)
  guard result.report is Object(info) else { fail("report") }
  assert_eq(info["downgraded"], true)
  assert_eq(info["level"], "far")
}

///|
test "a normalized detail policy is portable, preserves hero edits and never changes shape seeds" {
  let book = @project.catalog()
  let policy : Json = {
    "id": "distant@1",
    "assets": { "plant": { "params": { "detail": 0.14 } } },
    "paths": { "hero": { "keep": true } },
  }
  for source in ["forge/tree@1.5.0", "forge/rock@1", "forge/grass@1.1.0"] {
    let data : Json = {
      "format": 1,
      "seed": 517,
      "assets": [
        { "id": "plant", "source": source, "params": { "shapeSeed": 890 } },
      ],
      "scene": [
        { "asset": "plant", "id": "hero" },
        { "asset": "plant", "id": "other", "position": [4, 0, 0] },
        { "asset": "plant", "id": "exception", "position": [8, 0, 0] },
      ],
      "edits": [
        { "asset": "plant", "id": "exception", "params": { "detail": 0.94 } },
      ],
    }
    let near = detail_rows(@recipe.detail_pack(data, book, policy))
    let far = detail_rows(@recipe.detail_pack(data, book, policy, level="far"))
    assert_eq(near[0]["mesh"], near[1]["mesh"])
    assert_true(near[1]["mesh"] != far[1]["mesh"])
    for i, value in ([0.58, 0.14, 0.94] : Array[Json]) {
      guard far[i].get("params") is Some(Object(p)) else { fail("params") }
      assert_eq(p["detail"], value)
      assert_eq(p["shapeSeed"], 890)
      assert_eq(far[i]["seed"], near[i]["seed"])
      if i != 1 {
        assert_eq(near[i], far[i])
      }
    }
    for
      bad in (
        [{ "shapeSeed": 5 }, { "detail": 1.5 }, { "detail": -0.1 }] :
        Array[Json]) {
      fails_with(
        () => {
          ignore(
            @recipe.detail_pack(
              data,
              book,
              { "id": "bad@1", "assets": { "plant": { "params": bad } } },
              level="far",
            ),
          )
        },
        "params.",
      )
    }
  }
}
