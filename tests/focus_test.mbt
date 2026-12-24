///|
test "focus SDK leaf replays its owner, does not export its siblings, guards outside motion" {
  let book = @project.catalog()
  let doc : Json = {
    "format": 1,
    "seed": 9,
    "assets": [
      { "id": "lamp", "source": "studio/lamp@1" },
      { "id": "unused", "source": "forge/block@1" },
    ],
    "scene": [
      {
        "id": "lit",
        "asset": "lamp",
        "position": [1, 2, 3],
        "yaw": 90,
        "scale": 2,
      },
    ],
    "edits": [
      {
        "id": "lit/shaft",
        "asset": "forge/lathe@1.0.0",
        "params": { "color": [10, 55, 140] },
      },
    ],
  }
  let scene = @recipe.build(doc, book)
  let id = "lit/shaft"
  let snapshot = scene.focus(doc, id)
  assert_false(snapshot.stringify().contains("unused"))
  let original = scene.isolate(id)
  assert_eq(original.count(), 1)
  assert_true(original.focus_edits() == { ".": {} })
  let (same, empty) = @recipe.preview_focus(snapshot, {}, book)
  assert_true(empty.is_empty())
  assert_true(original.focus_layout() == same.focus_layout())
  assert_eq(
    @recipe.export_obj(original.mesh()),
    @recipe.export_obj(same.mesh()),
  )
  let (preview, changes) = @recipe.preview_focus(
    snapshot,
    { ".": { "sides": 24 } },
    book,
  )
  let applied = @recipe.build(@recipe.merge_edits(doc, changes), book)
  scene.check_focus(applied, id)
  assert_true(preview.focus_layout() == applied.isolate(id).focus_layout())
  assert_true(preview.pack().meshes == applied.isolate(id).pack().meshes)
  assert_true(preview.pack().meshes != original.pack().meshes)
  assert_true(preview.focus_layout().stringify().contains("[10,55,140]"))
  fails_with(
    () => {
      ignore(@recipe.preview_focus(snapshot, { ".": { "height": 1.2 } }, book))
    },
    "outside selection",
  )
  fails_with(
    () => ignore(@recipe.preview_focus(snapshot, { "lit/glass": {} }, book)),
    "outside selection",
  )
  fails_with(
    () => {
      ignore(@recipe.preview_focus(snapshot, { ".": { "missing": 12 } }, book))
    },
    "missing",
  )
  fails_with(() => ignore(scene.focus(doc, "absent")), "missing instance")
}

///|
test "focus preserves refined root and nested mixed placements, including reserve and seed" {
  let book = @project.catalog()
  let doc : Json = {
    "format": 1,
    "seed": 396,
    "assets": [
      {
        "id": "plot",
        "source": "forge/block@1",
        "params": { "size": [4, 2, 3] },
      },
      {
        "id": "a",
        "source": "forge/block@1",
        "params": { "size": [0.8, 1, 0.9] },
      },
      {
        "id": "b",
        "source": "forge/block@1",
        "params": { "size": [0.6, 0.9, 0.7] },
      },
      {
        "id": "set",
        "size": [4, 2, 3],
        "children": [
          {
            "id": "slots",
            "rule": "forge/pave@1.0.0",
            "mix": [{ "asset": "a" }, { "asset": "b" }],
            "reserve": [1, 1, 1],
            "width": 4,
            "depth": 3,
            "position": [-2, 0, -1.5],
            "seed": 123,
          },
        ],
      },
    ],
    "scene": [
      { "id": "group", "asset": "plot", "position": [6, 3, 1], "yaw": 180 },
    ],
    "refine": [{ "asset": "plot", "use": "set" }],
  }
  let scene = @recipe.build(doc, book)
  let id = "group/slots/r0c0"
  let (all, _) = @recipe.preview_focus(scene.focus(doc, "group"), {}, book)
  assert_true(all.focus_layout() == scene.isolate("group").focus_layout())
  assert_true(all.focus_layout().stringify().contains("draftAsset"))
  let snapshot = scene.focus(doc, id)
  let (unit, changes) = @recipe.preview_focus(
    snapshot,
    { ".": { "size": [0.9, 0.95, 0.95] } },
    book,
  )
  let applied = @recipe.build(@recipe.merge_edits(doc, changes), book)
  scene.check_focus(applied, id)
  assert_true(unit.focus_layout() == applied.isolate(id).focus_layout())
  fails_with(
    () => {
      ignore(
        @recipe.preview_focus(snapshot, { ".": { "size": [1.1, 1, 1] } }, book),
      )
    },
    "reservation",
  )
}

///|
test "focus catches changed geometry of a parent with unchanged metadata" {
  let book = @project.catalog()
  let mut draws = 0
  @forge.register(
    book,
    component("demo/tint@1", (c, _) => {
      let child = c.make("sample", "forge/block@1")
      let color = @forge.vector(child.config["color"], "color", 0, 255)
      c.part(child.bounds, children=[child], draw=() => {
        draws += 1
        @library.box(@forge.vec(1, 1, 1), color)
      })
    }),
  )
  let doc : Json = {
    "format": 1,
    "seed": 2,
    "assets": [{ "id": "unit", "source": "demo/tint@1" }],
    "scene": [
      { "id": "demo", "asset": "unit" },
      { "id": "other", "asset": "unit", "position": [5, 0, 0] },
    ],
  }
  let scene = @recipe.build(doc, book)
  let patch : Json = { ".": { "color": [11, 22, 33] } }
  let draft = scene.focus_scope(doc, "demo/sample", patch, book, geometry=false)
  assert_eq(draws, 0)
  guard draft is Object(summary) else { fail("missing layout scope") }
  assert_true(summary["geometry"] == false && summary["complete"] == false)
  assert_true(summary["status"] == "keep")
  let result = scene.focus_scope(doc, "demo/sample", patch, book)
  assert_eq(draws, 2) // The other invocation was never drawn.
  guard result is Object(r) &&
    r.get("changes") is Some(Array(changes)) &&
    changes[0] is Object(parent) else {
    fail("missing impact")
  }
  assert_true(r["status"] == "expand" && r["scope"] == "demo")
  assert_true(r["complete"] == true && r["changed"] == 2)
  assert_true(parent["id"] == "demo" && parent["direct"] == false)
  assert_true(parent["fields"] == ["mesh"])
  assert_true(r["edit"] == { "sample": { "color": [11, 22, 33] } })
  fails_with(
    () => ignore(scene.focus_scope(doc, "demo/sample", { "other": {} }, book)),
    "outside selection",
  )

  fails_with(
    () => {
      ignore(
        @recipe.preview_focus(scene.focus(doc, "demo/sample"), patch, book),
      )
    },
    "geometry changed outside",
  )
  let (_, changes) = @recipe.preview_focus(
    scene.focus(doc, "demo"),
    { "sample": { "color": [11, 22, 33] } },
    book,
  )
  assert_eq(changes.length(), 1)
}
