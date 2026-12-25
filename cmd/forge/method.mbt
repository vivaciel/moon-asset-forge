///|
fn method_file(key : String) -> String raise {
  guard key.split("@").collect() is [name, version] &&
    name != "" &&
    version != "" &&
    key.length() <= 96 &&
    !key.contains_any(chars=".:/\\ \n\t\r\u0000") else {
    raise @core.Invalid("method: expected name@version without path separators")
  }
  let path = "methods/" + key + ".json"
  ignore(indexed_file(path, "method"))
  path
}

///|
fn read_method(key : String) -> @core.Params raise {
  let file = method_file(key)
  guard @fs.path_exists(file) else {
    raise @core.Invalid(
      file + ": missing method version, copy the exact file into methods/",
    )
  }
  guard read(file) is Object(saved) &&
    saved.get("sha256") is Some(String(expected)) &&
    saved.get("info") is Some(Object(info)) &&
    info.get("kind") == Some("method") &&
    info.get("id") == Some(Json::string(key)) else {
    raise @core.Invalid(file + ": invalid method or version")
  }
  saved.remove("sha256")
  guard snapshot_digest(Json::object(saved)) == expected else {
    raise @core.Invalid(
      file + ": method or dependency changed, save a new version",
    )
  }
  saved
}

///|
fn method_index(issues : Array[String]) -> Array[@core.Params] raise {
  let rows = []
  if @fs.path_exists("methods") {
    guard @fs.kind("methods", follow_symlink=false) == @fs.Directory else {
      raise @core.Invalid("expected methods directory")
    }
    let files = @fs.read_dir("methods").to_owned()
    files.sort()
    for name in files {
      guard name.strip_suffix(".json") is Some(key) else { continue }
      try {
        if read_method(key.to_owned())["info"] is Object(m) {
          rows.push(m)
        }
      } catch {
        _ => issues.push("methods/" + name)
      }
    }
  }
  rows
}

///|
fn method_input(value : String) -> Json raise {
  if value.strip_prefix("@") is Some(path) {
    read(path.to_owned())
  } else {
    @json.parse(value, reject_duplicate_keys=true)
  }
}

///|
fn show_method(
  info : @core.Params,
  book : @core.Catalog,
  saved : @core.Params,
) -> Unit {
  let m = info.copy()
  let key = m["id"]
  m["next"] = ["method-use", key, "NEW"]
  m["customize"] = "@PATCH: roads, assets, batches, spaces by id; land, zones, seed, edits, moves. docs/methods.md"
  if saved.get("inputs") is Some(Object(inputs)) {
    m["customize"] = "assets.ID.params 改定义，scene.ID.override.color 改顶层单件。已有 edits 优先，传 edits 会整表替换。method KEY --inputs | --deps | --plan"
    for name in ["assets", "mounts", "sweeps", "surfaces"] {
      if inputs.get(name) is Some(Array(items)) {
        m[name] = Json::array(items[:items.length().min(5)].to_owned())
        if items.length() > 5 {
          m["moreInputs"] = true
        }
      }
    }
    if inputs.get("surfaces") is Some(Array([String(id), ..])) {
      let example : @core.Params = Map([])
      example[id] = { "params": { "stepsU": 16, "stepsV": 8 } }
      m["patch"] = { "assets": Json::object(example) }
      m["show"] = ["show", "forge/surface@1"]
      if book.get("forge/surface@1") is Some(entry) {
        m["fields"] = Json::string(entry.fields.keys().collect().join(" "))
      }
    } else if inputs.get("sweeps") is Some(Array([String(id), ..])) {
      let example : @core.Params = Map([])
      example[id] = { "params": { "steps": 16 } }
      m["patch"] = { "assets": Json::object(example) }
      m["fields"] = "path bezier profiles stations steps up bands"
    }
  }
  if m.get("requires") is Some(Array(items)) {
    let missing = items.filter(v => v is String(name) && !book.contains(name))
    m["missingCode"] = Json::array(missing)
    if saved.contains("inputs") && items.length() > 5 {
      m["requiresCount"] = Json::number(items.length().to_double())
      m.remove("requires")
      m["missingCodeCount"] = Json::number(missing.length().to_double())
      m["missingCode"] = Json::array(
        missing[:missing.length().min(5)].to_owned(),
      )
    }
  }
  println(Json::object(m).stringify(escape_slash=false))
}

///|
fn method_save(
  book : @core.Catalog,
  file : String,
  key : String,
  flags : ArrayView[String],
) -> Unit raise {
  let path = method_file(key)
  ensure_new(path)
  let mut freeze = false
  let mut meta = None
  let mut i = 0
  while i < flags.length() {
    match flags[i] {
      "--freeze" if !freeze => freeze = true
      "--about" if meta is None && i + 1 < flags.length() => {
        i += 1
        meta = Some(method_input(flags[i]))
      }
      _ =>
        raise @core.Invalid(
          "method-save FILE NAME@VERSION [--about JSON] [--freeze]",
        )
    }
    i += 1
  }
  let input = read(file)
  let project = discover(missing=[])
  let about = meta.unwrap_or(Json::empty_object())
  let result = if is_plan(input) {
    project.save_method(input, key, book, about~, freeze~)
  } else {
    if freeze {
      raise @core.Invalid(
        "--freeze fixes world plan slots only. Use keep for one instance or pack for geometry",
      )
    }
    project.save_construction(input, key, book, about~)
  }
  guard result is Object(record) && record.get("info") is Some(Object(info)) else {
    raise @core.Invalid("invalid method")
  }
  record["sha256"] = Json::string(snapshot_digest(result))
  make_dir("methods")
  save_new(path, result)
  println(
    (
      {
        "file": path,
        "mode": info["mode"],
        "verified": info["verified"],
        "next": ["method", key],
      } : Json).stringify(escape_slash=false),
  )
}

///|
fn method_use(
  book : @core.Catalog,
  key : String,
  dir : String,
  flags : ArrayView[String],
) -> Unit raise {
  ensure_new(dir)
  let saved = read_method(key)
  let patch = match flags {
    [] => Json::empty_object()
    [value] => method_input(value)
    _ => raise @core.Invalid("method-use NAME@VERSION NEW [@PATCH]")
  }
  let project = discover(missing=[])
  if saved.get("format") == Some("forge-construction@1") {
    let (input, scene) = project.use_construction(
      Json::object(saved),
      patch,
      book,
    )
    let pack = scene.pack()
    let (path, _) = write_pack(pack, dir, "", exclusive=true)
    let copy = dir + "/result.json"
    save_new(copy, input)
    let report : Json = {
      "method": key,
      "copy": copy,
      "pack": path,
      "instances": scene.count(),
      "prototypes": pack.meshes.length(),
      "warnings": scene.warnings,
      "next": ["locate", copy],
      "build": ["build", copy, "NEW"],
    }
    if report is Object(r) &&
      saved.get("inputs") is Some(Object(inputs)) &&
      inputs.get("mounts") is Some(Array([_, ..])) {
      r["orientation"] = if inputs.contains("surfaces") {
        ["surface", "--help"]
      } else {
        ["mount"]
      }
    }
    println(report.stringify(escape_slash=false))
    return
  }
  let (input, plan) = project.use_method(Json::object(saved), patch, book)
  let mut audit = None
  if saved["plan"] is Object(data) &&
    data.get("edits") is Some(Array(edits)) &&
    !edits.is_empty() {
    let prior = project.world_plan(saved["plan"], book)
    let report = @recipe.World::new(prior.world).audit(
      @recipe.World::new(plan.world),
      book,
      file => (prior.recipes[file], project.expand(prior.recipes[file])),
      file => (plan.recipes[file], project.expand(plan.recipes[file])),
    )
    audit = Some(report)
  }
  let report = write_plan(plan, input, dir)
  if report is Object(m) {
    m["method"] = Json::string(key)
    if audit is Some(Object(a)) {
      let short : @core.Params = Map([])
      for k in ["ok", "complete", "conflicts", "issues", "modified", "edits"] {
        if a.get(k) is Some(v) {
          short[k] = v
        }
      }
      m["audit"] = Json::object(short)
    }
  }
  println(report.stringify(escape_slash=false))
}

///|
fn method_warnings(report : @core.Params, issues : Array[String]) -> Unit {
  if !issues.is_empty() {
    report["invalidMethods"] = {
      "total": issues.length(),
      "files": issues[:issues.length().min(3)].to_owned(),
    }
  }
}

///|
fn method_help() -> Unit {
  let card : Json = {
    "find": "forge search 关键词 → forge method 名称@版本",
    "save": "forge method-save a.json rig@1 --about '{\"tags\":[\"沿线部件\"]}'",
    "use": "forge method-use rig@1 new [@PATCH]",
    "scope": "普通配方重算成 result.json 和 pack.json，--deps 看代码，--inputs 看改法，--plan 取源。区域计划可加 --freeze 固定采样点。复制 methods 下对应文件到新项目",
  }
  println(card.stringify(escape_slash=false))
}
