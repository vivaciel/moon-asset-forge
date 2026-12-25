///|
/// An unbundled, flat diamond. This test package only imports public APIs.
fn diamond() -> @forge.Entry {
  {
    id: "demo/diamond@1",
    purpose: "菱形地砖",
    tags: ["demo"],
    contract: "矩形占地，底面中心",
    fields: {
      "color": @forge.field(RGB, [97, 156, 202], "表面色", appearance=true),
    },
    algorithm: Generator(_ => @forge.footprint(size=@forge.vec(1, 0.01, 1)), (
      p,
      _,
    ) => {
      let m = @forge.Mesh::new()
      for
        v in [
          @forge.vec(0, 0, -0.5),
          @forge.vec(-0.5, 0, 0),
          @forge.vec(0, 0, 0.5),
          @forge.vec(0.5, 0, 0),
        ] {
        m.vertex(v, @forge.color(p, "color"))
      }
      m.quad(0, 1, 2, 3)
      m
    }),
  }
}

///|
fn center() -> @forge.Entry {
  {
    id: "demo/center@1",
    purpose: "矩形居中",
    tags: ["demo"],
    contract: "矩形尺寸，必须完整放下",
    fields: Map([]),
    algorithm: Rule((area, unit, _, _) => {
      guard unit.size is Some(s) && area.width >= s.x && area.depth >= s.z else {
        raise @forge.Invalid("cannot fit")
      }
      let pose = @forge.transform(@forge.vec(area.width / 2, 0, area.depth / 2))
      { placements: [{ key: "center", pose, }], warnings: [], }
    }),
  }
}

///|
test "extensions work in both directions and preserve the courtyard" {
  let book = @library.catalog()
  let yard = @courtyard.recipe(6.24)
  let before = @recipe.build(yard, book).layout().stringify()
  @forge.register(book, diamond())
  @forge.register(book, center())
  let data : Json = {
    "format": 1,
    "seed": 7,
    "assets": [
      { "id": "d", "source": "demo/diamond@1" },
      { "id": "b", "source": "forge/brick@1.0.0" },
    ],
    "scene": [
      {
        "id": "mat",
        "rule": "forge/pave@1.0.0",
        "asset": "d",
        "width": 2,
        "depth": 2,
      },
      {
        "id": "sign",
        "rule": "demo/center@1",
        "asset": "b",
        "width": 1,
        "depth": 2,
      },
    ],
  }
  let scene = @recipe.build(data, book)
  assert_eq(scene.count(), 5)
  assert_eq(scene.mesh().faces.length(), 20)
  assert_true(before == @recipe.build(yard, book).layout().stringify())
  // Transfer the data alone. The host must explicitly register both algorithms.
  let saved = @recipe.Project::new().save_construction(data, "tiling@1", book)
  let target = @recipe.Project::new()
  let host = @library.catalog()
  for name in ["demo/diamond@1", "demo/center@1"] {
    let rejected = try {
      ignore(target.use_construction(saved, Json::empty_object(), host))
      false
    } catch {
      @forge.Invalid(msg) => msg.contains(name) && msg.contains("register")
      err => raise err
    }
    assert_true(rejected)
    if name == "demo/diamond@1" {
      @forge.register(host, diamond())
    } else {
      @forge.register(host, center())
    }
  }
  let (_, copy) = target.use_construction(saved, Json::empty_object(), host)
  assert_eq(copy.pack().manifest, scene.pack().manifest)
  let duplicate = try {
    @forge.register(book, center())
    false
  } catch {
    @forge.Invalid(_) => true
    err => raise err
  }
  assert_true(duplicate)
}

///|
test "new rule rejects oversized input" {
  guard center().algorithm is Rule(run) else {
    raise @forge.Invalid("missing center")
  }
  let failed = try {
    ignore(
      run(
        { width: 0, depth: 1, },
        @forge.footprint(size=@forge.vec(1, 1, 1)),
        Map([]),
        0,
      ),
    )
    false
  } catch {
    @forge.Invalid(msg) => msg == "cannot fit"
    err => raise err
  }
  assert_true(failed)
}
