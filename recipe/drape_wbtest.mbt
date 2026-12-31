///|
test "cloth search adds a reversible fold layer to the same hanging sketch" {
  let book = @library.catalog()
  let project = Project::new()
  fn cloth(word : String) -> Json raise {
    obj(project.discover_short(word, book), word, "")["example"]
  }
  let raw = cloth("布料")
  let input = cloth("褶皱")
  assert_eq(input, cloth("垂布"))
  let flat = build(raw, book)
  let draped = build(input, book)
  let before = flat.pack()
  assert_false(before.manifest.stringify().contains("folds"))
  assert_false(before.manifest.stringify().contains("foldDepth"))
  assert_false(before.manifest.stringify().contains("sag"))
  assert_true(before.meshes != draped.pack().meshes)
  guard flat.node("挂布").part is Some(a) &&
    draped.node("挂布").part is Some(b) else {
    fail("curtain")
  }
  assert_eq(b.config["folds"], 5)
  assert_eq(a.bounds.box_size(), b.bounds.box_size())
  for u in [0.0, 0.2, 0.5, 0.78, 1.0] {
    let rail = a.sample(u, 0)
    let hook = b.sample(u, 0)
    assert_eq(rail.frame.position, hook.frame.position)
    let diff = rail.normal.plus(hook.normal.times(-1))
    assert_true(diff.x.abs() + diff.y.abs() + diff.z.abs() < 1.0e-8)
  }
  assert_eq(b.sample(0.5, 1).frame.position, a.sample(0.5, 1).frame.position)
  assert_true((b.socket("u1v1").position.y + 1.08).abs() < 1.0e-9)
  let params = params(obj(input, "", ""), "parts", "")
  let piece = obj(params["挂布"], "挂布", "")
  piece["folds"] = 0
  let off = build(input, book)
  assert_eq(before.meshes, off.pack().meshes)
  assert_eq(export_obj(flat.mesh()), export_obj(off.mesh()))
  piece.remove("folds")
  assert_eq(raw, input)
}

///|
test "local drape edits move UV attachments and leave the shared original untouched" {
  let book = @library.catalog()
  let drawing : Json = {
    "parts": {
      "one": { "span": 1.2, "depth": 2.4, "pitch": 90, "folds": 4 },
      "two": { "asset": "one", "pitch": 90, "position": [2, 0, 0] },
      "clip": { "size": [0.02, 0.02, 0.02], "mount": "two", "at": [1, 1] },
    },
  }
  let recipe = obj(recipe_source(drawing), "", "")
  let original = build(Json::object(recipe), book)
  recipe["edits"] = [
    {
      "id": "two",
      "asset": "one",
      "params": { "folds": 7, "foldDepth": 0.14, "sag": 0.31 },
    },
  ]
  let changed = build(Json::object(recipe), book)
  let one = original.node("one")
  assert_true(original.same_instance(one, changed, changed.node("one")))
  let two = changed.node("two")
  assert_eq(two.world, original.node("two").world)
  assert_eq(two.config["folds"], 7)
  guard two.part is Some(sheet) else { fail("sheet") }
  let point = changed.node("clip").world.position
  assert_eq(point, two.world.apply(sheet.sample(1, 1).frame.position))
  assert_true(
    (point.y - original.node("clip").world.position.y - 0.19).abs() < 1.0e-8,
  )
}

///|
test "drape diagnoses invalid controls at layout and keeps the cloth inside its envelope" {
  let runtime = @forge.Runtime::new(@library.catalog())
  fn panel(p : @forge.Params) -> @forge.Part raise {
    runtime.run("cloth", "forge/surface@1", p, 0)
  }
  for
    (key, value) in (
      [
        ("folds", -1),
        ("folds", 2.5),
        ("folds", 13),
        ("foldDepth", null),
        ("foldDepth", -1),
        ("sag", 0.81),
        ("sag", "0.3"),
      ] : Array[(String, Json)]) {
    let input : @forge.Params = { "folds": 3 }
    input[key] = value
    try {
      ignore(panel(input))
      fail("invalid " + key)
    } catch {
      @forge.Invalid(msg) => assert_true(msg.contains(key), msg~)
      err => raise err
    }
  }
  let p : @forge.Params = {
    "folds": 12,
    "sag": 0.8,
    "foldDepth": 0.14,
    "taper": 0.95,
    "stepsV": 8,
  }
  let folded = panel(p)
  let bounds = folded.bounds.box_size()
  guard folded.draw is Some(draw) && folded.normal is Some(shade) else {
    fail("folds")
  }
  let mesh = draw()
  for q in mesh.vertices {
    assert_true(
      q.x.abs() <= bounds.x / 2 &&
      q.y >= 0 &&
      q.y <= bounds.y &&
      q.z.abs() <= bounds.z / 2,
    )
    assert_true(shade(q).finite())
  }
  let points = mesh.vertices
  for (a, b, c) in mesh.faces {
    let n = normal(points[a], points[b], points[c], "folds")
    for i in [a, b, c] {
      let q = shade(points[i])
      assert_true(n.x * q.x + n.y * q.y + n.z * q.z > 0)
    }
  }
  p["stepsV"] = 32
  let fine = panel(p)
  assert_eq(bounds, fine.bounds.box_size())
  assert_eq(folded.sample(0.4, 0.66).frame, fine.sample(0.4, 0.66).frame)
}
