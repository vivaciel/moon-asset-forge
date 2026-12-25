///|
/// A multi-instance pack must give every node the same bytes as packing it
/// alone, even for algorithms that use a private scratch buffer.
fn checked_prototypes(scene : @recipe.Scene) -> Map[String, String] raise {
  let pack = scene.pack()
  guard pack.manifest is Object(doc) &&
    doc.get("instances") is Some(Array(rows)) else {
    fail("missing instances")
  }
  let by_id = Map([])
  for row in rows {
    guard row is Object(m) &&
      m.get("id") is Some(String(id)) &&
      m.get("mesh") is Some(String(key)) else {
      fail("missing node or mesh")
    }
    let solo = scene.isolate(id).pack()
    assert_eq(solo.meshes.length(), 1)
    assert_eq(solo.meshes.get(key), Some(pack.meshes[key]), msg=id)
    by_id[id] = key
  }
  by_id
}

///|
fn repeated_probe(source : String, keys : Array[String]) -> Json {
  {
    "format": 1,
    "seed": 37,
    "assets": [{ "id": "probe", "source": source }],
    "scene": keys.map(id => { "id": id, "asset": "probe" }),
  }
}

///|
test "pack distinguishes origin, mutable colours, winding and path-dependent shading" {
  let book = @library.catalog()
  let size = @forge.vec(1, 1, 1)
  let white = @forge.vec(255, 255, 255)
  let shared = @library.box(size, white)
  let first = shared.faces[0]
  shared.faces.push(first)
  let mut draws = 0
  let source = "demo/reuse@1"
  @forge.register(
    book,
    component(source, (c, _) => {
      let anchor = if c.path == "pivot" {
        @forge.vec(0.25, 0, 0)
      } else {
        @forge.vec(0, 0, 0)
      }
      let bounds = @forge.footprint(size~, anchor~)
      let draw : () -> @forge.Mesh raise = () => {
        draws += 1
        shared.colors[0] = if c.path == "ink" {
          @forge.vec(255, 0, 0)
        } else {
          white
        }
        let (a, b, d) = first
        shared.faces[0] = if c.path == "flip" { (a, d, b) } else { first }
        // The last face can change only the index stream, after all
        // positions, colours and normals have already been emitted.
        shared.faces[shared.faces.length() - 1] = if c.path == "indices" {
          shared.faces[1]
        } else {
          first
        }
        shared
      }
      match c.path {
        "up" => c.part(bounds, draw~, normal=_ => @forge.vec(0, 1, 0))
        "signed" => c.part(bounds, draw~, normal=_ => @forge.vec(-0.0, 1, 0))
        "down" => c.part(bounds, draw~, normal=_ => @forge.vec(0, -1, 0))
        _ => c.part(bounds, draw~)
      }
    }),
  )
  let ids = [
    "base", "ink", "flip", "pivot", "up", "down", "copy", "signed", "indices",
  ]
  let scene = @recipe.build(repeated_probe(source, ids), book)
  ignore(scene.layout())
  assert_eq(draws, 0)
  let keys = checked_prototypes(scene)
  assert_eq(draws, 2 * ids.length())
  assert_eq(keys["base"], keys["copy"])
  assert_true(keys["base"] != keys["indices"])
  assert_true(keys["up"] != keys["down"])
  assert_true(keys["base"] != keys["pivot"])
  assert_true(keys["base"] != keys["ink"])
  assert_true(keys["base"] != keys["flip"])
}

///|
test "pack must not trust the algorithm ID or ignore an invalid later draw" {
  let book = @library.catalog()
  let id = "forge/brick@1.0.0"
  let entry = book[id]
  guard entry.algorithm is Generator(measure, draw) else {
    fail("missing brick")
  }
  let data = repeated_probe(id, ["a", "b"])
  let mut calls = 0
  // Override only the implementation in this caller-owned catalog.
  book[id] = {
    ..entry,
    algorithm: Generator(measure, (p, s) => {
      calls += 1
      let m = draw(p, s)
      m.vertex(
        m.vertices[0],
        if calls == 4 {
          @forge.vec(256, 0, 0)
        } else {
          m.colors[0]
        },
      )
      if calls == 2 {
        m.faces[0] = (0, 1, 999)
      }
      m
    }),
  }
  let scene = @recipe.build(data, book)
  fails_with(() => ignore(scene.pack()), "b: invalid triangle index")
  assert_eq(calls, 2)
  // An invalid colour on an unreferenced vertex still fails, even
  // though its omission would leave the serialized prototype identical.
  fails_with(() => ignore(scene.pack()), "b: invalid position or RGB")
  // A failed pack must not poison a retry.
  assert_eq(scene.pack().meshes.length(), 1)
  assert_eq(calls, 6)
}

///|
test "pack separates real seed variation, a single edit and smooth normals" {
  let doc : Json = {
    "format": 1,
    "seed": 37,
    "assets": [
      {
        "id": "vary",
        "source": "forge/brick@1.0.0",
        "params": { "variation": 80 },
      },
      { "id": "round", "source": "forge/rounded-box@1" },
      {
        "id": "flat",
        "source": "forge/rounded-box@1",
        "params": { "smooth": false },
      },
    ],
    "scene": [
      { "id": "a", "asset": "vary" },
      { "id": "b", "asset": "vary" },
      { "id": "smooth", "asset": "round" },
      { "id": "edge", "asset": "flat" },
      { "id": "red", "asset": "round" },
      { "id": "copy", "asset": "round" },
    ],
    "edits": [
      { "id": "red", "asset": "round", "params": { "color": [255, 0, 0] } },
    ],
  }
  let scene = @recipe.build(doc, @library.catalog())
  let keys = checked_prototypes(scene)
  assert_true(keys["a"] != keys["b"])
  assert_true(keys["edge"] != keys["smooth"])
  assert_true(keys["red"] != keys["smooth"])
  assert_eq(keys["copy"], keys["smooth"])
  let styled = scene.pack(style={
    "materials": { "paint": {} },
    "paths": {
      "copy": { "material": "paint" },
      "red": { "external": "kit/red", "version": "1" },
    },
  })
  assert_eq(styled.reused, 1)
  assert_eq(styled.encoded, 4)
  assert_false(styled.meshes.contains(keys["red"]))
  guard styled.manifest is Object(m) &&
    m.get("instances") is Some(Array(rows)) &&
    rows[5] is Object(copy) else {
    fail("missing styled copy")
  }
  assert_true(copy.get("material") == Some("paint"))
  assert_true(copy.get("mesh") == Some(Json::string(keys["smooth"])))
}

///|
test "pack charges all raw vertices even if repeated prototypes only use eight" {
  let book = @library.catalog()
  let size = @forge.vec(1, 1, 1)
  let shared = @library.box(size, @forge.vec(1, 2, 3))
  while shared.vertices.length() < 1000 {
    shared.vertex(shared.vertices[0], shared.colors[0])
  }
  let id = "demo/budget@1"
  @forge.register(
    book,
    component(id, (c, _) => c.part(@forge.footprint(size~), draw=() => shared)),
  )
  let data = repeated_probe(id, Array::makei(501, i => "p" + i.to_string()))
  let scene = @recipe.build(data, book)
  fails_with(() => ignore(scene.pack()), "p500: mesh budget exceeded")
}

///|
test "pack charges every repeated face" {
  let book = @library.catalog()
  let size = @forge.vec(1, 1, 1)
  let shared = @library.box(size, @forge.vec(1, 2, 3))
  while shared.faces.length() < 1000 {
    shared.faces.push(shared.faces[0])
  }
  let id = "demo/faceBudget@1"
  @forge.register(
    book,
    component(id, (c, _) => c.part(@forge.footprint(size~), draw=() => shared)),
  )
  let scene = @recipe.build(
    repeated_probe(id, Array::makei(1001, i => "p" + i.to_string())),
    book,
  )
  fails_with(() => ignore(scene.pack()), "p1000: mesh budget exceeded")
}

///|
test "pack falls back to byte comparison when reuse slots fill up" {
  let book = @library.catalog()
  let size = @forge.vec(1, 1, 1)
  let id = "demo/overflow@1"
  let count = 2050
  let mut draws = 0
  @forge.register(
    book,
    component(id, (c, _) => {
      let draw : () -> @forge.Mesh raise = () => {
        let i = draws % count
        draws += 1
        @library.box(
          size,
          @forge.vec((i / 256).to_double(), (i % 256).to_double(), 0),
        )
      }
      c.part(@forge.footprint(size~), draw~)
    }),
  )
  let data = repeated_probe(
    id,
    Array::makei(2 * count, i => "p" + i.to_string()),
  )
  let pack = @recipe.build(data, book).pack()
  assert_eq(draws, 2 * count)
  assert_eq(pack.meshes.length(), count)
  assert_eq(pack.encoded + pack.reused, draws)
  assert_true(pack.reused > 0 && pack.reused <= 2048)
}

///|
test "styled pack comparison rejects changes beyond selection and mismatched prototypes" {
  let scene = @recipe.build(
    repeated_probe("forge/rounded-box@1", ["a", "b"]),
    @library.catalog(),
  )
  let original = scene.pack()
  let styled = scene.pack(style={
    "materials": { "gold": { "metallic": 0.9 } },
    "paths": { "a": { "material": "gold" } },
  })
  let report = scene.pack_impact(scene, "a", original, styled)
  guard report is Object(summary) else { fail("missing comparison") }
  assert_true(
    summary["changed"] == 1 &&
    summary["unchanged"] == 1 &&
    summary["meshChanges"] == 0,
  )
  fails_with(
    () => ignore(scene.pack_impact(scene, "b", original, styled)),
    "outside selection",
  )
  for key, _ in original.meshes {
    styled.meshes[key] = "{}"
  }
  fails_with(
    () => ignore(scene.pack_impact(scene, "a", original, styled)),
    "content mismatch",
  )
}

///|
test "reuse checks the source and disjoint target set, preserving other fields" {
  let book = @library.catalog()
  let base = repeated_probe("forge/rounded-box@1", ["a", "b", "c"])
  let doc = @recipe.merge_edits(base, [
    { "id": "a", "asset": "probe", "params": { "color": [1, 2, 3] } },
    { "id": "b", "asset": "probe", "params": { "segments": 3 } },
    { "id": "c", "asset": "probe", "params": { "color": [3, 2, 1] } },
  ])
  let scene = @recipe.build(doc, book)
  guard scene.take("a") is Object(record) else { fail("no record") }
  let edit = record["edit"]
  let batch = scene.reuse(doc, doc, book, "a", edit, ["b", "c"])
  guard batch.report is Object(summary) && batch.copy is Some(copy) else {
    fail("no result")
  }
  assert_true(summary["applied"] == 1 && summary["conflicts"] == 1)
  let after = @recipe.build(copy, book)
  assert_true(
    after.take("b") is Object(b) &&
    b["edit"] == { ".": { "color": [1, 2, 3], "segments": 3 } },
  )
  assert_true(after.take("c") == scene.take("c"))
  fails_with(
    () => ignore(scene.reuse(doc, doc, book, "a", edit, ["b", "b"])),
    "overlapping",
  )
}

///|
test "kept recipe replays after its original project goes away" {
  let book = @library.catalog()
  let project = @recipe.Project::new()
  let doc = @recipe.merge_edits(
    repeated_probe("forge/rounded-box@1", ["unit", "other"]),
    [{ "id": "unit", "asset": "probe", "params": { "color": [3, 4, 5] } }],
  )
  let scene = @recipe.build(doc, book)
  let saved = project.keep(scene, doc, doc, "unit", book)
  let item = @recipe.Kept::open(saved, book)
  let empty : Json = { "format": 1, "seed": 34, "assets": [], "scene": [] }
  let placement : Json = { "id": "reused", "position": [1, 0, 0] }
  let result = item.place(@recipe.Project::new(), empty, placement, book)
  guard result.copy is Some(copy) else { fail("missing copy") }
  let placed = @recipe.build(copy, book)
  assert_eq(placed.count(), 1)
  assert_true(
    placed.take("reused") is Object(m) &&
    m["edit"] == { ".": { "color": [3, 4, 5] } },
  )
  let fresh = repeated_probe("forge/rounded-box@1", ["unit", "third"])
  let borrowed = @recipe.build(fresh, book).reuse(
    fresh,
    fresh,
    book,
    "unit",
    {},
    ["unit"],
    look=true,
    donor=item,
  )
  assert_true(borrowed.report is Object(m) && m["applied"] == 1)
}

///|
test "shelf replay tolerates last-bit geometry only with evidence and preserves real keys" {
  let book = @library.catalog()
  let source = "demo/portable@1"
  let mut width = 1.0
  let mut tilt = 0.0
  let mut red = 120.0
  let mut flip = false
  @forge.register(
    book,
    component(source, (c, _) => {
      let size = @forge.vec(1, 1, 1)
      c.part(@forge.footprint(size~), normal=_ => @forge.vec(tilt, 1, 0), draw=() => {
        let mesh = @library.box(
          @forge.vec(width, 1, 1),
          @forge.vec(red, 80, 40),
        )
        if flip {
          let (a, b, d) = mesh.faces[0]
          mesh.faces[0] = (a, d, b)
        }
        mesh
      })
    }),
  )
  let project = @recipe.Project::new()
  let doc = repeated_probe(source, ["unit"])
  let scene = @recipe.build(doc, book)
  let saved = project.keep(scene, doc, doc, "unit", book)
  guard saved is Object(record) &&
    record.get("meshChecksV1") is Some(Object(keys)) else {
    fail("missing replay checks")
  }
  assert_eq(keys.length(), 1)
  let snapshot = saved.stringify()
  let legacy = record.copy()
  legacy.remove("meshChecksV1")
  ignore(@recipe.Kept::open(Json::object(legacy), book))
  let original = scene.pack()
  width = 0.9999999999999999
  tilt = -3.9e-16
  let current = @recipe.build(doc, book).pack()
  assert_true(current.manifest != original.manifest)
  assert_true(current.meshes != original.meshes)
  ignore(@recipe.Kept::open(saved, book))
  assert_eq(saved.stringify(), snapshot)
  assert_eq(@recipe.build(doc, book).pack().meshes, current.meshes)
  fn rejected(data : Json) -> Unit raise {
    fails_with(
      () => ignore(@recipe.Kept::open(data, book)),
      "kept output changed",
    )
  }

  rejected(Json::object(legacy))
  width = 0.99999999
  rejected(saved)
  width = 1.0
  tilt = 1.0e-8
  rejected(saved)
  tilt = 0.0
  red = 120.00000000000001
  rejected(saved)
  red = 120.0
  flip = true
  rejected(saved)
}
