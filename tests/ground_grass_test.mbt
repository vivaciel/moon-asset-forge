///|
test "land.grass follows terrain cells and roads, without reserving placement space" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  let source : Json = {
    "format": 1,
    "seed": 811,
    "zones": {
      "width": 8,
      "depth": 4,
      "position": [-4, 3, -2],
      "rows": 1,
      "columns": 2,
    },
    "assets": [
      {
        "id": "tree",
        "source": "forge/tree@1.5.0",
        "params": { "height": 0.9, "radius": 0.4 },
      },
    ],
    "scene": [
      {
        "id": "trees",
        "asset": "tree",
        "slots": [{ "key": "oak", "position": [-2, 0, 1] }],
      },
    ],
    "land": {
      "terrain": [
        [0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8],
        [0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8],
        [0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8],
        [0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8],
        [0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8],
      ],
      "blocks": [[1, 1, 2, 2]],
      "roads": [{ "id": "main", "points": [[-3.5, -0.5], [3.5, -0.5]] }],
    },
  }
  guard source is Object(data) &&
    data["land"] is Object(land) &&
    data["zones"] is Object(zones) else {
    fail("source")
  }
  let original = project.world_plan(source, book)
  assert_eq(original.positions, 3)
  land["grass"] = false
  assert_eq(original.recipes, project.world_plan(source, book).recipes)
  land["grass"] = [[255, 0], [255, 255]]
  let result = project.world_plan(source, book)
  assert_eq(original.world, result.world)
  assert_eq(original.slots[0], result.slots[0])
  assert_true(result.positions > 100)
  let replay = project.world_plan(project.expand_land(source, book), book)
  assert_eq(result.slots, replay.slots)
  assert_eq(result.recipes, replay.recipes)
  fn covered(x : Double, z : Double) -> Bool raise {
    guard project.query_land(source, { "point": [x, z] }, book) is Object(m) &&
      m.get("grass") is Some(True) else {
      return false
    }
    true
  }
  assert_true(covered(-2, 1))
  assert_false(covered(1.5, 1.5))
  assert_false(covered(-2, -0.5))
  assert_false(covered(2, -1.5))
  let by_id = Map([])
  for slot in result.slots {
    guard slot is Object(item) && item["batch"] == "groundGrass" else {
      continue
    }
    guard item["id"] is String(id) &&
      item["world"] is Object(world) &&
      world["position"] is Array([Number(x, ..), Number(y, ..), Number(z, ..)]) else {
      fail("grass slot")
    }
    assert_false(by_id.contains(id))
    by_id[id] = (item["seed"], x, z, world["rotation"])
    let burial = 3.0 + (x + 4) * 0.1 - y
    assert_true(burial > 0 && burial < 0.04)
    assert_true(
      (x < 0 || z >= 0) && (z < -1 || z >= 0) && (x < 1 || x >= 2 || z < 1),
    )
  }
  let scene = @recipe.build(result.recipes["zones/r0c1.json"], book)
  assert_true(scene.mesh().faces.length() > 16)
  assert_true(scene.pack().meshes.length() <= 17)
  zones["columns"] = 1
  // Only owner, scale and the resulting burial depth may change.
  let mut checked = 0
  for slot in project.world_plan(source, book).slots {
    guard slot is Object(item) && item["batch"] == "groundGrass" else {
      continue
    }
    guard item["id"] is String(id) &&
      by_id.get(id) is Some(record) &&
      item["world"] is Object(world) &&
      world["position"] is Array([Number(x, ..), _, Number(z, ..)]) else {
      fail("missing grass after repartition")
    }
    assert_true(record == (item["seed"], x, z, world["rotation"]))
    checked += 1
  }
  assert_eq(checked, by_id.length())
}

///|
test "land.grass validates masks and protects its generated namespace and budgets" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  let source : Json = {
    "format": 1,
    "seed": 21,
    "zones": { "width": 4, "depth": 4, "rows": 1, "columns": 1 },
    "assets": [],
    "scene": [],
    "land": { "grass": true },
  }
  guard source is Object(data) &&
    data["land"] is Object(land) &&
    data["zones"] is Object(zones) else {
    fail("source")
  }
  let full = project.world_plan(source, book)
  assert_true(full.positions > 100)
  land["grass"] = [[255]]
  assert_eq(full.slots, project.world_plan(source, book).slots)
  land["grass"] = [[0]]
  assert_eq(project.world_plan(source, book).positions, 1)
  let invalid : Array[Json] = [
    [],
    [[0], [0, 1]],
    [[256]],
    "yes",
    [[255, 0, 255]],
  ]
  for bad in invalid {
    land["grass"] = bad
    fails_with(() => ignore(project.world_plan(source, book)), "land.grass")
  }
  land["grass"] = true
  data["assets"] = [{ "id": "groundGrass", "source": "forge/grass@1.1.0" }]
  fails_with(() => ignore(project.world_plan(source, book)), "reserves")
  data["assets"] = []
  zones["width"] = 1000
  zones["depth"] = 1000
  fails_with(() => ignore(project.world_plan(source, book)), "sampling budget")
}

///|
test "grass roots stay below the real terrain and tips remain above on steep slopes" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  let source : Json = {
    "format": 1,
    "seed": 811,
    "zones": { "width": 4, "depth": 2, "columns": 1, "rows": 1 },
    "assets": [],
    "scene": [],
    "land": { "terrain": [[0, 0.2, 1.8], [0, 0.2, 1.8]], "grass": true },
  }
  let plan = project.world_plan(source, book)
  let scene = @recipe.build(plan.recipes["zones/r0c0.json"], book)
  let ranges = []
  let mesh = scene.mesh(face_ranges=ranges)
  let mut start = 0
  let mut checked = 0
  for (end, id) in ranges {
    if id.has_prefix("groundGrass/") {
      let mut root = 1.0e6
      let mut tip = -1.0e6
      for i in start..<end {
        let (a, b, c) = mesh.faces[i]
        for index in [a, b, c] {
          root = root.min(mesh.vertices[index].y)
        }
      }
      for i in start..<end {
        let (a, b, c) = mesh.faces[i]
        for index in [a, b, c] {
          let p = mesh.vertices[index]
          let surface = if p.x <= 2 { 0.1 * p.x } else { 0.2 + 0.8 * (p.x - 2) }
          if p.y == root {
            assert_true(p.y <= surface + 1.0e-9)
          }
          tip = tip.max(p.y - surface)
        }
      }
      assert_true(tip > 0)
      checked += 1
    }
    start = end
  }
  assert_true(checked > 80)
  assert_eq(checked, plan.positions - 1)
}

///|
test "broad hillside uses pairs on moderate ground and single tufts near the steep edge" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  let input : Json = {
    "format": 1,
    "seed": 811,
    "zones": { "width": 18, "depth": 16, "columns": 1, "rows": 1 },
    "assets": [],
    "scene": [],
    "land": { "terrain": [[0, 2.25, 9], [0, 2.25, 9]], "grass": [[255, 0]] },
  }
  let plan = project.world_plan(input, book)
  let zone = plan.recipes["zones/r0c0.json"]
  let scene = @recipe.build(zone, book)
  let ranges = []
  let mesh = scene.mesh(face_ranges=ranges)
  let mut start = 0
  let mut pairs = 0
  let mut singles = 0
  for (end, id) in ranges {
    if id.has_prefix("groundGrass/") {
      // Even the last planted column can overhang the neighbouring
      // steep triangle. It must use the smaller of the two patches.
      let (a, _, _) = mesh.faces[start]
      let x = mesh.vertices[a].x
      if end - start == 16 {
        pairs += 1
        assert_true(x < 9)
      } else {
        singles += 1
        assert_eq(end - start, 8)
        assert_true(x > 8)
      }
    }
    start = end
  }
  assert_true(pairs > 2000 && singles > 0)
  assert_eq(pairs + singles, plan.positions - 1)
}

///|
fn grass_here(plan : Json, x : Double, z : Double) -> Bool raise {
  let row = @recipe.Project::new().query_land(
    plan,
    { "point": [x, z] },
    @project.catalog(),
  )
  guard row is Object(m) && m.get("grass") is Some(value) else {
    fail("expected grass")
  }
  value == true
}

///|
test "a water slab follows the true sloping bank, with dry grass inside the same cell" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  let plan : Json = {
    "format": 1,
    "seed": 47,
    "zones": {
      "width": 8,
      "depth": 4,
      "position": [0, 3, 0],
      "rows": 1,
      "columns": 1,
    },
    "land": {
      "terrain": [[-0.2, 0.2], [-0.2, 0.2]],
      "absolute": ["fill"],
      "grass": true,
    },
    "assets": [
      {
        "id": "plain",
        "source": "forge/brick@1.0.0",
        "params": { "width": 6, "height": 0.2, "depth": 3 },
      },
    ],
    "scene": [
      {
        "id": "fill",
        "asset": "plain",
        "slots": [{ "key": "a", "position": [4, 2.8, 2] }],
      },
    ],
  }
  let world = project.world_plan(plan, book)
  assert_false(grass_here(plan, 2, 2))
  assert_false(grass_here(plan, 4, 2))
  assert_true(grass_here(plan, 4.01, 2))
  assert_true(grass_here(plan, 0.9, 2))
  let scene = @recipe.build(world.recipes["zones/r0c0.json"], book)
  let ranges = []
  let mesh = scene.mesh(face_ranges=ranges)
  let mut start = 0
  let mut dry = 0
  for (end, id) in ranges {
    if id.has_prefix("groundGrass/") {
      for i in start..<end {
        let (a, b, c) = mesh.faces[i]
        for k in [a, b, c] {
          let p = mesh.vertices[k]
          if p.z >= 0.5 && p.z <= 3.5 && p.x >= 1 && p.x <= 7 {
            assert_true(p.x > 4)
            dry += 1
          }
        }
      }
    }
    start = end
  }
  assert_true(dry > 0)
}

///|
test "rotated edited base inside a compound leaves the courtyard and high roof alone" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  let plan : Json = {
    "format": 1,
    "seed": 911,
    "zones": { "width": 12, "depth": 6, "rows": 1, "columns": 2 },
    "land": { "grass": true },
    "assets": [
      {
        "id": "slab",
        "source": "forge/rounded-box@1",
        "params": { "width": 2, "depth": 1, "height": 0.1, "bevel": 0.02 },
      },
      {
        "id": "roof",
        "source": "forge/block@1",
        "params": { "size": [3, 0.2, 3] },
      },
      {
        "id": "compound",
        "size": [3.6, 2, 3.6],
        "children": [
          {
            "id": "foot",
            "asset": "slab",
            "reserve": [2, 0.1, 1],
            "slots": [{ "key": "base", "position": [0.5, 0, 0] }],
          },
          { "id": "top", "asset": "roof", "position": [0, 1.2, 0] },
        ],
      },
    ],
    "scene": [
      {
        "id": "town",
        "asset": "compound",
        "slots": [
          { "key": "a", "position": [3, 0, 3], "yaw": 90, "scale": 1.2 },
        ],
      },
    ],
  }
  guard plan is Object(data) else { fail("plan") }
  assert_false(grass_here(plan, 3, 1.5))
  assert_true(grass_here(plan, 4, 2.4))
  assert_true(grass_here(plan, 3, 4.2))
  let old = project.world_plan(plan, book)
  data["moves"] = [{ "id": "town/a", "offset": [6, 0, 0] }]
  let moved = project.world_plan(plan, book)
  assert_true(grass_here(plan, 3, 1.5))
  assert_false(grass_here(plan, 9, 1.5))
  assert_true(
    old.recipes["zones/r0c0.json"] != moved.recipes["zones/r0c0.json"],
  )
  let left = moved.recipes["zones/r0c0.json"]
  data["edits"] = [
    { "id": "town/a/foot/base", "asset": "slab", "params": { "width": 1 } },
  ]
  let edited = project.world_plan(plan, book)
  assert_eq(left, edited.recipes["zones/r0c0.json"])
  assert_true(grass_here(plan, 9, 1.5))
  assert_false(grass_here(plan, 9, 2.4))
  assert_true(edited.positions > moved.positions)
  let replay = project.world_plan(project.expand_land(plan, book), book)
  assert_eq(edited.slots, replay.slots)
  data["edits"] = [
    { "id": "town/a/foot/base", "asset": "slab", "params": { "width": 3 } },
  ]
  fails_with(
    () => ignore(project.world_plan(plan, book)),
    "exceeds reservation",
  )
  fails_with(() => ignore(grass_here(plan, 9, 2.4)), "exceeds reservation")
}

///|
test "no phantom grass holes from omitted solids, oversized reservations or cylinder corners" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  let plan : Json = {
    "format": 1,
    "seed": 811,
    "zones": { "width": 8, "depth": 4, "rows": 1, "columns": 1 },
    "land": { "grass": true, "omit": ["lost/b"] },
    "assets": [
      {
        "id": "pool",
        "source": "forge/lathe@1.0.0",
        "params": { "radius": 1.1, "height": 0.09 },
      },
      {
        "id": "ghost",
        "source": "forge/block@1",
        "params": { "size": [2, 0.2, 2] },
      },
    ],
    "scene": [
      {
        "id": "circle",
        "asset": "pool",
        "reserve": 1.9,
        "slots": [{ "key": "a", "position": [2, 0, 2] }],
      },
      {
        "id": "lost",
        "asset": "ghost",
        "slots": [{ "key": "b", "position": [6, 0, 2] }],
      },
    ],
  }
  assert_false(grass_here(plan, 2.6, 2.6))
  assert_true(grass_here(plan, 3, 3))
  assert_true(grass_here(plan, 6, 2))
  let result = project.world_plan(plan, book)
  guard plan is Object(data) && data["land"] is Object(land) else {
    fail("land")
  }
  land["omit"] = []
  let more = project.world_plan(plan, book)
  assert_true(result.positions > more.positions)
  assert_false(grass_here(plan, 6, 2))
}

///|
test "a flat extruded inlet leaves the concavity grassed and a raised copy casts no hole" {
  let project = @recipe.Project::new()
  let book = @project.catalog()
  let plan : Json = {
    "format": 1,
    "seed": 817,
    "zones": { "width": 8, "depth": 6, "rows": 1, "columns": 1 },
    "land": { "grass": true },
    "assets": [
      {
        "id": "shape",
        "source": "forge/sweep@1",
        "params": {
          "outline": [[-2, -2], [2, -2], [2, -1], [-1, -1], [-1, 2], [-2, 2]],
          "depth": 0.12,
        },
      },
    ],
    "scene": [
      {
        "id": "bank",
        "asset": "shape",
        "slots": [{ "key": "a", "position": [4, 0, 1], "pitch": 90 }],
      },
    ],
  }
  let low = project.world_plan(plan, book)
  assert_true(grass_here(plan, 4, 3))
  assert_false(grass_here(plan, 2.5, 3))
  assert_false(grass_here(plan, 4, 1.5))
  guard plan is Object(data) else { fail("plan") }
  data["moves"] = [{ "id": "bank/a", "offset": [0, 1, 0] }]
  let raised = project.world_plan(plan, book)
  assert_true(grass_here(plan, 2.5, 3))
  assert_true(raised.positions > low.positions)
  data.remove("moves")
  data["scene"] = []
  let empty = project.world_plan(plan, book)
  assert_eq(raised.slots[1:], empty.slots[:])
}
