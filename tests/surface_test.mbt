///|
fn close_vector(a : @forge.Vec, b : @forge.Vec) -> Unit raise {
  let d = a.plus(b.times(-1))
  assert_true(d.x.abs() + d.y.abs() + d.z.abs() < 1.0e-8)
}

///|
test "surface samples keep oblique V separate from the rigid socket frame" {
  let s = @forge.Surface::new((u, v) => {
    if u < 0 || u > 1 || v < 0 || v > 1 {
      raise @forge.Invalid("out-of-domain difference")
    }
    @forge.vec(2 * u + v, u * u + v, 4 * v)
  })
  for (u, v) in [(0.0, 0.0), (0.22, 0.37), (1.0, 1.0)] {
    let q = s.sample(u, v)
    close_vector(q.du, @forge.vec(2, 2 * u, 0).unit())
    close_vector(q.dv, @forge.vec(1, 1, 4).unit())
    close_vector(q.normal, @forge.vec(-8 * u, 8, 2 * u - 2).unit())
    let p = @forge.vec(2 * u + v, u * u + v, 4 * v)
    close_vector(q.frame.apply(@forge.vec(1, 0, 0)), p.plus(q.du))
    close_vector(q.frame.apply(@forge.vec(0, 1, 0)), p.plus(q.normal))
  }
  let m = @library.surface_mesh(s, [0, 0.22, 1], [0, 0.37, 0.9, 1])
  assert_eq(m.faces.length(), 12)
  assert_eq(m.vertices[4], s.sample(0.22, 0.37).frame.position)
}

///|
test "custom surface component drives lazy geometry, mounting, query and handoff" {
  let book = @library.catalog()
  let mut drawn = 0
  @forge.register(book, {
    id: "demo/skin@1",
    purpose: "oblique panel",
    tags: [],
    contract: "anchor at box base",
    fields: { "bend": @forge.field(Numeric(0.1, 3), 0.5, "rise") },
    algorithm: Component("tests/surface_test.mbt", (c, p) => {
      let bend = @forge.num(p, "bend")
      let s = @forge.Surface::new((u, v) => {
        @forge.vec(2 * u - 1, bend * u * v, 4 * v - 2)
      })
      c.part(@forge.footprint(size=@forge.vec(2, bend, 4)), surface=s, draw=() => {
        drawn += 1
        @library.surface_mesh(s, [0, 0.25, 1], [0, 0.75, 1], path=c.path)
      })
    }),
  })
  let data : Json = {
    "format": 1,
    "seed": 7,
    "assets": [
      { "id": "sheet", "source": "demo/skin@1" },
      {
        "id": "badge",
        "source": "forge/block@1",
        "params": { "size": [0.2, 0.1, 0.1] },
      },
    ],
    "scene": [
      {
        "id": "one",
        "asset": "badge",
        "mount": "body",
        "at": [0.25, 0.75],
        "orient": "surface",
      },
      { "id": "body", "asset": "sheet", "position": [0, 1, 0], "scale": 2 },
    ],
    "edits": [{ "id": "body", "asset": "sheet", "params": { "bend": 1.5 } }],
  }
  let scene = @recipe.build(data, book)
  guard scene.find("one", exact=true) is [Object(hit)] else {
    raise @forge.Invalid("missing badge")
  }
  let expected : Json = [-1, 1.5625, 2]
  assert_eq(hit["worldPosition"], expected)
  guard scene.surface_frames("body", [(0.25, 0.75)]) is Object(result) &&
    result.get("frames") is Some(Array([Object(frame)])) &&
    frame.get("world") is Some(Object(world)) else {
    raise @forge.Invalid("missing surface frame")
  }
  assert_eq(world["position"], expected)
  ignore(scene.layout())
  assert_eq(drawn, 0)
  assert_eq(scene.mesh().vertices[4], @forge.vec(-1, 1.5625, 2))
  assert_eq(drawn, 1)
  let target = @recipe.Project::new()
  let saved = target.save_construction(data, "patch@1", book)
  let empty = Json::empty_object()
  fails_with(
    () => ignore(target.use_construction(saved, empty, @library.catalog())),
    "demo/skin@1",
  )
  let (_, copy) = target.use_construction(saved, empty, book)
  assert_eq(copy.pack().manifest, scene.pack().manifest)
}

///|
test "surface sockets connect after edits and survive retessellation" {
  let rt = @forge.Runtime::new(@library.catalog())
  let p = rt.run("body", "forge/surface@1", { "lift": 1.2, "span": 6 }, 1)
  let q = rt.run(
    "body",
    "forge/surface@1",
    { "lift": 1.2, "span": 6, "stepsU": 5, "stepsV": 3 },
    1,
  )
  assert_eq(p.bounds.box_size(), @forge.vec(6, 1.28, 2))
  assert_eq(p.bounds.box_size(), q.bounds.box_size())
  assert_eq(p.socket("u1v1"), q.sample(1, 1).frame)
  assert_eq(p.sample(0.13, 0.77).frame, q.sample(0.13, 0.77).frame)
  let host = p.place(
    @forge.transform(@forge.vec(1, 2, 3), yaw=38, pitch=18, scale=2),
  )
  let target = host.socket("center")
  let pin = rt
    .run("pin", "forge/block@1", {}, 3)
    .with_socket("tip", @forge.at(0, 1, 0))
    .attach("tip", target, offset=@forge.at(0, 0.05, 0))
  close_vector(pin.socket("tip").position, target.apply(@forge.vec(0, 0.05, 0)))
}

///|
test "surface diagnostics reject degenerate functions, bad knots and invalid sides" {
  let flat = @forge.Surface::new((u, v) => @forge.vec(u, 0, v))
  fails_with(() => ignore(flat.sample(0, 1.1)), "[0,1]")
  fails_with(
    () => ignore(@library.surface_mesh(flat, [0, 0.25, 0.25, 1], [0, 1])),
    "increasing",
  )
  fails_with(
    () => ignore(@library.surface_mesh(flat, [0, 1], Array::make(130, 0.0))),
    "129",
  )
  let vertical = @forge.Surface::new((u, v) => @forge.vec(u, v, 0))
  assert_eq(
    @library.surface_mesh(vertical, [0, 1], [0, 1]).vertices.length(),
    4,
  )
  fails_with(
    () => ignore(@library.surface_mesh(vertical, [0, 1], [0, 1], thickness=0.2)),
    "upward",
  )
  let zero = @forge.Surface::new((_, v) => @forge.vec(0, 0, v))
  fails_with(
    () => ignore(zero.sample(0.5, 0.5)),
    "degenerate surface tangent U",
  )
  let folded = @forge.Surface::new((u, v) => @forge.vec(u * (1 - u), 0, v))
  fails_with(
    () => ignore(@library.surface_mesh(folded, [0, 1], [0, 1])),
    "triangle",
  )
  let bad = @forge.Surface::new((u, v) => @forge.vec(u, 0, v), tangents=(_, _) => {
    (@forge.vec(1, 0, 0), @forge.vec(2, 0, 0))
  })
  let book = @library.catalog()
  @forge.register(
    book,
    component("test/panel@1", (c, _) => c.part(@forge.footprint(), surface=bad)),
  )
  let data : Json = {
    "format": 1,
    "seed": 11,
    "assets": [
      { "id": "panel", "source": "test/panel@1" },
      { "id": "tip", "source": "forge/block@1" },
    ],
    "scene": [
      { "id": "hull", "asset": "panel" },
      {
        "id": "stud",
        "asset": "tip",
        "mount": "hull",
        "stations": [{ "key": "bow", "at": [0.1, 1] }],
      },
    ],
  }
  fails_with(
    () => ignore(@recipe.build(data, book)),
    "stud/bow.mount: hull [0.1,1]: parallel surface tangents",
  )
}
