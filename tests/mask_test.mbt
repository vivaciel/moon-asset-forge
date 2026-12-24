///|
test "mask maps the top left to +X columns and +Z rows, with per-cell stable draws" {
  let entry = @forge.lookup(@library.catalog(), "forge/mask@1", "test")
  let rect = @forge.Space::Rect({ width: 6, depth: 2, })
  let unit = @forge.footprint(radius=0.5)
  let mut hits = 0
  for seed in 0..<32 {
    let plan = entry.plan(
      rect,
      unit,
      { "grid": [[255, 0, 128], [0, 255, 0]] },
      seed,
      "pattern",
    )
    let slots = plan.placements
    assert_eq(slots[0].key, "r0c0")
    assert_eq(slots[0].pose, @forge.at(1, 0, 0.5))
    let last = slots[slots.length() - 1]
    assert_eq(last.key, "r1c1")
    assert_eq(last.pose, @forge.at(3, 0, 1.5))
    if @forge.sample(seed, "mask/r0c2") < 128.0 / 255 {
      hits += 1
      assert_eq(slots.length(), 3)
      assert_eq(slots[1].key, "r0c2")
      assert_eq(slots[1].pose, @forge.at(5, 0, 0.5))
    } else {
      assert_eq(slots.length(), 2)
    }
  }
  assert_true(hits > 0 && hits < 32)
  let full : Json = Json::array(
    Array::make(128, Json::array(Array::make(128, 255))),
  )
  let plan = entry.plan(
    Rect({ width: 128, depth: 128, }),
    unit,
    { "grid": full },
    0,
    "all",
  )
  assert_eq(plan.placements.length(), 16384)
  assert_eq(plan.placements[16383].key, "r127c127")
}

///|
test "nested mask edits preserve mixed neighbors, other instances and delayed geometry" {
  let book = @project.catalog()
  let mut draws = 0
  for name in ["demo/first@1", "demo/second@1"] {
    @forge.register(
      book,
      component(name, (c, _) => {
        let size = @forge.vec(1, 1, 1)
        c.part(@forge.footprint(size~), draw=() => {
          draws += 1
          @library.box(size, @forge.vec(50, 80, 130))
        })
      }),
    )
  }
  let doc : Json = {
    "format": 1,
    "seed": 42,
    "assets": [
      { "id": "first", "source": "demo/first@1" },
      { "id": "second", "source": "demo/second@1" },
      {
        "id": "board",
        "size": [8, 1, 1],
        "anchor": [4, 0, 0.5],
        "children": [
          {
            "id": "cells",
            "rule": "forge/mask@1",
            "width": 8,
            "depth": 1,
            "reserve": [1, 1, 1],
            "mix": [{ "asset": "first" }, { "asset": "second" }],
            "params": { "grid": [[255, 255, 255, 255, 255, 255, 255, 255]] },
          },
        ],
      },
    ],
    "scene": [
      { "id": "a", "asset": "board" },
      { "id": "b", "asset": "board", "position": [0, 0, 2] },
    ],
  }
  fn change(grid : Json) -> @recipe.Scene raise {
    let patch : Json = {
      "id": "a",
      "asset": "board",
      "params": { "rules": { "cells": { "grid": grid } } },
    }
    @recipe.build(@recipe.merge_edits(doc, [patch]), book)
  }
  let before = @recipe.build(doc, book)
  let after = change([[0, 255, 255, 255, 255, 255, 255, 255]])
  assert_eq(before.count(), 18)
  assert_eq(after.count(), 17)
  guard before.layout() is Object(x) &&
    x["instances"] is Array(old) &&
    after.layout() is Object(y) &&
    y["instances"] is Array(new_rows) else {
    raise @forge.Invalid("missing layout")
  }
  let table : Map[String, Json] = Map([])
  for row in new_rows {
    guard row is Object(m) && m["id"] is String(id) else {
      raise @forge.Invalid("missing instance ID")
    }
    table[id] = row
  }
  assert_false(table.contains("a/cells/r0c0"))
  let picked : Map[String, Bool] = Map([])
  for row in old {
    guard row is Object(m) &&
      m["id"] is String(id) &&
      m["asset"] is String(asset) else {
      raise @forge.Invalid("missing instance identity")
    }
    if id == "a" || id == "a/cells/r0c0" {
      continue
    }
    assert_eq(table.get(id), Some(row))
    if id.has_prefix("a/cells/") {
      picked[asset] = true
    }
  }
  assert_true(picked.contains("first") && picked.contains("second"))
  fails_with(() => ignore(change([[255], [1, 2]])), "rules.cells.grid[1]")
  assert_eq(draws, 0)
  assert_eq(after.mesh().faces.length(), 15 * 12)
  assert_eq(draws, 15)
}

///|
test "mask rejects invalid values, incompatible cells and unsupported spaces even on black" {
  let e = @forge.lookup(@library.catalog(), "forge/mask@1", "test")
  let area = @forge.Space::Rect({ width: 1, depth: 2, })
  let box = @forge.footprint(size=@forge.vec(1, 8, 2))
  let invalid : Array[Json] = [
    [],
    [[]],
    [1],
    [[-1]],
    [[256]],
    [[1.5]],
    [[true]],
    [[0], [0, 0]],
    Json::array(Array::make(129, [0])),
    Json::array([Json::array(Array::make(129, 0))]),
  ]
  for grid in invalid {
    fails_with(
      () => ignore(e.plan(area, box, { "grid": grid }, 0, "site")),
      "site.params.grid",
    )
  }
  let black : @forge.Params = { "grid": [[0]] }
  assert_eq(e.plan(area, box, black, 0, "site").placements.length(), 0)
  for
    unit in [
      @forge.footprint(),
      @forge.footprint(size=box.box_size(), radius=0.1),
    ] {
    fails_with(
      () => ignore(e.plan(area, unit, black, 0, "site")),
      "exactly one",
    )
  }
  for
    unit in [
      @forge.footprint(radius=0.51),
      @forge.footprint(size=@forge.vec(1, 1, 2.1)),
    ] {
    fails_with(
      () => ignore(e.plan(area, unit, black, 0, "site")),
      "exceeds cell",
    )
  }
  for
    space in [
      @forge.Space::Point(@forge.at(0, 0, 0)),
      Rect({ width: 0, depth: 1, }),
      Rect({ width: 1, depth: 0, }),
    ] {
    fails_with(
      () => ignore(e.plan(space, box, black, 0, "site")),
      "positive width and depth",
    )
  }
}
