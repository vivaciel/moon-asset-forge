///|
fn pavement(id : String) -> @recipe.Scene raise {
  let data : Json = {
    "format": 1,
    "seed": 42,
    "assets": [
      {
        "id": "blue",
        "source": id,
        "params": { "color": [83, 108, 125], "variation": 12 },
      },
    ],
    "scene": [
      {
        "id": "path",
        "rule": "forge/pave@1.0.0",
        "asset": "blue",
        "width": 0.72,
        "depth": 0.48,
      },
    ],
  }
  @recipe.build(data, @library.catalog())
}

///|
test "v1 golden geometry and seed, upgrade only changes upper colors" {
  let scene = pavement("forge/brick@1.0.0")
  assert_eq(scene.count(), 12)
  let m = scene.mesh()
  assert_eq(m.faces.length(), 144)
  assert_eq(m.colors[0], @forge.vec(87, 112, 129))
  assert_eq(m.colors[4], m.colors[0])
  assert_eq(m.vertices[0], @forge.vec(0, 0, 0))
  assert_eq(m.vertices[6], @forge.vec(0.24, 0.06, 0.12))
  let newer = pavement("forge/brick@1.1.0").mesh()
  assert_eq(newer.vertices, m.vertices)
  assert_eq(newer.faces, m.faces)
  assert_eq(newer.colors[4], @forge.vec(95, 120, 137))
  assert_eq(newer.colors[0], m.colors[0])
}

///|
test "pinned version never falls back" {
  let failed = try {
    ignore(pavement("forge/brick@latest"))
    false
  } catch {
    @forge.Invalid(msg) => msg.contains("assets[0].source")
    e => raise e
  }
  assert_true(failed)
}

///|
test "same courtyard yields same mesh and layout" {
  let book = @library.catalog()
  let a = @recipe.build(@courtyard.recipe(6.24), book)
  let b = @recipe.build(@courtyard.recipe(6.24), book)
  assert_eq(a.count(), 1866)
  assert_true(a.warnings.is_empty())
  assert_true(a.layout().stringify() == b.layout().stringify())
  assert_true(@recipe.export_obj(a.mesh()) == @recipe.export_obj(b.mesh()))
}
