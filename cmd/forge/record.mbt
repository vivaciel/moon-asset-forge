///|
/// The record is append-only by construction. Each new directory holds
/// its entire ordered history. No earlier work directories are evaluated.
priv struct History {
  kind : String
  rounds : Array[Json]
  snapshots : Array[Json]
  style : Json
  meta : @core.Params
}

///|
fn read_history(doc : Json) -> History raise {
  guard doc is Object(m) &&
    m.get("format") == Some("forge-record@1") &&
    m.get("sha256") is Some(String(digest)) &&
    m.get("kind") is Some(String(kind)) &&
    (kind == "world" || kind == "recipe") &&
    m.get("style") is Some(Object(style)) &&
    m.get("copy") is Some(String(_)) &&
    m.get("source") is Some(String(_)) &&
    m.get("target") is Some(String(_)) &&
    m.get("copyDigest") is Some(String(_)) &&
    m.get("rounds") is Some(Array(rounds)) &&
    !rounds.is_empty() &&
    m.get("count") == Some(Json::number(rounds.length().to_double())) else {
    raise @core.Invalid("invalid or incomplete adoption record")
  }
  let data = m.copy()
  data.remove("sha256")
  if snapshot_digest(Json::object(data)) != digest {
    raise @core.Invalid("damaged adoption record")
  }
  let snapshots = []
  let format = if kind == "world" {
    "world-preserve@1"
  } else {
    "recipe-preserve@1"
  }
  let mut prior = Json::null()
  for i, row in rounds {
    guard row is Object(r) &&
      r.get("number") == Some(Json::number((i + 1).to_double())) &&
      r.get("prior") == Some(prior) &&
      r.get("snapshot") is Some(Object(item)) &&
      item.get("format") == Some(Json::string(format)) &&
      item.get("issues") == Some([]) &&
      item.get("changes") is Some(Array(changes)) &&
      !changes.is_empty() &&
      item.get("targets") == Some(Json::number(changes.length().to_double())) else {
      raise @core.Invalid("missing, invalid or out-of-order adoption round")
    }
    snapshots.push(Json::object(item))
    prior = Json::string(snapshot_digest(row))
  }
  let current = if m.get("mountBaseline") is Some(facts) {
    guard kind == "recipe" && !m.contains("groundBaseline") else {
      raise @core.Invalid("unexpected mount baseline")
    }
    @recipe.align_mount(snapshots, facts)
  } else if m.get("groundBaseline") is Some(facts) {
    let (aligned, _) = @recipe.align_ground(snapshots, facts, require_all=false)
    aligned
  } else {
    snapshots
  }
  { kind, rounds, snapshots: current, style: Json::object(style), meta: m, }
}

///|
fn author_digest(
  project : @recipe.Project,
  input : Json,
  copy : Json,
) -> String raise {
  snapshot_digest({
    "input": input,
    "resolved": project.expand(input),
    "copy": copy,
  })
}

///|
fn guide_record(path : String, doc : Json) -> Unit raise {
  let history = read_history(doc)
  let m = history.meta
  let current = m.get_or_default("currentInput", m["copy"])
  fn available(value : Json) -> Bool {
    value is String(name) && (@fs.is_file(name) catch { _ => false })
  }
  let summary : Json = {
    "kind": "record",
    "sourceAvailable": available(m["source"]),
    "currentInputAvailable": available(current),
    "type": history.kind,
    "status": "recorded",
    "rounds": history.rounds.length(),
    "source": m["source"],
    "copy": m["copy"],
    "target": m["target"],
    "zone": m.get_or_default("zone", Json::null()),
    "pack": m.get_or_default("pack", Json::null()),
    "pick": m.get_or_default("pick", Json::null()),
    "statusScope": "record only",
    "currentInput": current,
    "next": ["rebuild", path, "NEXT_INPUT", "NEW"],
    "more": "docs/accept.md",
  }
  println(summary.stringify(escape_slash=false))
}

///|
fn author_output(
  book : @core.Catalog,
  project : @recipe.Project,
  dir : String,
  input : Json,
  plan : @recipe.WorldPlan?,
  source : String,
  id : String,
  history : History,
  report : @core.Params,
  ok : Bool,
  approved? : @recipe.Pack,
) -> Unit raise {
  let world = plan is Some(_)
  let copy = dir + (if world { "/world.json" } else { "/result.json" })
  let mut zone = None
  let mut data = input
  let mut raw = input
  let warnings = match plan {
    Some(p) => {
      data = p.world
      if ok {
        guard id.split("/").take(2).collect() is [a, b] else {
          raise @core.Invalid("expected global ID")
        }
        let root = Json::string(a.to_owned() + "/" + b.to_owned())
        guard p.slots
          .iter()
          .find_first(slot => slot is Object(s) && s.get("id") == Some(root))
          is Some(Object(row)) &&
          row.get("zone") is Some(String(key)) else {
          raise @core.Invalid(id + ": missing global root")
        }
        let part = @recipe.World::new(data).zone(key)
        raw = p.recipes[part.file]
        zone = Some(part)
      }
      p.warnings
    }
    None => @recipe.build(project.expand(input), book).warnings
  }
  let key = zone.map(z => z.id)
  let summary : @core.Params = {
    "ok": ok,
    "complete": ok,
    "rounds": history.rounds.length(),
    "copy": copy,
    "report": dir + "/report.json",
    "warningCount": warnings.length(),
    "verifiedFields": report["verifiedFields"],
    "conflicts": report["conflicts"],
    "unchecked": ["visibility", "assembly"],
  }
  if report.get("mountBaseline") is Some(Object(facts)) {
    summary["mountTargets"] = Json::number(facts.length().to_double())
  }
  if report.get("ground") is Some(Array(rows)) {
    summary["groundCount"] = Json::number(rows.length().to_double())
    summary["ground"] = Json::array(rows[:rows.length().min(3)].to_owned())
  }
  if report.get("matchedRounds") is Some(prefix) {
    summary["matchedRounds"] = prefix
  }
  if world {
    summary["plan"] = Json::string(dir + "/plan.json")
  }
  let pack = if ok {
    let expanded = project.expand(raw)
    let scene = match zone {
      Some(z) => z.build(expanded, book)
      None => @recipe.build(expanded, book)
    }
    let actual = scene.pack(style=history.style, zone?)
    if approved is Some(reference) &&
      (
        reference.manifest != actual.manifest ||
        reference.meshes != actual.meshes
      ) {
      raise @core.Invalid("adopted output differs from verified trial")
    }
    Some(actual)
  } else {
    None
  }
  if plan is Some(p) {
    ignore(write_plan(p, input, dir))
  } else {
    @fs.create_dir(dir)
    save_new(copy, input)
  }
  report["format"] = "author-result@1"
  report["warnings"] = Json::array(warnings.map(Json::string))
  report["copy"] = Json::string(copy)
  report["ok"] = Json::boolean(ok)
  if pack is Some(checked) {
    if read(copy) != data ||
      (zone is Some(z) && read(dir + "/" + z.file) != raw) {
      raise @core.Invalid("copy changed while writing")
    }
    let style = dir + "/style.json"
    save_new(style, history.style)
    let (manifest, _) = write_pack(
      checked,
      dir,
      key.map(s => "-" + s).unwrap_or(""),
      exclusive=true,
    )
    verify_pack(manifest, checked)
    let selected = locate_request(
      book,
      copy,
      key,
      None,
      { "id": id, "style": style, "pin": true },
      true,
    )
    guard selected.pick is Some(pick) else {
      raise @core.Invalid(id + ": no adopted selection")
    }
    let pick_file = dir + "/pick.json"
    save_new(pick_file, pick)
    let meta : @core.Params = {
      "format": "forge-record@1",
      "kind": history.kind,
      "source": source,
      "copy": copy,
      "currentInput": if world {
        Json::string(dir + "/plan.json")
      } else {
        Json::string(copy)
      },
      "copyDigest": author_digest(project, input, data),
      "style": history.style,
      "pack": manifest,
      "target": id,
      "zone": key.map(Json::string).unwrap_or(Json::null()),
      "pick": pick_file,
      "count": history.rounds.length(),
      "rounds": history.rounds,
    }
    if history.meta.get("mountBaseline") is Some(proof) {
      meta["mountBaseline"] = proof
    }
    if history.meta.get("groundBaseline") is Some(proof) {
      meta["groundBaseline"] = proof
    }
    let record = Json::object(meta)
    let digest = snapshot_digest(record)
    meta["sha256"] = Json::string(digest)
    ignore(read_history(record))
    let path = dir + "/record.json"
    report["recordDigest"] = Json::string(digest)
    save_new(dir + "/report.json", Json::object(report))
    // Commit marker last. No failed check can publish a new head.
    save_new(path, record)
    summary["record"] = Json::string(path)
    summary["pick"] = Json::string(pick_file)
    summary["pack"] = Json::string(manifest)
    summary["style"] = Json::string(style)
    summary["target"] = Json::string(id)
    summary["zone"] = meta["zone"]
    if report.get("impact") is Some(Object(impact)) {
      summary["changed"] = impact["changed"]
      summary["unchanged"] = impact["unchanged"]
    }
    summary["next"] = ["try-edit", pick_file, "@PATCH", "WORK"]
  } else {
    save_new(dir + "/report.json", Json::object(report))
    summary["status"] = "candidate"
    summary["next"] = "review conflicts before adoption"
    if report.get("rounds") is Some(Array(rounds)) {
      let hints : Array[Json] = []
      for i, r in rounds {
        if r is Object(m) && m.get("issues") is Some(Array(issues)) {
          for issue in issues {
            guard hints.length() < 3 && issue is Object(item) else { break }
            let hint : @core.Params = { "round": i + 1 }
            for k in ["id", "kind", "field", "child", "zone"] {
              if item.get(k) is Some(v) {
                hint[k] = v
              }
            }
            hints.push(Json::object(hint))
          }
        }
      }
      summary["issues"] = Json::array(hints)
    }
  }
  println(Json::object(summary).stringify(escape_slash=false))
}
