///|
fn capture_world(
  book : @core.Catalog,
  project : @recipe.Project,
  base : String,
  adopted : String,
) -> Json raise {
  let source = folder(base) + "plan.json"
  if !@fs.path_exists(source) {
    raise @core.Invalid(
      "world-preserve requires a world-plan baseline with adjacent plan.json (ordinary world IDs may repeat)",
    )
  }
  let doc = project.capture_world(
    read(source),
    @recipe.World::new(read(base)),
    @recipe.World::new(read(adopted)),
    name => read(folder(base) + name),
    name => read(folder(adopted) + name),
    book,
  )
  guard doc is Object(m) else { raise @core.Invalid("invalid snapshot") }
  m["source"] = { "plan": source, "base": base, "adopted": adopted }
  let digest = snapshot_digest(doc)
  m["sha256"] = Json::string(digest)
  doc
}

///|
fn world_preserve(book : @core.Catalog, args : ArrayView[String]) -> Unit raise {
  let project = discover(missing=[])
  let (snapshot, file, dir, frozen) = match args {
    [base, adopted, "--snapshot", file] => {
      ensure_new(file)
      let snapshot = capture_world(book, project, base, adopted)
      guard snapshot is Object(m) && m.get("issues") is Some(Array(issues)) else {
        raise @core.Invalid("invalid snapshot")
      }
      save_new(file, snapshot)
      let result : Json = {
        "snapshot": file,
        "ok": issues.is_empty(),
        "targets": m["targets"],
        "conflicts": issues.length(),
        "scope": "ordinary edits",
        "dependencies": "resolved now",
        "geometry": false,
        "style": false,
        "next": ["world-preserve", "--from", file, "NEXT-PLAN.json", "NEW"],
      }
      println(result.stringify(escape_slash=false))
      return
    }
    ["--from", snapshot, file, dir] => (read(snapshot), file, dir, true)
    [base, adopted, file, dir] =>
      (capture_world(book, project, base, adopted), file, dir, false)
    _ =>
      raise @core.Invalid(
        "world-preserve BASE ADOPTED NEXT-PLAN NEW | BASE ADOPTED --snapshot FILE | --from FILE NEXT-PLAN NEW",
      )
  }
  ensure_new(dir)
  if frozen {
    guard snapshot is Object(s) && s.get("sha256") is Some(String(digest)) else {
      raise @core.Invalid("missing snapshot checksum")
    }
    let content = s.copy()
    content.remove("sha256")
    if snapshot_digest(Json::object(content)) != digest {
      raise @core.Invalid(
        "damaged snapshot: checksum mismatch, recapture the adopted copy",
      )
    }
  }
  let preserved = project.preserve_world(snapshot, read(file), book)
  guard preserved.report is Object(report) &&
    report.get("issues") is Some(Array(issues)) else {
    raise @core.Invalid("invalid preservation report")
  }
  let full = report.copy()
  full["warningCount"] = Json::number(
    preserved.plan.warnings.length().to_double(),
  )
  full["warnings"] = Json::array(preserved.plan.warnings.map(Json::string))
  full["input"] = Json::string(file)
  full["dependencies"] = if frozen { "snapshot" } else { "resolved now" }
  full["plan"] = Json::string(dir + "/plan.json")
  full["world"] = Json::string(dir + "/world.json")
  full["snapshot"] = Json::string(dir + "/snapshot.json")
  full["report"] = Json::string(dir + "/report.json")
  if snapshot is Object(s) && s.get("source") is Some(origin) {
    full["source"] = origin
  }
  ignore(write_plan(preserved.plan, preserved.input, dir))
  save_new(dir + "/snapshot.json", snapshot)
  save_new(dir + "/report.json", Json::object(full))
  let short = full.copy()
  short.remove("fields")
  short.remove("source")
  let warnings = preserved.plan.warnings
  short["warnings"] = Json::array(
    warnings[:warnings.length().min(3)].map(Json::string),
  )
  let examples : Array[Json] = []
  for issue in issues[:issues.length().min(3)] {
    if issue is Object(row) {
      let hint = row.copy()
      for key in ["targets", "unchecked", "base", "adopted", "next", "observed"] {
        hint.remove(key)
      }
      examples.push(Json::object(hint))
    }
  }
  short["issues"] = Json::array(examples)
  short["omitted"] = Json::number(
    (issues.length() - examples.length()).to_double(),
  )
  short["next"] = if issues.is_empty() {
    ["world-plan", dir + "/plan.json", "NEW"]
  } else {
    "review report.json before adoption"
  }
  println(Json::object(short).stringify(escape_slash=false))
}
