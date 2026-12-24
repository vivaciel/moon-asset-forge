///|
fn refinement_case(target : Json, edits~ : Array[Json] = []) -> Json {
  {
    "format": 1,
    "seed": 73,
    "assets": [
      {
        "id": "plot",
        "source": "forge/block@1",
        "params": { "size": [1.2, 0.83, 0.95] },
      },
      target,
      {
        "id": "pole",
        "source": "forge/lathe@1.0.0",
        "params": { "height": 0.25, "radius": 0.07 },
      },
    ],
    "scene": [
      {
        "id": "slot",
        "asset": "plot",
        "yaw": 27,
        "scale": 0.6,
        "position": [1, 0, 1],
      },
    ],
    "refine": [{ "asset": "plot", "use": "kit" }],
    "edits": edits,
  }
}

///|
test "refinement uses the complete edited cylinder even under a rotated parent" {
  let book = @project.catalog()
  fn rod(pitch : Double, height : Double, y : Double) -> Unit raise {
    let kit : Json = {
      "id": "kit",
      "size": [1, 0.8, 0.9],
      "children": [
        { "id": "bar", "asset": "pole", "pitch": pitch, "position": [0, y, 0] },
      ],
    }
    let edit : Json = {
      "id": "slot/bar",
      "asset": "pole",
      "params": { "height": height },
    }
    ignore(@recipe.build(refinement_case(kit, edits=[edit]), book))
  }
  rod(0, 0.83, 0)
  rod(90, 0.47, 0.07)
  fails_with(() => rod(0, 20, 0), "child exceeds reservation slot/bar")
  fails_with(() => rod(90, 20, 0.07), "child exceeds reservation slot/bar")
  fails_with(() => rod(90, 0.3, 0.06), "child exceeds reservation slot/bar")
  fails_with(() => rod(45, 0.61, 0.08), "child exceeds reservation slot/bar")
  let case = @recipe.build(
    refinement_case({ "id": "kit", "source": "studio/case@1" }),
    book,
  )
  assert_true(case.count() > 10)
}

///|
test "refinement accepts measured trees, rejects oversize edits, unknown height and anchor changes" {
  let book = @project.catalog()
  let tree : Json = {
    "id": "kit",
    "source": "forge/tree@1.0.0",
    "params": { "height": 0.7, "radius": 0.4 },
  }
  let scene = @recipe.build(refinement_case(tree), book)
  assert_eq(scene.count(), 1)
  assert_true(scene.mesh().vertices.length() > 8)
  for patch in [{ "height": 0.9 }, { "radius": 0.5 }] {
    let edit : Json = { "id": "slot", "asset": "kit", "params": patch }
    fails_with(
      () => ignore(@recipe.build(refinement_case(tree, edits=[edit]), book)),
      "exceeds reservation",
    )
  }
  fn reject(kit : Json, msg : String) -> Unit raise {
    fails_with(
      () => ignore(@recipe.build(refinement_case(kit), book, draft=true)),
      msg,
    )
  }
  reject(
    { "id": "kit", "external": "demo/disc", "version": "1", "radius": 0.2 },
    "requires cylinder height",
  )
  reject(
    {
      "id": "kit",
      "external": "demo/box",
      "version": "1",
      "size": [1, 0.8, 0.8],
      "anchor": [0.01, 0, 0],
    },
    "changes anchor",
  )
  reject(
    {
      "id": "kit",
      "source": "forge/block@1",
      "params": { "size": [1, 0.9, 0.8] },
    },
    "exceeds reservation",
  )
  reject(
    {
      "id": "kit",
      "source": "forge/block@1",
      "params": { "size": [1, 0, 0.8] },
    },
    ".size",
  )
}

///|
fn refine_row(
  changes : Array[Json],
  draft~ : Bool = false,
) -> @recipe.Scene raise {
  let book = @project.catalog()
  @recipe.build(
    {
      "format": 1,
      "seed": 5,
      "assets": [
        {
          "id": "plot",
          "source": "forge/block@1",
          "params": { "size": [1, 1, 1] },
        },
        { "id": "kit", "source": "forge/brick@1.0.0" },
      ],
      "scene": [
        {
          "id": "row",
          "asset": "plot",
          "rule": "forge/pave@1.0.0",
          "width": 2,
          "depth": 1,
        },
      ],
      "refine": changes,
    },
    book,
    draft~,
  )
}

///|
test "class, exception retaining the proxy, stale and duplicate refinements" {
  let all : Json = { "asset": "plot", "use": "kit" }
  let one : Json = {
    "asset": "plot",
    "use": "plot",
    "id": "row/r0c0",
    "at": [0.5, 0, 0.5],
  }
  let after = refine_row([one, all])
  assert_eq(after.find("plot").length(), 2)
  assert_eq(after.find("kit").length(), 1)
  assert_eq(after.find("row/r0", exact=true).length(), 0)
  assert_eq(
    after.find("row/r0c0", exact=true),
    refine_row([]).find("row/r0c0", exact=true),
  )
  assert_eq(
    refine_row([all, one], draft=true).layout(),
    refine_row([]).layout(),
  )
  fails_with(() => ignore(refine_row([one])), "same asset")
  fails_with(() => ignore(refine_row([all, all])), "duplicate refinement")
  fails_with(() => ignore(refine_row([all, one, one])), "duplicate refinement")
  fails_with(
    () => ignore(refine_row([{ "asset": "kit", "use": "plot" }])),
    "no matching top-level placement",
  )
  fails_with(
    () => {
      ignore(refine_row([{ "asset": "plot", "use": "kit", "at": [0, 0, 0] }]))
    },
    "requires instance id",
  )
}

///|
test "range uses original anchors in 3D, includes its boundary and keeps exact exceptions" {
  fn near(center : Json, radius : Double) -> Json {
    {
      "asset": "plot",
      "use": "kit",
      "within": { "center": center, "radius": radius },
    }
  }
  let first : Json = { "id": "row/r0c0", "asset": "plot", "use": "kit" }
  let keep : Json = {
    "id": "row/r0c0",
    "asset": "plot",
    "use": "plot",
    "at": [0.5, 0, 0.5],
  }
  let region = near([0.5, 1, 0.5], 1.0)
  let original = refine_row([]).layout()
  assert_eq(refine_row([region]).layout(), refine_row([first]).layout())
  assert_eq(refine_row([region], draft=true).layout(), original)
  assert_eq(refine_row([near([0.5, 1, 0.5], 0.9)]).layout(), original)
  assert_eq(refine_row([region, keep]).layout(), original)
  assert_eq(refine_row([keep, region]).layout(), original)
  assert_eq(
    refine_row([first, near([1.5, 0, 0.5], 0.25)]).layout(),
    refine_row([{ "asset": "plot", "use": "kit" }]).layout(),
  )
  fails_with(() => ignore(refine_row([near([0, 0, 0], 0)])), ".within.radius")
  fails_with(() => ignore(refine_row([near([0, 0, 0], -1)])), ".within.radius")
  fails_with(() => ignore(refine_row([near([0, 0], 1)])), ".within.center")
  fails_with(
    () => {
      ignore(
        refine_row([
          { "id": "row/r0c1", "asset": "plot", "use": "kit", "within": {} },
        ]),
      )
    },
    "separate id",
  )
  fails_with(
    () => {
      ignore(
        refine_row([
          {
            "asset": "plot",
            "use": "kit",
            "within": { "center": [0, 0, 0], "radius": 1, "raduis": 1 },
          },
        ]),
      )
    },
    ".raduis",
  )
}

///|
test "zone-local range, kept edits, swaps and stale detailed children" {
  let book = @project.catalog()
  let raw = refinement_case({ "id": "kit", "source": "studio/case@1" })
  guard raw is Object(doc) else { fail("recipe") }
  doc.remove("refine")
  let range : Json = {
    "asset": "plot",
    "use": "kit",
    "within": { "center": [1, 0, 1], "radius": 0.2 },
  }
  let world = @recipe.World::new({
    "format": 1,
    "seed": 22,
    "zones": [
      {
        "id": "street",
        "recipe": "a.json",
        "width": 3,
        "depth": 3,
        "position": [14, 0, -40],
        "yaw": 90,
        "scale": 2,
        "refine": [range],
      },
    ],
  })
  let zone = world.zone("street")
  let live = zone.build(raw, book)
  assert_true(live.count() > 10)
  assert_eq(zone.build(raw, book, draft=true).count(), 1)
  let (changed, _) = live.swap(raw, "slot", { "use": "plot" })
  let after = zone.build(changed, book)
  live.check_swap(after, "slot")
  assert_eq(after.count(), 1)
  doc["refine"] = [range]
  doc["edits"] = [
    {
      "id": "slot/boss",
      "asset": "forge/lathe@1.0.0",
      "params": { "sides": 24 },
    },
  ]
  let detail = @recipe.build(raw, book)
  assert_eq(detail.find("slot/boss", exact=true).length(), 1)
  doc["refine"] = [
    {
      "asset": "plot",
      "use": "kit",
      "within": { "center": [10, 0, 0], "radius": 0.1 },
    },
  ]
  fails_with(
    () => ignore(@recipe.build(raw, book, draft=true)),
    "stale target slot/boss",
  )
}
