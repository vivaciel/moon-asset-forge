///|
fn style_fixture() -> Json {
  {
    "format": 1,
    "seed": 8,
    "assets": [
      {
        "id": "panel",
        "source": "forge/rounded-box@1",
        "params": { "bevel": 0.006 },
      },
    ],
    "scene": [
      {
        "id": "row",
        "asset": "panel",
        "rule": "forge/pave@1.0.0",
        "width": 0.72,
        "depth": 0.12,
      },
      { "id": "row2", "asset": "panel", "position": [0.4, 0, 0.35] },
    ],
    "edits": [
      {
        "id": "row/r0c1",
        "asset": "panel",
        "params": { "color": [35, 56, 180] },
      },
    ],
  }
}

///|
test "a public style rule composes by field with ordered layers and manual exceptions" {
  let book = @project.catalog()
  let rules = @recipe.StyleRules::new()
  let spec : @recipe.StyleRule = {
    id: "custom/ratio@1",
    implementation: "tests/style_test.mbt",
    defaults: { "ratio": 2.0 },
    apply: (target, args) => {
      let ratio = @forge.number(args["ratio"], "ratio", 0.1, 3)
      let radius = @forge.num(target.params, "bevel")
      {
        "params": { "bevel": radius * ratio, "segments": 2 },
        "material": "resin",
      }
    },
  }
  let card : Json = {
    "format": "forge-style@1",
    "id": "trial@1",
    "purpose": "倒角叠加",
    "materials": { "resin": { "roughness": 0.2 } },
    "layers": [
      { "id": "row/r0c0", "params": { "segments": 4 } },
      { "under": "row", "rule": "custom/ratio@1", "params": { "segments": 3 } },
      { "asset": "panel", "params": { "bevel": 0.005 } },
      {
        "source": "forge/rounded-box@1",
        "params": { "bevel": 0.004, "color": [106, 87, 31] },
      },
      { "id": "row/r0c2", "keep": true },
    ],
  }
  let source = style_fixture()
  let original = @recipe.build(source, book).pack()
  fails_with(() => ignore(rules.apply(card, source, book)), "custom/ratio@1")
  rules.register(spec)
  fails_with(() => rules.register(spec), "duplicate")
  let out = rules.apply(card, source, book)
  let scene = @recipe.build(out.recipe, book)
  let cooked = scene.pack(style=out.style)
  guard out.report is Object(report) &&
    report["instances"] is Object(table) &&
    table["row/r0c0"] is Object(first) &&
    table["row/r0c1"] is Object(second) &&
    table["row/r0c2"] is Object(third) &&
    table["row2"] is Object(other) &&
    first["params"] is Object(a) &&
    second["params"] is Object(b) &&
    third["params"] is Object(c) &&
    other["params"] is Object(d) &&
    second["paramsFrom"] is Object(origins) else {
    raise @forge.Invalid("missing style report")
  }
  assert_eq(a["bevel"], 0.01)
  assert_eq(a["segments"], 4)
  assert_eq(first["materialFrom"], "layers[1]")
  assert_eq(b["segments"], 3)
  assert_eq(b["color"], [35, 56, 180])
  assert_eq(origins["color"], "edits")
  assert_eq(origins["bevel"], "layers[1]")
  assert_eq(c["bevel"], 0.006)
  assert_eq(third["keep"], "layers[4]")
  assert_eq(d["bevel"], 0.005)
  assert_eq(other["material"], "default")
  assert_true(cooked.manifest != original.manifest)
  assert_eq(@recipe.build(source, book).pack().manifest, original.manifest)
}

///|
test "world scopes share input but keep zone and instance identities separate" {
  let book = @project.catalog()
  let rules = @project.style_rules()
  let world : Json = {
    "format": 1,
    "seed": 23,
    "zones": [
      { "id": "a", "recipe": "panel.json", "width": 1, "depth": 1 },
      {
        "id": "b",
        "recipe": "panel.json",
        "width": 1,
        "depth": 1,
        "position": [1, 0, 0],
      },
    ],
  }
  let card : Json = {
    "format": "forge-style@1",
    "id": "edge@1",
    "purpose": "边角",
    "layers": [
      { "zone": "a", "params": { "bevel": 0.01 } },
      { "params": { "bevel": 0.002 } },
    ],
  }
  let mut calls = 0
  let result = rules.apply_world(card, world, book, _ => {
    calls += 1
    style_fixture()
  })
  assert_eq(calls, 1)
  let output = @recipe.World::new(result.world)
  for zone in output.zones {
    let copy = result.zones[zone.id]
    let rebuilt = zone.build(copy.recipe, book)
    guard rebuilt.find("row2", exact=true) is [Object(m)] &&
      m["params"] is Object(p) else {
      raise @forge.Invalid("missing row2")
    }
    assert_eq(p["bevel"], if zone.id == "a" { 0.01 } else { 0.002 })
    assert_eq(rebuilt.layout(), @recipe.build(copy.recipe, book).layout())
  }
}

///|
test "custom style output cannot bypass footprint or unknown-field checks" {
  let rules = @recipe.StyleRules::new()
  let book = @project.catalog()
  for key in ["width", "unknown"] {
    let id = "custom/" + key + "@1"
    rules.register({
      id,
      implementation: "tests/style_test.mbt",
      defaults: Map([]),
      apply: (_, _) => {
        let patch : @forge.Params = Map([])
        patch[key] = 0.5
        { "params": Json::object(patch) }
      },
    })
    let card : Json = {
      "format": "forge-style@1",
      "id": "trial@1",
      "purpose": "validation",
      "layers": [{ "id": "row/r0c0", "rule": id }],
    }
    fails_with(
      () => ignore(rules.apply(card, style_fixture(), book)),
      if key == "width" {
        "strict slot"
      } else {
        "unknown field"
      },
    )
  }
}
