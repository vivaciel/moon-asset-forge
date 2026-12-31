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
  let info : @core.Params = {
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
    "compare": ["world-diff", file, "NEXT_PLAN"],
    "locate": ["locate", "NEW/world.json", "关键词"],
  }
  if plan.land is Some(Object(m)) && m["skipped"] is Array(rows) {
    info["land"] = {
      "kept": m["kept"],
      "skipped": rows.length(),
      "first": rows[:rows.length().min(3)].to_owned(),
      "inspect": ["land", file, "--skipped"],
      "query": ["land", file, "--id", "BATCH/KEY"],
      "all": ["land", file, "--candidates"],
    }
  }
  Json::object(info)
}

///|
/// Offer a replayable adoption for recipe and plan edits. Manual worlds
/// have no global plan to adopt into and swaps need the copy workflow.
fn trial_next(dir : String, context : @core.Params) -> Json {
  if @fs.path_exists(dir + "/swap.json") ||
    (
      context.get("zone") is Some(String(_)) &&
      context.get("file") is Some(String(file)) &&
      !@fs.path_exists(folder(file) + "plan.json")
    ) {
    ["focus-apply", dir]
  } else {
    ["accept", dir, "ORIGINAL_PACK", "NEW"]
  }
}

///|
fn guide(book : @core.Catalog, file : String?) -> Unit raise {
  let mut initial = None
  if file is Some(path) {
    if path.to_lower().has_suffix(".obj") && @fs.is_file(path) {
      println(short_obj(path, paired=false).stringify(escape_slash=false))
      return
    }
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
          "next": trial_next(path, c),
          "more": "docs/accept.md",
        }
        println(hint.stringify(escape_slash=false))
        return
      } else {
        println(short_directory(path).stringify(escape_slash=false))
        return
      }
    } else {
      path
    }
    let doc = read(entry)
    if doc is Object(m) && m.contains("packVersion") {
      println(short_pack(entry, doc).stringify(escape_slash=false))
      return
    }
    if doc is Object(m) && m.get("format") == Some("forge-record@1") {
      return guide_record(entry, doc)
    }
    initial = Some(doc)
  }
  let missing = []
  let project = discover(missing~)
  let sources = [
    "project",
    "examples",
    INDEX,
    "shelf",
    "methods",
    "styles",
    "policies",
  ].filter(path => @fs.path_exists(path))
  let issues = []
  let report : @core.Params = {
    "cwd": @env.current_dir().map(Json::string).unwrap_or(Json::null()),
    "sources": sources,
    "compiled": book.length(),
    "assets": project.asset_count(),
    "methods": method_index(issues).length(),
    "mount": "mount 短用法，mount --example | frames FILE ID 0.2 0.8 | docs/mount.md",
    "surface": "surface --example | surface FILE ID U V | docs/surface.md",
    "style": "search --in 资产 外观 | style FILE CARD NEW | docs/style.md",
    "detail": "detail FILE NEW --style STYLE --level far | docs/detail-level.md",
    "atlas": "python3 scripts/atlas.py index PLAN NEW | overview NEW | query NEW --near X Z R | edit NEW DRAFT --id ID --params @PATCH | diff NEW DRAFT --local | verify DRAFT FULL | impact NEW --road ID | update NEW PLAN NEXT [--full] | diff NEW AFTER (docs/atlas.md)",
    "reusePlan": "method-save FILE NAME@VERSION [--freeze] | method NAME@VERSION | method-use NAME@VERSION NEW [@PATCH]",
    "kept": shelf_index().length(),
    "discover": ["search 关键词", "show ID --brief", "show ID --example"],
    "build": [
      "overview FILE", "pack FILE DIR", "slots --example", "world-plan --example",
      "world-plan --grid-example",
    ],
    "land": {
      "start": "land --example",
      "space": "land PLAN --space @FILE",
      "preflight": "land PLAN --preflight",
      "intent": "land.intent[BATCH or BATCH/KEY].onFail = error or skip, optional try with offset / position / scale, docs/intent.md",
      "ask": { "size": [2, 3], "points": [[15, 7], [15, 12]] },
      "terrain": "flat | hills | 高度二维数组",
      "grass": "true 铺草，自动让开 roads、blocks、贴地水面和地基。想额外留白再用 [[255,0],[0,255]]",
      "bands": "land.bands[BATCH] 距道路、边界、高程、坡度和内外筛选，渐变见 docs/road-space.md",
      "route": "land PLAN --road ID",
      "path": "scene[].space = road id, docs/road-space.md",
      "roads": "auto 绕开 blocks | line 按控制点铺路",
      "avoid": "skip 跳过冲突 | error 拒绝冲突 | off 用自己的选择",
      "edit": "land FILE --expand",
      "protect": "land.protect accepts BATCH or BATCH/KEY",
      "inspect": "land FILE --id BATCH/KEY",
      "status": "land PLAN --status blocked | resolved | skipped | placed",
      "near": "land FILE --near X Z R [--batch NAME] [--skipped] [--limit N] [--offset N]",
      "point": "land FILE --point X Z",
      "all": "land FILE --candidates",
      "build": "world-plan FILE NEW",
      "more": "docs/land.md",
    },
    "placement": {
      "wild": "show forge/field@1 --example",
      "regular": "show forge/mask@1 --example",
      "custom": "slots --example",
      "customize": "slots FILE BATCH",
      "moves": [{ "id": "BATCH/KEY", "offset": [0, 0, -0.5] }],
      "register": "docs/authoring.md",
      "more": "docs/regions.md",
    },
    "observe": [
      "python3 scripts/observe.py PACK --camera CAM --watch ID --brief", "locate FILE 关键词",
      "locate FILE --id ID --save PICK",
    ],
    "edit": [
      "try-edit PICK @PATCH WORK", "accept WORK PACK NEW [--style STYLE]", "guide NEW/record.json",
      "rebuild RECORD NEXT_INPUT NEW [--follow-ground | --follow-mount]",
    ],
    "verify": [
      "check-edit WORK ORIGINAL_PACK", "world-diff PLAN NEXT_PLAN", "world-audit BEFORE AFTER",
      "world-preserve BASE ADOPTED NEXT-PLAN NEW",
    ],
    "reuse": ["keep PICK NAME@VERSION", "place NAME@VERSION - NEW"],
    "more": "docs/quick.md",
  }
  method_warnings(report, issues)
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
        "locate FILE 关键词", "locate FILE --id ID --save PICK", "locate FILE --near X Z RADIUS",
        "重名加 --zone KEY", "world-find FILE ZONE --id ID", "trace PLAN ID",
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
