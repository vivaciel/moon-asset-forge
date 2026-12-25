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
