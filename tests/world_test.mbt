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

///|
test "zone checks both ends of each tilted cylinder after edits, rotation and scale" {
  let book = @project.catalog()
  let zone = @recipe.World::new({
    "format": 1,
    "seed": 7,
    "zones": [{ "id": "z", "recipe": "test.json", "width": 1, "depth": 1 }],
  }).zone("z")
  fn build(
    x : Double,
    yaw : Double,
    scale : Double,
    height : Double,
  ) -> Unit raise {
    let doc : Json = {
      "format": 1,
      "seed": 1,
      "assets": [
        {
          "id": "rod",
          "source": "forge/lathe@1.0.0",
          "params": { "radius": 0.1, "height": 0.3 },
        },
      ],
      "scene": [
        {
          "id": "bar",
          "asset": "rod",
          "position": [x, 0, x],
          "pitch": 90,
          "yaw": yaw,
          "scale": scale,
        },
      ],
      "edits": [{ "id": "bar", "asset": "rod", "params": { "height": height } }],
    }
    ignore(zone.build(doc, book))
  }
  // The second cap moves past z=1 solely because of the instance edit.
  build(0.5, 0, 1.5, 0.3)
  fails_with(() => build(0.5, 0, 1.5, 0.4), "z/bar: outside zone")
  // A diagonal axis projects the radius to r/sqrt(2) on both ground axes.
  build(0.08, 45, 1, 0.5)
  fails_with(() => build(0.06, 45, 1, 0.5), "z/bar: outside zone")
  fails_with(() => build(0.5, 180, 1, 0.6), "z/bar: outside zone")
}

///|
test "a disc without axial extent may only stand upright in a zone" {
  let zone = @recipe.World::new({
    "format": 1,
    "seed": 1,
    "zones": [{ "id": "z", "recipe": "test.json", "width": 1, "depth": 1 }],
  }).zone("z")
  fn build(pitch : Double) -> Unit raise {
    let doc : Json = {
      "format": 1,
      "seed": 1,
      "assets": [
        { "id": "d", "external": "vendor/disc", "radius": 0.1, "version": "1" },
      ],
      "scene": [
        {
          "id": "disc",
          "asset": "d",
          "position": [0.5, 0, 0.5],
          "pitch": pitch,
        },
      ],
    }
    ignore(zone.build(doc, @project.catalog()))
  }
  build(0)
  fails_with(
    () => build(90),
    "z/disc: tilted disc cannot guarantee zone clearance",
  )
  fails_with(
    () => @forge.footprint(cylinder_height=1).check("bad"),
    "cylinder height",
  )
  fails_with(
    () => @forge.footprint(radius=0.1, cylinder_height=0).check("bad"),
    "cylinder height",
  )
  fails_with(
    () => {
      @forge.footprint(size=@forge.vec(1, 1, 1), radius=0.1, cylinder_height=1).check(
        "bad",
      )
    },
    "cylinder height",
  )
}

///|
test "world planning samples a custom rule once, routes mixed slots and never draws" {
  let book = @project.catalog()
  let mut calls = 0
  let mut draws = 0
  @forge.register(book, {
    ..center(),
    id: "demo/windows@1",
    algorithm: Rule((_, _, _, _) => {
      calls += 1
      {
        placements: [
          { key: "north", pose: @forge.at(1, 0, 2), },
          { key: "south", pose: @forge.at(8, 0, 2), },
        ],
        warnings: [],
      }
    }),
  })
  @forge.register(
    book,
    component("demo/counted@1", (c, _) => {
      c.part(@forge.footprint(size=@forge.vec(1, 1, 1)), draw=() => {
        draws += 1
        @library.box(@forge.vec(1, 1, 1), @forge.vec(0, 1, 2))
      })
    }),
  )
  let plan = @recipe.Project::new().world_plan(
    {
      "format": 1,
      "seed": 17,
      "assets": [
        { "id": "a", "source": "demo/counted@1" },
        { "id": "b", "source": "demo/counted@1" },
      ],
      "zones": [
        { "id": "left", "width": 4, "depth": 5 },
        { "id": "right", "width": 6, "depth": 5, "position": [4, 0, 0] },
      ],
      "scene": [
        {
          "id": "posts",
          "rule": "demo/windows@1",
          "width": 10,
          "depth": 5,
          "reserve": [1, 1, 1],
          "mix": [{ "asset": "a" }, { "asset": "b" }],
        },
        { "id": "caps", "follow": "posts", "asset": "a", "scale": 0.5 },
      ],
    },
    book,
  )
  assert_eq(calls, 1)
  assert_eq(draws, 0)
  assert_eq(plan.positions, 2)
  assert_eq(plan.instances, 4)
  let world = @recipe.World::new(plan.world)
  let z = world.zone("right")
  let scene = z.build(plan.recipes[z.file], book)
  assert_eq(scene.count(), 2)
  assert_eq(scene.find("caps/south", frame=z.frame).length(), 1)
  assert_eq(calls, 1)
  assert_eq(draws, 0)
}
