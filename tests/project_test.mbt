///|
fn reference(id : String) -> Json {
  {
    "format": 1,
    "seed": 5,
    "assets": [{ "id": "local", "ref": id }],
    "scene": [{ "id": "solo", "asset": "local" }],
  }
}

///|
test "qualified project names, transitive dependencies and freeze" {
  let index = @recipe.Project::new()
  let data : Json = {
    "version": "3",
    "assets": [
      { "id": "tile", "source": "forge/brick@1.0.0" },
      {
        "id": "pair",
        "size": [1, 1, 1],
        "children": [{ "id": "left", "asset": "tile" }],
      },
    ],
  }
  index.add(data, "alpha", "a.json")
  index.add(data, "beta", "b.json")
  let book = @library.catalog()
  assert_eq(index.search("pair", book).length(), 2)
  let frozen = index.expand(reference("alpha:pair@3"))
  let scene = @recipe.build(frozen, book)
  assert_eq(scene.count(), 2)
  assert_true(scene.layout().stringify().contains("alpha:tile@3"))
  let duplicate = try {
    index.add(data, "beta", "c.json")
    false
  } catch {
    @forge.Invalid(msg) => msg.contains("duplicate")
    e => raise e
  }
  assert_true(duplicate)
  let missing = try {
    ignore(index.expand(reference("alpha:pair@2")))
    false
  } catch {
    @forge.Invalid(msg) => msg.contains("assets[0].ref")
    e => raise e
  }
  assert_true(missing)
}

///|
test "import cycle is rejected before scene expansion" {
  let index = @recipe.Project::new()
  index.add(reference("b:local@1"), "a", "a")
  index.add(reference("a:local@1"), "b", "b")
  let cycle = try {
    ignore(index.expand(reference("a:local@1")))
    false
  } catch {
    @forge.Invalid(msg) => msg.contains("cycle")
    e => raise e
  }
  assert_true(cycle)
}

///|
test "mix references inside an imported group keep the whole candidate set" {
  let index = @recipe.Project::new()
  let data : Json = {
    "assets": [
      { "id": "first", "source": "forge/brick@1.0.0" },
      { "id": "second", "source": "forge/rounded-box@1" },
      {
        "id": "row",
        "size": [10, 1, 1],
        "anchor": [5, 0, 0.5],
        "children": [
          {
            "id": "tiles",
            "rule": "forge/pave@1.0.0",
            "mix": [{ "asset": "first" }, { "asset": "second" }],
            "width": 10,
            "depth": 1,
            "reserve": [1, 1, 1],
          },
        ],
      },
    ],
  }
  index.add(data, "tile", "test")
  let frozen = index.expand(reference("tile:row@1"))
  let scene = @recipe.build(frozen, @library.catalog())
  assert_eq(scene.count(), 11)
  assert_eq(scene.asset_table().length(), 3)
  assert_true(!scene.find("tile:first@1").is_empty())
  assert_true(!scene.find("tile:second@1").is_empty())
}

///|
test "collect exports shared local dependencies once and keeps live project refs" {
  let book = @library.catalog()
  let index = @recipe.Project::new()
  let base : Json = {
    "assets": [{ "id": "brick", "source": "forge/brick@1.0.0" }],
  }
  index.add(base, "tiles", "base")
  let mix : Json = {
    "id": "line",
    "size": [1, 1, 1],
    "anchor": [0.5, 0, 0.5],
    "children": [
      {
        "id": "floor",
        "rule": "forge/pave@1.0.0",
        "mix": [{ "asset": "thin" }, { "asset": "other" }],
        "reserve": [1, 1, 1],
        "width": 1,
        "depth": 1,
      },
    ],
  }
  let live : Json = {
    "id": "thin",
    "ref": "tiles:brick@1",
    "params": { "height": 0.04 },
  }
  let second : Json = { "id": "other", "source": "forge/rounded-box@1" }
  let group : Json = {
    "id": "pair",
    "size": [2, 1, 2],
    "children": [
      { "id": "row", "asset": "line" },
      { "id": "trim", "asset": "thin" },
    ],
  }
  let doc : Json = {
    "namespace": "old",
    "version": "4",
    "about": {
      "pair": { "tags": ["实验隔板"] },
      "thin": { "purpose": "薄砖" },
      "unused": { "tags": ["旧件"] },
    },
    "assets": [
      group,
      live,
      { "id": "unused", "ref": "missing:none@1" },
      mix,
      second,
    ],
    "scene": [{ "id": "old", "asset": "pair" }],
    "edits": [
      { "id": "old/trim", "asset": "thin", "params": { "height": 0.05 } },
    ],
  }
  let original = doc.stringify()
  let library = index.collect(doc, "expo", ["line", "pair", "line"], book)
  let expected : Json = {
    "format": 1,
    "seed": 42,
    "namespace": "expo",
    "version": "4",
    "about": {
      "pair": { "tags": ["实验隔板"] },
      "thin": { "purpose": "薄砖" },
    },
    "assets": [group, live, mix, second],
    "scene": [],
  }
  assert_eq(library, expected)
  assert_eq(doc.stringify(), original)
  assert_true(index.search("expo:", book).is_empty())
  index.add(library, "expo", "expo.json")
  assert_eq(index.search("实验隔板", book).length(), 1)
  let frozen = index.expand(reference("expo:pair@4"))
  assert_eq(@recipe.build(frozen, book).asset_table().length(), 4)
  assert_true(!frozen.stringify().contains("\"ref\""))
}

///|
test "collect rejects missing, cyclic, ambiguous and invalid definitions without registration" {
  let book = @library.catalog()
  let index = @recipe.Project::new()
  fn fails(data : Json, needle : String) -> Unit raise {
    let failed = try {
      ignore(index.collect(data, "suite", ["unit"], book))
      false
    } catch {
      @forge.Invalid(msg) => msg.contains(needle)
      e => raise e
    }
    assert_true(failed)
    assert_true(index.search("suite:", book).is_empty())
  }
  fails({ "assets": [] }, "missing local asset unit")
  fails({ "assets": [{ "id": "unit" }, { "id": "unit" }] }, "duplicate unit")
  fails(
    {
      "assets": [
        {
          "id": "unit",
          "size": [1, 1, 1],
          "children": [{ "id": "a", "asset": "lost" }],
        },
      ],
    },
    "missing local asset lost",
  )
  fails(
    {
      "assets": [
        {
          "id": "unit",
          "size": [1, 1, 1],
          "children": [{ "id": "a", "asset": "unit" }],
        },
      ],
    },
    "cycle",
  )
  fails(
    { "assets": [{ "id": "unit", "ref": "missing:part@1" }] },
    "missing exact",
  )
  fails(
    {
      "assets": [
        {
          "id": "unit",
          "source": "forge/brick@1.0.0",
          "params": { "width": -1 },
        },
      ],
    },
    "width",
  )
}

///|
test "world impact follows alias chains, distinguishes equal overrides and leaves catalog intact" {
  let index = @recipe.Project::new()
  let color : Json = [15, 22, 31]
  let key = "kit:piece@1"
  index.add(
    {
      "assets": [
        {
          "id": "piece",
          "source": "forge/rounded-box@1",
          "params": { "color": color },
        },
        { "id": "through", "ref": key },
        { "id": "tinted", "ref": "kit:through@1", "params": { "color": color } },
      ],
    },
    "kit",
    "kit.json",
  )
  let world = @recipe.World::new({
    "format": 1,
    "seed": 1,
    "zones": [
      {
        "id": "a",
        "recipe": "units.json",
        "width": 8,
        "depth": 4,
        "position": [0, 0, 0],
      },
      {
        "id": "b",
        "recipe": "units.json",
        "width": 8,
        "depth": 4,
        "position": [8, 0, 0],
      },
    ],
  })
  let input : Json = {
    "format": 1,
    "seed": 3,
    "assets": [
      { "id": "x", "ref": "kit:through@1" },
      { "id": "y", "ref": "kit:tinted@1" },
    ],
    "scene": [
      { "id": "first", "asset": "x", "position": [1, 0, 1] },
      { "id": "second", "asset": "y", "position": [2, 0, 1] },
      {
        "id": "third",
        "asset": "x",
        "position": [3, 0, 1],
        "override": { "color": color },
      },
    ],
  }
  let book = @library.catalog()
  let snapshot = index.expand(input).stringify()
  let mut reads = 0
  let fetch : (String, String) -> (Json, Bool) raise = (file, origin) => {
    assert_eq(file, "units.json")
    assert_eq(origin, "kit.json")
    reads += 1
    (input, false)
  }
  let report = index.world_impact(
    world,
    key,
    "color",
    [1, 2, 3],
    book,
    fetch,
    all=true,
  )
  assert_eq(reads, 1)
  guard report is Object(r) && r.get("examples") is Some(Array(examples)) else {
    fail("missing report")
  }
  assert_true(
    r["instances"] == 6 && r["effective"] == 2 && r["overridden"] == 4,
  )
  assert_true(r["changed"] == 2 && r["objAffected"] == ["a", "b"])
  assert_true(examples[1] is Object(y) && y["by"] == "alias kit:tinted@1")
  assert_true(examples[2] is Object(z) && z["by"] == "placement")
  let same = index.world_impact(
    world,
    key,
    "color",
    color,
    book,
    fetch,
    geometry=false,
  )
  guard same is Object(s) else { fail("missing trial") }
  assert_true(
    s["unchanged"] == 2 && s["overridden"] == 4 && s["assetsChanged"] == 0,
  )
  assert_true(s["complete"] == false && s["objAffected"] == Json::null())
  fails_with(
    () => {
      ignore(index.world_impact(world, key, "color", [0, 0, 300], book, fetch))
    },
    "color",
  )
  assert_eq(reads, 2)
  assert_eq(index.expand(input).stringify(), snapshot)
}

///|
test "locate joins labels and project tags without drawing and keeps ambiguity across pages" {
  let book = @library.catalog()
  let mut draws = 0
  let id = "forge/brick@1.0.0"
  let orig = book[id]
  guard orig.algorithm is Generator(measure, draw) else {
    fail("missing generator")
  }
  book[id] = {
    ..orig,
    algorithm: Generator(measure, (p, s) => {
      draws += 1
      draw(p, s)
    }),
  }
  let project = @recipe.Project::new()
  project.add(
    {
      "assets": [{ "id": "unit", "source": id }],
      "about": { "unit": { "tags": ["走道"] } },
    },
    "kit",
    "kit.json",
  )
  let raw : Json = {
    "format": 1,
    "seed": 74,
    "assets": [{ "id": "one", "ref": "kit:unit@1" }],
    "scene": [
      { "id": "a", "asset": "one" },
      { "id": "b", "asset": "one", "position": [1, 0, 0] },
    ],
  }
  let scene = @recipe.build(project.expand(raw), book)
  let page = project.locate(scene, raw, book, { "text": "走道", "limit": 1 })
  guard page is Object(p) else { fail("missing page") }
  assert_true(
    p["status"] == "multiple" && p["total"] == 2 && p["nextOffset"] == 1,
  )
  let one = project.locate(scene, raw, book, { "text": "门前" }, labels={
    "a": "门前",
  })
  assert_true(one is Object(m) && m["status"] == "unique")
  let stale = project.locate(scene, raw, book, { "text": "门前" }, labels={
    "a": "门前",
    "removed": "旧门前",
  })
  assert_true(stale is Object(m) && m["status"] == "stale")
  let by_material = project.locate(scene, raw, book, { "material": "tile" }, style={
    "materials": { "tile": {} },
    "assets": { "one": { "material": "tile" } },
    "paths": { "b": { "material": "default" } },
  })
  assert_true(
    by_material is Object(result) &&
    result["hits"] is Array([Object(hit)]) &&
    hit["id"] == "a" &&
    hit["material"] == "tile",
  )
  let row : Json = {
    "format": 1,
    "seed": 74,
    "assets": [{ "id": "one", "ref": "kit:unit@1" }],
    "scene": [
      {
        "id": "line",
        "asset": "one",
        "rule": "forge/pave@1.0.0",
        "width": 2,
        "depth": 1,
        "reserve": [1, 1, 1],
      },
    ],
  }
  let paving = @recipe.build(project.expand(row), book)
  let named = project.locate(
    paving,
    row,
    book,
    { "text": "前排", "limit": 1 },
    labels={ "line": "前排", "line/r0c0": "起点" },
    members=true,
  )
  assert_true(
    named is Object(r) &&
    r["members"] == ["line/r0c0", "line/r0c1"] &&
    r["hits"] is Array([Object(hit)]) &&
    hit["name"] == "起点" &&
    hit["batch"] == "line",
  )
  let exact = project.locate(paving, row, book, { "batch": "line" })
  assert_true(exact is Object(r) && r["total"] == 2)
  assert_eq(draws, 0)
}
