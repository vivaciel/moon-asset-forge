///|
test "round pipe wall normals follow each 3D bend without changing geometry or caps" {
  let book = @library.catalog()
  let id = "forge/sweep@1"
  guard @recipe.shape_params(id, {
      "path": [[0, 0, 0], [0, 0.2, 0], [0.4, 0.2, 0], [0.4, 0.2, 0.2]],
      "diameter": 0.1,
      "bend": 0.2,
    })
    is Object(p) else {
    fail("pipe")
  }
  fn make() -> @forge.Part raise {
    @forge.Runtime::new(book).run("pipe", id, p, 1)
  }
  let old = make()
  assert_false(old.config.contains("smoothNormals"))
  assert_true(
    old.children.all(c => {
      !c.config.contains("smoothNormals") && c.normal is None
    }),
  )
  p["smoothNormals"] = true
  let pipe = make()
  assert_eq(pipe.sockets, old.sockets)
  assert_eq(pipe.bounds.size, old.bounds.size)
  for i, child in pipe.children {
    guard child.draw is Some(draw) && old.children[i].draw is Some(before) else {
      fail("pipe surfaces")
    }
    let flat = before()
    let mesh = draw()
    assert_eq(mesh.vertices, flat.vertices)
    assert_eq(mesh.faces, flat.faces)
    if child.slot == Some("face") {
      assert_true(child.normal is None)
      continue
    }
    guard child.normal is Some(normal) else { fail("pipe normals") }
    for start = 0; start < mesh.vertices.length(); start = start + 32 {
      let mut center = @forge.vec(0, 0, 0)
      for j in start..<(start + 32) {
        center = center.plus(mesh.vertices[j].times(1.0 / 32))
      }
      for j in start..<(start + 32) {
        let point = mesh.vertices[j]
        close_vector(normal(point).times(0.05), point.plus(center.times(-1)))
      }
    }
  }
}

///|
test "pipe shading is opt-in and rejects ambiguous cross sections and cap slots" {
  let book = @library.catalog()
  fn build(shape : Json) -> @recipe.Pack raise {
    @recipe.build({ "parts": { "p": shape } }, book).pack()
  }
  let p : @forge.Params = { "path": [[0, 0], [1, 0]], "diameter": 0.1 }
  let old = build(Json::object(p))
  assert_false(old.manifest.stringify().contains("smoothNormals"))
  p["smoothNormals"] = false
  assert_eq(build(Json::object(p)).meshes, old.meshes)
  p["smoothNormals"] = true
  let smooth = build(Json::object(p))
  assert_eq(smooth.meshes.length(), 2)
  assert_eq(smooth.meshes.keys().filter(k => old.meshes.contains(k)).count(), 1)
  for value in ([null, 1, "true"] : Array[Json]) {
    p["smoothNormals"] = value
    fails_with(() => ignore(build(Json::object(p))), "smoothNormals")
  }
  p["smoothNormals"] = true
  p["bands"] = Json::array(Array::make(32, "face"))
  fails_with(() => ignore(build(Json::object(p))), "face")
  // A closed loop has no caps. Both custom wall bands, including the
  // one named face, can use the shared radial normals across the seam.
  p["bands"] = Json::array(
    Array::makei(32, i => if i < 16 { "face" } else { "rim" }),
  )
  p["path"] = [[0, 0], [1, 0], [1, 1], [0, 1], [0, 0]]
  assert_eq(build(Json::object(p)).meshes.length(), 2)
  p.remove("bands")
  p["path"] = [[0, 0], [1, 0]]
  p["stations"] = [
    { "at": 0, "profile": "main" },
    { "at": 1, "profile": "main", "scale": 2 },
  ]
  fails_with(() => ignore(build(Json::object(p))), "smoothNormals")
  p.remove("stations")
  p.remove("diameter")
  p["width"] = 0.2
  p["depth"] = 0.3
  fails_with(() => ignore(build(Json::object(p))), "smoothNormals")
}

///|
test "ported profile: cubic guide, two material bands and the same whole SDK topology" {
  let book = @library.catalog()
  let input : @forge.Params = {
    "path": [[0, 0, 0], [0, 0, 1], [1, 0, 1], [1, 0, 2]],
    "steps": 10,
    "bezier": true,
    "profiles": { "a": [[-0.1, -0.05], [0.1, -0.05], [0, 0.06]] },
    "stations": [
      { "at": 0, "profile": "a" },
      { "at": 1, "profile": "a", "scale": 0.75 },
    ],
  }
  let item = @forge.Runtime::new(book).run("test", "forge/sweep@1", input, 7)
  let path = [
    @forge.vec(0, 0, 0),
    @forge.vec(0, 0, 1),
    @forge.vec(1, 0, 1),
    @forge.vec(1, 0, 2),
  ]
  let sections = { "a": [(-0.1, -0.05), (0.1, -0.05), (0.0, 0.06)] }
  let stations = [(0.0, "a", 1.0), (1.0, "a", 0.75)]
  let all = @library.sweep(
    path,
    profiles=sections,
    stations~,
    bezier=true,
    steps=10,
  )
  assert_eq(all.vertices.length(), 33)
  assert_eq(all.faces.length(), 62)
  assert_true(item.draw is None && item.children.length() == 2)
  let mut count = 0
  for child in item.children {
    guard child.slot is Some(region) && child.draw is Some(draw) else {
      raise @forge.Invalid("expected a material band")
    }
    let mesh = draw()
    let equivalent = @library.sweep(
      path,
      profiles=sections,
      stations~,
      bezier=true,
      steps=10,
      region~,
    )
    assert_true(
      equivalent.vertices == mesh.vertices && equivalent.faces == mesh.faces,
    )
    count += mesh.faces.length()
  }
  assert_eq(count, all.faces.length())
  let start = item.socket("start").position
  let end = item.socket("end").position
  assert_true(end.plus(start.times(-1)) == @forge.vec(1, 0, 2))
  let upright = @library.sweep(
    [@forge.vec(0, 0, 0), @forge.vec(0, 1, 0)],
    profiles=sections,
    stations~,
    steps=1,
    up=@forge.vec(0, 0, 1),
  )
  assert_eq(upright.faces.length(), 8)
}

///|
test "guide samples follow the anchor and can drive arbitrary SDK composition" {
  let book = @library.catalog()
  let runtime = @forge.Runtime::new(book)
  let part = runtime.run(
    "b",
    "forge/sweep@1",
    { "path": [[0, 0, 0], [0, 0, -1], [0, 0, -4]] },
    4,
  )
  let first = part.frame(0)
  let last = part.frame(1)
  assert_eq(first.position, part.socket("start").position)
  assert_eq(last.position, part.socket("end").position)
  let p = part.frame(0.25)
  assert_true((p.position.z - 1).abs() < 1.0e-9)
  let other = runtime.run("other", "forge/block@1", {}, 5).place(p)
  assert_true(other.pose.apply(@forge.vec(0, 0, 1)).z.abs() < 1.0e-9)
}

///|
test "station batches sample a registered guide through the public part API" {
  let book = @library.catalog()
  @forge.register(book, {
    id: "demo/guide@1",
    purpose: "linear provider",
    tags: [],
    contract: "local",
    fields: Map([]),
    algorithm: Component("test", (call, _) => {
      call.part(@forge.footprint(size=@forge.vec(1, 1, 4)), guide=at => {
        @forge.at(0, 0.5, at * 4 - 2)
      })
    }),
  })
  let input : Json = {
    "format": 1,
    "seed": 2,
    "assets": [
      { "id": "bar", "source": "demo/guide@1" },
      {
        "id": "tip",
        "source": "forge/block@1",
        "params": { "size": [0.25, 0.25, 0.25] },
      },
    ],
    "scene": [
      {
        "id": "row",
        "mount": "rail",
        "asset": "tip",
        "pin": "top",
        "stations": { "count": 3 },
      },
      {
        "id": "named",
        "mount": "rail",
        "asset": "tip",
        "stations": [{ "key": "a", "at": 0.75 }],
      },
      { "id": "rail", "asset": "bar", "scale": 2 },
    ],
  }
  let scene = @recipe.build(input, book)
  assert_eq(scene.count(), 5)
  for
    (key, expected) in (
      [
        ("row/s0", [0, 0.5, -4]),
        ("row/s0.5", [0, 0.5, 0]),
        ("row/s1", [0, 0.5, 4]),
        ("named/a", [0, 1, 2]),
      ] : Array[(String, Json)]) {
    guard scene.find(key, exact=true) is [Object(m)] else {
      raise @forge.Invalid(key)
    }
    assert_eq(m["worldPosition"], expected)
  }
}
