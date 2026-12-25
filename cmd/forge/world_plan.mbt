///|
fn world_plan_example(grid~ : Bool = false) -> Json {
  let data : @core.Params = {
    "format": 1,
    "seed": 42,
    "assets": [
      { "id": "post", "source": "studio/marker@1" },
      { "id": "stone", "source": "forge/brick@1.0.0" },
    ],
    "spaces": [{ "id": "road", "points": [[0, 0, 2], [12, 0, 2]] }],
    "scene": [
      {
        "id": "lights",
        "asset": "post",
        "rule": "studio/along@1",
        "space": "road",
        "reserve": 1,
        "params": { "start": 1.5, "spacing": 3, "includeEnd": false },
      },
      {
        "id": "edges",
        "asset": "stone",
        "follow": "lights",
        "position": [0.7, 0, 0],
      },
    ],
    "zones": [
      { "id": "west", "width": 6, "depth": 4 },
      { "id": "east", "width": 6, "depth": 4, "position": [6, 0, 0] },
    ],
    "edits": [
      {
        "id": "lights/mark2",
        "asset": "post",
        "params": { "color": [218, 36, 73] },
      },
    ],
  }
  if grid {
    data["zones"] = { "width": 12, "depth": 4, "rows": 1, "columns": 3 }
  }
  Json::object(data)
}

///|
fn world_plan(book : @core.Catalog, path : String, dir : String) -> Unit raise {
  ensure_new(dir)
  let input = read(path)
  let plan = discover(missing=[]).world_plan(input, book)
  println(write_plan(plan, input, dir).stringify(escape_slash=false))
}

///|
fn write_plan(
  plan : @recipe.WorldPlan,
  input : Json,
  dir : String,
) -> Json raise {
  @fs.create_dir(dir)
  @fs.create_dir(dir + "/zones")
  save_new(dir + "/plan.json", input)
  save_new(dir + "/slots.json", { "format": 1, "slots": plan.slots })
  for name, recipe in plan.recipes {
    save_new(dir + "/" + name, recipe)
  }
  if plan.land is Some(report) {
    save_new(dir + "/land.json", report)
  }
  let file = dir + "/world.json"
  save_new(file, plan.world)
  let summary : Json = {
    "world": file,
    "plan": dir + "/plan.json",
    "slots": dir + "/slots.json",
    "zones": plan.recipes.length(),
    "positions": plan.positions,
    "roots": plan.slots.length(),
    "instances": plan.instances,
    "geometry": false,
    "warnings": plan.warnings[:plan.warnings.length().min(3)].to_owned(),
    "warningCount": plan.warnings.length(),
    "next": ["world", file, dir + "/layout"],
  }
  if plan.land is Some(Object(report)) &&
    report["skipped"] is Array(skipped) &&
    summary is Object(m) {
    m["land"] = Json::string(dir + "/land.json")
    if report.get("resolved") is Some(Array(items)) {
      m["resolved"] = Json::number(items.length().to_double())
    }
    m["skipped"] = Json::number(skipped.length().to_double())
  }
  summary
}
