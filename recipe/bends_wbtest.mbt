///|
fn bend_near(actual : @forge.Vec, expected : @forge.Vec) -> Unit raise {
  let d = actual.plus(expected.times(-1))
  assert_true(d.x.abs() + d.y.abs() + d.z.abs() < 1.0e-8)
}

///|
test "pipe sketches and full sweep params share the same guide and circular profile" {
  let book = @library.catalog()
  let shape : Json = {
    "path": [[0, 0, 0], [0, 1, 0], [2, 1, 0]],
    "diameter": 0.2,
    "bend": 0.25,
    "up": [0, 0, 1],
  }
  let sketch = build({ "parts": { "p": shape } }, book)
  let full = build(
    {
      "format": 1,
      "seed": 42,
      "assets": [{ "id": "p", "source": "forge/sweep@1", "params": shape }],
      "scene": [{ "id": "p", "asset": "p", "align": "drawing" }],
    },
    book,
  )
  assert_eq(sketch.layout(), full.layout())
  let p = sketch.siblings["p"].config
  let profile = arr(params(p, "profiles", "p"), "main", "p")
  assert_eq(profile.length(), 32)
  for point in profile {
    guard point is Array([Number(x, ..), Number(y, ..)]) else {
      fail("profile")
    }
    assert_true((x * x + y * y - 0.01).abs() < 1.0e-10)
  }
  let path = arr(p, "path", "p")
  assert_eq(path.length(), 10)
  assert_eq(path[0], [0, 0, 0])
  assert_eq(path[3], [0, 0.75, 0])
  assert_eq(path[6], [0.25, 1, 0])
  assert_eq(path[9], [2, 1, 0])
  // Both sides of each join share the tangent. Neither straight run bows.
  for i in [0, 1, 2, 3, 4] {
    assert_eq(@forge.vector(path[i], "in", -3, 3).x, 0.0)
  }
  for i in [5, 6, 7, 8, 9] {
    assert_eq(@forge.vector(path[i], "out", -3, 3).y, 1.0)
  }
  assert_true(sketch.mesh().faces.length() > 0)
  let straight = build(
    { "parts": { "p": { "path": [[0, 0], [1, 0]], "diameter": 0.1 } } },
    book,
  )
  assert_eq(straight.mesh().faces.length(), 32 * 2 + 30 * 2)
}

///|
test "consecutive 3D bends can touch each other and both ends, including a borrowed path" {
  let scene = build(
    {
      "parts": {
        "sleeve": { "path": "pipe", "diameter": 0.12 },
        "pipe": {
          "path": [[0, 0, 0], [0, 0.2, 0], [0.4, 0.2, 0], [0.4, 0.2, 0.2]],
          "diameter": 0.1,
          "bend": 0.2,
        },
        "joint": { "mount": "pipe", "at": 0.5, "size": [0.1, 0.1, 0.1] },
      },
    },
    @library.catalog(),
  )
  for id in ["pipe", "sleeve"] {
    let node = scene.siblings[id]
    guard node.part is Some(part) else { fail("pipe part") }
    assert_eq(arr(node.config, "path", id).length(), 7)
    bend_near(
      node.world.apply(part.frame(0).position),
      part.socket("start").position,
    )
    bend_near(
      node.world.apply(part.frame(1).position),
      part.socket("end").position,
    )
    bend_near(node.world.apply(part.frame(0).position), @forge.vec(0, 0, 0))
    bend_near(
      node.world.apply(part.frame(0.5).position),
      @forge.vec(0.2, 0.2, 0),
    )
    bend_near(
      node.world.apply(part.frame(1).position),
      @forge.vec(0.4, 0.2, 0.2),
    )
  }
  guard scene.find("joint", exact=true) is [Object(joint)] else {
    fail("joint")
  }
  bend_near(
    @forge.vector(joint["worldPosition"], "joint", -1, 1),
    @forge.vec(0.2, 0.2, 0),
  )
  assert_true(scene.mesh().faces.length() > 0)
}

///|
test "obtuse turn splits at the circular mid-point and preserves the oblique exit" {
  let p = obj(
    shape_params("forge/sweep@1", {
      "path": [[0, 0], [1, 0], [0.7, 0.4]],
      "diameter": 0.1,
      "bend": 0.2,
    }),
    "p",
    "",
  )
  let path = arr(p, "path", "p")
  assert_eq(path.length(), 13)
  fn sample(i : Int32) -> @forge.Vec raise {
    @forge.vector(path[i], "path", -2, 2)
  }
  bend_near(sample(3), @forge.vec(0.6, 0, 0))
  bend_near(
    sample(6),
    @forge.vec(0.6 + 0.4 / 5.0.sqrt(), 0.2 - 0.2 / 5.0.sqrt(), 0),
  )
  bend_near(sample(9), @forge.vec(0.76, 0.32, 0))
  bend_near(sample(12), @forge.vec(0.7, 0.4, 0))
  let part = @forge.Runtime::new(@library.catalog()).run(
    "p", "forge/sweep@1", p, 1,
  )
  let end = part.frame(1)
  bend_near(
    end.apply(@forge.vec(0, 0, 1)).plus(end.position.times(-1)),
    @forge.vec(-0.6, 0.8, 0),
  )
}

///|
test "pipe and duct search examples build and a project of the same name still wins" {
  let book = @library.catalog()
  let project = Project::new()
  for word in ["管道", "弯管", "弯头", "风道"] {
    let result = obj(project.discover_short(word, book), word, "")
    let input = result["example"]
    let scene = build(input, book)
    assert_true(scene.mesh().faces.length() > 0)
    if word != "风道" {
      assert_eq(
        scene.siblings["弯管"].config.get("smoothNormals"),
        Some(true),
      )
    }
    if word == "风道" {
      let parts = params(obj(input, "doc", ""), "parts", "doc")
      parts["风箱"] = {
        "size": [1, 0.6, 0.6],
        "at": "风道.end",
        "pin": "left",
      }
      let attached = build(input, book)
      bend_near(
        attached.siblings["风箱"].world.position,
        @forge.vec(2.3, 0.7, 0),
      )
    }
  }
  project.add(
    { "parts": { "弯管": { "size": [1, 1, 1] } } },
    "mine",
    "mine.json",
  )
  let picked = obj(project.discover_short("弯管", book), "search", "")
  assert_true(!picked.contains("example"))
}

///|
test "invalid diameters, conflicting curves and insufficient tangent runs report the authored field" {
  let book = @library.catalog()
  fn rejects(shape : Json, reason : String) -> Unit raise {
    try {
      ignore(build({ "parts": { "p": shape } }, book))
      fail("accepted " + shape.stringify())
    } catch {
      @forge.Invalid(msg) => assert_true(msg.contains(reason), msg~)
      err => raise err
    }
  }
  let path : Json = [[0, 0], [1, 0], [1, 1]]
  rejects({ "path": path, "diameter": 0 }, "diameter")
  rejects({ "path": path, "diameter": 0.1, "width": 0.2 }, "diameter")
  rejects({ "path": path, "diameter": 0.2, "bend": 0.1 }, "管半径")
  rejects({ "path": path, "width": 0.3, "depth": 0.2, "bend": 0.15 }, "半宽")
  rejects({ "path": path, "width": 0.1, "bend": 0 }, "bend")
  rejects({ "path": path, "width": 0.1, "bend": 1.2 }, "过大")
  rejects({ "path": path, "width": 0.1, "bend": 0.2, "smooth": true }, "smooth")
  rejects({ "path": path, "width": 0.1, "bend": 0.2, "bezier": true }, "bezier")
  rejects({ "arc": [1, 0, 90], "diameter": 0.1, "bend": 0.2 }, "arc")
  for
    (points, reason) in (
      [
        ([[0, 0], [1, 0], [1, 0.3], [2, 0.3]], "path[1] 到 path[2]"),
        ([[0, 0], [1, 0], [0.1, 0]], "折返"),
        ([[0, 0], [1, 0], [1, 0]], "重复点"),
        ([[0, 0], [1, 0], [0, 0]], "开放折线"),
      ] : Array[(Json, String)]) {
    rejects({ "path": points, "diameter": 0.1, "bend": 0.2 }, reason)
  }
}
