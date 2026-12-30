///|
test "a full recipe and a sketch share authored points, colour regions and poses" {
  let book = @project.catalog()
  let shape : Json = {
    "outline": [[0, 0], [0, 1], [1, 0], [0, 0]],
    "depth": 0.1,
    "rim": [51, 62, 91],
  }
  let stroke : Json = {
    "path": [[0, 0], [0.3, 0.4], [0.9, 0.2]],
    "width": 0.04,
    "smooth": true,
  }
  let doc : Json = {
    "format": 1,
    "seed": 42,
    "assets": [
      { "id": "flag", "source": "forge/sweep@1", "params": shape },
      { "id": "cord", "source": "forge/sweep@1", "params": stroke },
    ],
    "scene": [
      { "id": "flag", "asset": "flag", "align": "drawing", "roll": -12 },
      { "id": "cord", "asset": "cord", "align": "drawing" },
    ],
  }
  let before = doc.stringify()
  let sketch : Json = {
    "parts": { "flag": { "params": shape, "roll": -12 }, "cord": stroke },
  }
  let a = @recipe.build(doc, book)
  let b = @recipe.build(sketch, book)
  assert_true(a.layout() == b.layout())
  let ends : Array[(Int32, String)] = []
  let mesh = a.mesh(face_ranges=ends)
  assert_true(@recipe.export_obj(mesh) == @recipe.export_obj(b.mesh()))
  assert_eq(doc.stringify(), before)
  assert_eq(ends.length(), 2)
  assert_eq(ends[0].1, "flag")
  assert_eq(ends[1].1, "cord")
  assert_true(ends[0].0 > 0 && ends[0].0 < ends[1].0)
  assert_eq(ends[1].0, mesh.faces.length())
}

///|
test "drawing aliases resolve in project assets, conflicting representations fail" {
  let index = @recipe.Project::new()
  let book = @project.catalog()
  let bottle : Json = {
    "id": "bottle",
    "source": "forge/lathe@1.0.0",
    "params": { "profile": [[0, 0.8], [1, 0.6]] },
  }
  index.add({ "version": "1", "assets": [bottle] }, "set", "set.json")
  let frozen = index.expand(reference("set:bottle@1"))
  let m = @recipe.build(frozen, book).mesh()
  assert_true(!m.faces.is_empty())
  fails_with(
    () => {
      ignore(
        index.piece_example(
          {
            "id": "tile",
            "source": "forge/rounded-box@1",
            "params": { "size": [1, 0.5, 1], "width": 2 },
          },
          book,
        ),
      )
    },
    "分项尺寸",
  )
  fails_with(
    () => {
      ignore(
        index.piece_example(
          {
            "id": "flag",
            "source": "forge/sweep@1",
            "params": {
              "outline": [[0, 0], [1, 0], [0, 1]],
              "rim": [10, 20, 30],
            },
            "childDefaults": { "rim": {} },
          },
          book,
        ),
      )
    },
    "childDefaults.rim",
  )
}

///|
test "roll is local before pitch and yaw, quaternion slots stay exclusive" {
  let t = @forge.transform(
    @forge.vec(1, 2, 3),
    yaw=90,
    pitch=90,
    roll=90,
    scale=2,
  )
  let v = t.apply(@forge.vec(1, 0, 0))
  assert_true((v.x - 3).abs() + (v.y - 2).abs() + (v.z - 3).abs() < 1.0e-8)
  let book = @project.catalog()
  fails_with(
    () => {
      ignore(
        @recipe.build(
          { "parts": { "a": { "size": [1, 1, 1], "roll": 361 } } },
          book,
        ),
      )
    },
    ".roll",
  )
  fails_with(
    () => {
      ignore(
        @recipe.build(
          {
            "format": 1,
            "seed": 1,
            "assets": [
              {
                "id": "tile",
                "source": "forge/rounded-box@1",
                "params": { "size": [1, 0.5, 1] },
              },
            ],
            "scene": [
              {
                "id": "row",
                "asset": "tile",
                "slots": [
                  {
                    "key": "one",
                    "position": [0, 0, 0],
                    "roll": 12,
                    "rotation": [0, 0, 0, 1],
                  },
                ],
              },
            ],
          },
          book,
        ),
      )
    },
    "rotation or yaw/pitch/roll",
  )
}
