///|
test "world SDK loads chosen zone, stable mixed slots and transformed world positions" {
  let world = @recipe.World::new({
    "format": 1,
    "seed": 24,
    "zones": [
      {
        "id": "a",
        "recipe": "demo.json",
        "width": 12,
        "depth": 2,
        "yaw": 90,
        "scale": 2,
        "position": [5, 0, 0],
      },
      { "id": "b", "recipe": "other.json", "width": 1, "depth": 1 },
    ],
  })
  let z = world.zone("a")
  let doc : Json = {
    "format": 1,
    "seed": 7,
    "assets": [
      { "id": "a", "source": "forge/brick@1.0.0" },
      {
        "id": "b",
        "external": "kit/block",
        "version": "1",
        "size": [0.5, 1, 1],
      },
    ],
    "scene": [
      {
        "id": "row",
        "width": 12,
        "depth": 1,
        "reserve": [1, 1, 1],
        "rule": "forge/pave@1.0.0",
        "mix": [{ "asset": "a" }, { "asset": "b" }],
      },
    ],
  }
  let scene = z.build(doc, @project.catalog())
  assert_eq(scene.count(), 12)
  let hits = scene.find("row/r0c0", frame=z.frame)
  guard hits[0] is Object(m) else { raise @forge.Invalid("query") }
  let pos = @forge.vector(m["worldPosition"], "test", -100, 100)
  assert_true((pos.x - 6).abs() + (pos.z + 1).abs() < 1.0e-9)
  assert_true(
    z.record(scene).stringify(escape_slash=false).contains("a/layout.json"),
  )
  fails_with(
    () => ignore(world.zone("b").build(doc, @project.catalog())),
    "outside zone",
  )
}
