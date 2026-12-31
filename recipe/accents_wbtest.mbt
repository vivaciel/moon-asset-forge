///|
test "automatic collars reuse the original sketch, preserve its lamp and disappear in draft" {
  let book = @library.catalog()
  let project = Project::new()
  fn example(word : String) -> Json raise {
    obj(project.discover_short(word, book), word, "")["example"]
  }
  let raw = example("自由起形")
  let input = example("自动细化")
  let saved = copy_example(input)
  let original = build(raw, book)
  let finished = build(input, book)
  let draft = build(input, book, draft=true)
  assert_eq(input, saved)
  assert_eq(draft.layout(), original.layout())
  assert_eq(export_obj(draft.mesh()), export_obj(original.mesh()))
  assert_eq(finished.count(), original.count() + 2)
  for n in original.nodes {
    assert_true(original.same_instance(n, finished, finished.node(n.id)))
    assert_eq(original.mounts.get(n.id), finished.mounts.get(n.id))
  }
  assert_eq(
    original.frames("灯杆", [0, 1]),
    finished.frames("灯杆", [0, 1]),
  )
  let owner = finished.node("灯杆")
  guard owner.part is Some(p) else { fail("missing sweep") }
  for
    (id, at, sign) in [
      ("灯杆·起接头", 0.0, 1.0),
      ("灯杆·末接头", 1.0, -1.0),
    ] {
    let frame = owner.world.compose(p.frame(at))
    let tip = frame.inverse().compose(finished.node(id).world)
    let last = tip.apply(@forge.vec(0, 1, 0))
    assert_true(last.x.abs() + last.y.abs() < 1.0e-9)
    assert_true((last.z - tip.position.z - sign).abs() < 1.0e-9)
  }
}

///|
test "a transformed trim follows the smoothed cap, including a local redraw and an unrelated part" {
  let book = @library.catalog()
  let input : Json = {
    "accents": true,
    "parts": {
      "plate": {
        "outline": [[-0.6, 0], [0.6, 0], [0.3, 0.8], [-0.4, 1]],
        "smooth": true,
        "depth": 0.12,
        "position": [3, 2, 1],
        "yaw": 31,
        "pitch": 19,
        "scale": 2,
      },
      "spare": { "size": [0.1, 0.2, 0.3], "position": [9, 1, 0] },
    },
  }
  let scene = build(input, book)
  let patch : Json = { "outline": [[-1, -0.3], [1, 0], [0.3, 1], [-0.4, 0.8]] }
  guard scene.reshape(input, recipe_source(input), "plate", patch, book)
    is Some((copy, links)) else {
    fail("redraw")
  }
  assert_true(links.contains("plate·收边"))
  let changed = build(copy, book)
  assert_true(
    scene.same_instance(scene.node("spare"), changed, changed.node("spare")),
  )
  for s in [scene, changed] {
    let plate = s.node("plate")
    let edge = s.node("plate·收边")
    guard plate.part is Some(solid) && edge.part is Some(trim) else {
      fail("parts")
    }
    let cap = plate.world.compose(solid.frame(1))
    let profile = arr(
      params(plate.config, "profiles", "plate"),
      "main",
      "plate",
    )
    let path = arr(edge.config, "path", "edge")
    assert_eq(path.length(), profile.length() + 1)
    assert_eq(path[0], path[path.length() - 1])
    for i, row in profile {
      guard row is Array([x, y]) else { fail("profile") }
      assert_eq(path[i], [x, y, 0])
    }
    let expected = cap.apply(@forge.vector(path[0], "start", -1, 1))
    let actual = edge.world.apply(trim.frame(0).position)
    let d = actual.plus(expected.times(-1))
    assert_true(d.x.abs() + d.y.abs() + d.z.abs() < 1.0e-8)
  }
}

///|
test "authored replacements win and single-instance edits survive disabling, restoring and resizing" {
  let book = @library.catalog()
  let input : Json = {
    "accents": true,
    "parts": {
      "bar": { "path": [[0, 0], [1, 0]], "diameter": 0.04 },
      "bar·起接头": {
        "size": [0.08, 0.08, 0.08],
        "at": "bar.start",
        "pin": "center",
      },
      "loop": {
        "path": [[0, 0], [0, 1], [1, 1], [1, 0], [0, 0]],
        "width": 0.02,
        "steps": 1,
      },
    },
    "edits": [
      {
        "id": "bar·末接头",
        "asset": "bar·末接头",
        "params": { "color": "#AD6543" },
      },
    ],
  }
  let scene = build(input, book)
  assert_eq(scene.node_source(scene.node("bar·起接头")), "forge/block@1")
  assert_true(!scene.mounts.contains("loop·起接头"))
  let draft = build(input, book, draft=true)
  let off = obj(copy_example(input), "copy", "")
  off["accents"] = false
  assert_eq(draft.layout(), build(Json::object(off), book).layout())
  guard scene.reshape(
      input,
      recipe_source(input),
      "bar",
      { "accents": false },
      book,
    )
    is Some((disabled, _)) else {
    fail("disable")
  }
  let clean = build(disabled, book)
  assert_eq(clean.layout(), draft.layout())
  assert_eq(clean.count(), scene.count() - 1)
  guard clean.reshape(
      disabled,
      recipe_source(disabled),
      "bar",
      { "accents": true, "diameter": 0.06 },
      book,
    )
    is Some((again, _)) else {
    fail("enable")
  }
  let updated = build(again, book)
  let tip = updated.node("bar·末接头")
  assert_eq(tip.config["color"], [173, 101, 67])
  assert_true(
    @forge.num(tip.config, "radius") >
    @forge.num(scene.node(tip.id).config, "radius"),
  )
  assert_true(
    scene.same_instance(
      scene.node("bar·起接头"),
      updated,
      updated.node("bar·起接头"),
    ),
  )
}

///|
test "bad switches and unrelated stale edits remain errors" {
  let book = @library.catalog()
  fn reject(raw : Json, reason : String) -> Unit raise {
    try {
      ignore(build(raw, book))
      fail("accepted " + raw.stringify())
    } catch {
      @forge.Invalid(msg) => assert_true(msg.contains(reason), msg~)
      err => raise err
    }
  }
  reject(
    { "parts": { "a": { "size": [1, 1, 1] } }, "accents": "auto" },
    "sketch.accents",
  )
  reject(
    {
      "parts": { "a": { "width": 0.1, "path": [[0, 0], [1, 0]], "accents": 0 } },
      "accents": true,
    },
    "a.accents",
  )
  reject(
    {
      "parts": { "a": { "width": 0.1, "path": [[0, 0], [1, 0]] } },
      "accents": false,
      "edits": [
        {
          "id": "wrong/a·起接头",
          "asset": "a·起接头",
          "params": { "color": "#EEEEEE" },
        },
      ],
    },
    "wrong/a·起接头",
  )
}
