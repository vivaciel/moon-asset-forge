///|
fn is_plan(data : Json) -> Bool {
  data is Object(m) &&
  m.contains("zones") &&
  (m.contains("assets") || m.contains("scene"))
}

///|
fn plan_report(
  book : @core.Catalog,
  file : String,
  data : Json,
  draft : Bool,
  project? : @recipe.Project,
) -> Json raise {
  if draft {
    raise @core.Invalid("world-plan does not support --draft")
  }
  let source = match project {
    Some(p) => p
    None => discover(missing=[])
  }
  let plan = source.world_plan(data, book)
  {
    "kind": "plan",
    "geometry": false,
    "zones": plan.recipes.length(),
    "positions": plan.positions,
    "roots": plan.slots.length(),
    "instances": plan.instances,
    "warningCount": plan.warnings.length(),
    "warnings": plan.warnings[:plan.warnings.length().min(3)].to_owned(),
    "next": ["world-plan", file, "NEW"],
    "trace": ["trace", file, "ID"],
    "locate": ["locate", "NEW/world.json", "关键词"],
  }
}

///|
fn guide(book : @core.Catalog, file : String?) -> Unit raise {
  let mut initial = None
  if file is Some(path) {
    let entry = if @fs.is_dir(path) {
      if @fs.path_exists(path + "/record.json") {
        path + "/record.json"
      } else if @fs.path_exists(path + "/context.json") {
        guard read(path + "/context.json") is Object(c) &&
          c.get("file") is Some(String(source)) &&
          c.get("focus") is Some(Object(focus)) &&
          focus.get("id") is Some(String(target)) else {
          raise @core.Invalid("invalid trial context")
        }
        let hint : Json = {
          "kind": "trial",
          "source": source,
          "scope": target,
          "zone": c.get_or_default("zone", Json::null()),
          "status": "workspace",
          "next": ["accept", path, "ORIGINAL_PACK", "NEW"],
          "more": "docs/accept.md",
        }
        println(hint.stringify(escape_slash=false))
        return
      } else {
        raise @core.Invalid(
          "expected a record, trial directory, plan, recipe or world",
        )
      }
    } else {
      path
    }
    let doc = read(entry)
    if doc is Object(m) && m.get("format") == Some("forge-record@1") {
      return guide_record(entry, doc)
    }
    initial = Some(doc)
  }
  let missing = []
  let project = discover(missing~)
  let sources = ["project", "examples", INDEX, "shelf"].filter(path => {
    @fs.path_exists(path)
  })
  let report : @core.Params = {
    "cwd": @env.current_dir().map(Json::string).unwrap_or(Json::null()),
    "sources": sources,
    "compiled": book.length(),
    "assets": project.asset_count(),
    "kept": shelf_index().length(),
    "discover": ["search 关键词", "show ID --brief", "show ID --example"],
    "build": [
      "overview FILE", "pack FILE DIR", "slots --example", "world-plan --example",
    ],
    "observe": [
      "python3 scripts/observe.py PACK --camera CAM --watch ID --brief", "locate FILE 关键词",
      "locate FILE --id ID --save PICK",
    ],
    "edit": [
      "try-edit PICK @PATCH WORK", "accept WORK PACK NEW [--style STYLE]", "guide NEW/record.json",
      "rebuild RECORD NEXT_INPUT NEW",
    ],
    "verify": [
      "check-edit WORK ORIGINAL_PACK", "world-audit BEFORE AFTER", "world-preserve BASE ADOPTED NEXT-PLAN NEW",
    ],
    "reuse": ["keep PICK NAME@VERSION", "place NAME@VERSION - NEW"],
    "more": "docs/quick.md",
  }
  if !missing.is_empty() {
    report["missingCount"] = Json::number(missing.length().to_double())
    report["missing"] = Json::array(
      missing[:missing.length().min(3)].map(Json::string),
    )
  }
  if file is Some(path) && initial is Some(data) {
    if is_plan(data) {
      report["kind"] = "plan"
      let summary = plan_report(book, path, data, false, project~)
      if summary is Object(fields) {
        report["next"] = fields["next"]
        fields.remove("next")
      }
      report["plan"] = summary
      report["build"] = ["world-plan PLAN NEW"]
      report["observe"] = [
        "先生成 NEW/world.json，再用 guide NEW/world.json",
      ]
    } else if data is Object(m) && m.contains("zones") {
      let world = @recipe.World::new(data)
      report["kind"] = "world"
      report["zones"] = Json::number(world.zones.length().to_double())
      report["scope"] = "manifest"
      report["build"] = [
        "overview FILE ZONE", "world FILE DIR", "world-pack FILE DIR ZONE",
      ]
      report["observe"] = [
        "python3 scripts/observe.py PACK --camera CAM --world FILE --watch ZONE/ID --brief",
        "locate FILE 关键词", "locate FILE --id ID --save PICK", "重名加 --zone KEY",
        "world-find FILE ZONE --id ID", "trace PLAN ID",
      ]
      report["next"] = ["locate", path, "关键词"]
    } else {
      let scene = @recipe.build(project.expand(data), book)
      report["kind"] = "recipe"
      report["instances"] = Json::number(scene.count().to_double())
      report["warningCount"] = Json::number(scene.warnings.length().to_double())
      report["next"] = ["locate", path, "关键词"]
    }
  }
  println(Json::object(report).stringify(escape_slash=false))
}
