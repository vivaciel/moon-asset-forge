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
fn show_method(info : @core.Params, book : @core.Catalog) -> Unit {
  let m = info.copy()
  let key = m["id"]
  m["next"] = ["method-use", key, "NEW"]
  m["customize"] = "@PATCH: roads, assets, batches, spaces by id; land, zones, seed, edits, moves. docs/methods.md"
  if m.get("requires") is Some(Array(items)) {
    m["missingCode"] = Json::array(
      items.filter(v => v is String(name) && !book.contains(name)),
    )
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
          "method-save PLAN NAME@VERSION [--about JSON] [--freeze]",
        )
    }
    i += 1
  }
  let result = discover(missing=[]).save_method(
    read(file),
    key,
    book,
    about=meta.unwrap_or(Json::empty_object()),
    freeze~,
  )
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
