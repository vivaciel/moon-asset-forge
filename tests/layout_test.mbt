///|
test "instance shape refinement checks recomputed extent" {
  let book = @library.catalog()
  let e = @forge.lookup(book, "forge/tree@1.0.0", "test")
  let base = e.resolve(Map([]), "defaults")
  guard e.algorithm is Generator(describe, _) else {
    raise @forge.Invalid("tree")
  }
  let bounds = describe(base)
  let taller = e.refine(
    base,
    { "height": 4, "taper": 0.8 },
    "edits[0].params",
    bounds,
  )
  assert_eq(@forge.num(taller, "height"), 4.0)
  assert_eq(@forge.num(base, "height"), 2.1)
  let invalid = try {
    ignore(e.refine(base, { "radius": 0.9 }, "edits[0].params", bounds))
    false
  } catch {
    @forge.Invalid(msg) => msg.contains("edits[0].params.radius")
    err => raise err
  }
  assert_true(invalid)
}

///|
test "multi-field refinement diagnoses the actual size and anchor without guessing an input" {
  let brick = @forge.lookup(@library.catalog(), "forge/brick@1.0.0", "test")
  let base = brick.resolve({ "width": 1, "height": 1, "depth": 1 }, "defaults")
  let expected = @forge.footprint(
    size=@forge.vec(1, 1, 1),
    anchor=@forge.vec(0.5, 0, 0),
  )
  fails_with(
    () => {
      ignore(brick.refine(base, { "width": 2, "height": 3 }, "edit", expected))
    },
    "edit: changes footprint or anchor (size [1,1,1] -> [2,3,1], anchor [0.5,0,0] -> [0,0,0])",
  )
}

///|
test "rule children with an external unit preserve hierarchy without meshes" {
  let data : Json = {
    "format": 1,
    "seed": 1,
    "assets": [
      {
        "id": "ext",
        "external": "kit/basic",
        "size": [1, 1, 1],
        "version": "1",
      },
      {
        "id": "row",
        "anchor": [1, 0, 0.5],
        "size": [2, 1, 1],
        "children": [
          {
            "id": "slots",
            "asset": "ext",
            "rule": "forge/pave@1.0.0",
            "width": 2,
            "depth": 1,
          },
        ],
      },
    ],
    "scene": [
      {
        "id": "hall",
        "asset": "row",
        "rule": "forge/pave@1.0.0",
        "width": 4,
        "depth": 1,
      },
    ],
  }
  let scene = @recipe.build(data, @library.catalog())
  assert_eq(scene.count(), 6)
  assert_true(
    scene
    .layout()
    .stringify(escape_slash=false)
    .contains("hall/r0c1/slots/r0c1"),
  )
  let invalid = try {
    ignore(scene.mesh())
    false
  } catch {
    @forge.Invalid(msg) => msg.contains("kit/basic")
    e => raise e
  }
  assert_true(invalid)
}
