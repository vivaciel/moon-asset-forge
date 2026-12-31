///|
fn face_near(actual : @forge.Vec, expected : @forge.Vec) -> Unit raise {
  let d = actual.plus(expected.times(-1))
  assert_true(d.x.abs() + d.y.abs() + d.z.abs() < 1.0e-8)
}

///|
test "six box faces use bottom-centred bounds, outward normals and unmirrored UV axes" {
  let book = @library.catalog()
  let x = @forge.vec(1, 0, 0)
  let y = @forge.vec(0, 1, 0)
  let z = @forge.vec(0, 0, 1)
  for
    (face, point, du, normal, dv) in [
      ("front", @forge.vec(-1, 1.5, 4), x, z, y.times(-1)),
      ("back", @forge.vec(1, 1.5, -4), x.times(-1), z.times(-1), y.times(-1)),
      ("left", @forge.vec(-2, 1.5, -2), z, x.times(-1), y.times(-1)),
      ("right", @forge.vec(2, 1.5, 2), z.times(-1), x, y.times(-1)),
      ("top", @forge.vec(-1, 6, 2), x, y, z),
      ("bottom", @forge.vec(-1, 0, -2), x, y.times(-1), z.times(-1)),
    ] {
    let scene = build(
      {
        "parts": {
          "plate": {
            "size": [0.3, 0.05, 0.2],
            "mount": "box",
            "face": face,
            "at": [0.25, 0.75],
            "orient": "surface",
          },
          "box": { "size": [4, 6, 8] },
        },
      },
      book,
    )
    let t = scene.nodes[1].world
    face_near(t.position, point)
    face_near(t.apply(x), point.plus(du))
    face_near(t.apply(y), point.plus(normal))
    face_near(t.apply(z), point.plus(dv))
    assert_eq(
      params(scene.mounts, "plate", "scene")["face"],
      Json::string(face),
    )
  }
}

///|
test "full recipes use actual edited size, pose and scale with UV grids and named stations" {
  let book = @library.catalog()
  fn make(width : Double) -> Scene raise {
    build(
      {
        "format": 1,
        "seed": 7,
        "assets": [
          {
            "id": "box",
            "source": "forge/block@1",
            "params": { "size": [1, 1, 1] },
          },
          {
            "id": "mark",
            "source": "forge/block@1",
            "params": { "size": [0.1, 0.03, 0.12] },
          },
        ],
        "scene": [
          {
            "id": "grid",
            "asset": "mark",
            "mount": "host",
            "face": "front",
            "orient": "surface",
            "offset": [0, 0.1, 0],
            "stations": {
              "count": [2, 1],
              "from": [0.25, 0.3],
              "to": [0.75, 0.7],
            },
          },
          {
            "id": "host",
            "asset": "box",
            "position": [3, -2, 4],
            "yaw": 43,
            "pitch": -12,
            "roll": 7,
            "scale": 2,
          },
          { "id": "independent", "asset": "mark", "position": [10, 0, 0] },
          {
            "id": "named",
            "asset": "mark",
            "mount": "host",
            "face": "right",
            "stations": [
              { "key": "first", "at": [0, 0] },
              { "key": "last", "at": [1, 1], "orient": "surface" },
            ],
          },
        ],
        "edits": [
          { "id": "host", "asset": "box", "params": { "size": [width, 2, 3] } },
        ],
      },
      book,
    )
  }
  let a = make(2)
  let b = make(4)
  let host = b.siblings["host"].world
  let by_id = Map([])
  for node in b.nodes {
    by_id[node.id] = node.world
  }
  let left = by_id["grid/u0.25v0.5"]
  face_near(left.position, host.apply(@forge.vec(-1, 1, 1.6)))
  face_near(left.apply(@forge.vec(0, 1, 0)), host.apply(@forge.vec(-1, 1, 2.6)))
  face_near(by_id["grid/u0.75v0.5"].position, host.apply(@forge.vec(1, 1, 1.6)))
  let first = by_id["named/first"]
  face_near(first.position, host.apply(@forge.vec(2, 2, 1.5)))
  face_near(
    first.apply(@forge.vec(0, 1, 0)),
    first.position.plus(@forge.vec(0, 2, 0)),
  )
  face_near(
    by_id["named/last"].apply(@forge.vec(0, 1, 0)),
    host.apply(@forge.vec(3, 0, -1.5)),
  )
  let old = a.siblings["independent"]
  let fresh = b.siblings["independent"]
  assert_eq(old.seed, fresh.seed)
  assert_eq(old.config, fresh.config)
  assert_eq(old.world, fresh.world)
  assert_true(b.mesh().faces.length() > 0)
}

///|
test "mount evidence follows box dimensions but cannot silently rebind the same UV to another face" {
  let project = Project::new()
  let book = @library.catalog()
  fn draft(face : String, depth : Double, color : String) -> Json {
    {
      "parts": {
        "box": { "size": [1, 1, depth] },
        "mark": {
          "size": [0.2, 0.1, 0.2],
          "mount": "box",
          "face": face,
          "at": [0.5, 0.5],
          "orient": "surface",
          "color": color,
        },
      },
    }
  }
  fn proof(data : Json) -> Obj raise {
    let source = recipe_source(data)
    let ev = project.edit_evidence(source, book)
    ev.witness(ev.nodes["mark"], preservation_sources(source))
  }
  let base = draft("front", 1, "#443322")
  let other = draft("back", 1, "#443322")
  let old = proof(base)
  assert_true(
    mount_compatible(old, proof(draft("front", 2, "#443322")), "mark"),
  )
  assert_false(mount_compatible(old, proof(other), "mark"))
  try {
    ignore(reapply_parts(base, draft("front", 1, "#774411"), other))
    fail("rebound face")
  } catch {
    @forge.Invalid(msg) => assert_true(msg.contains("挂接"))
    err => raise err
  }
}

///|
test "search examples build the same editable panel grid" {
  let book = @library.catalog()
  for word in ["贴面排布", "面板细节", "近景细节"] {
    let found = obj(Project::new().discover_short(word, book), word, "")
    let scene = build(found["example"], book)
    assert_eq(scene.count(), 13)
    assert_eq(scene.mesh().faces.length(), 156)
  }
}

///|
test "face rejects unknown sides, one-dimensional placement and missing box bounds" {
  let book = @library.catalog()
  let box : Json = { "size": [1, 2, 3] }
  fn reject(host : Json, extra : Obj, reason : String) -> Unit raise {
    let part = merge(
      { "size": [0.1, 0.1, 0.1], "mount": "box", "face": "front" },
      extra,
    )
    try {
      ignore(
        build({ "parts": { "box": host, "mark": Json::object(part) } }, book),
      )
      fail("expected face rejection")
    } catch {
      @forge.Invalid(msg) => assert_true(msg.contains(reason), msg~)
      err => raise err
    }
  }
  reject(box, { "face": "frontTop", "at": [0, 0] }, "face")
  reject(box, { "at": 0.3, "orient": "surface" }, "[u,v]")
  reject(box, { "stations": { "count": 3 } }, "[列数,行数]")
  reject(box, { "stations": [{ "key": "a", "at": 0.4 }] }, "[u,v]")
  reject(box, { "at": [0, 0], "orient": "path" }, "orient")
  reject({ "profile": "sphere", "radius": 0.5 }, { "at": [0, 0] }, "size")
}
