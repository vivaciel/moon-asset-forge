///|
fn take_basis(
  book : @core.Catalog,
  pick : Json,
  work : Json,
  look~ : Bool = false,
) -> (Selection, String, String, Json) raise {
  let (selection, id, file) = resolve_pick(book, "source", pick)
  guard selection.region is None else {
    raise @core.Invalid("take expects a recipe, not a zone")
  }
  let writes = match work {
    Null => None
    String(dir) => {
      let job = load_workspace(book, dir, Some(file), false)
      guard job.swap is None && job.zone is None else {
        raise @core.Invalid("expected parameter edits in a recipe")
      }
      let trial = evaluate_edit(book, job, false)
      if trial.result != selection.source {
        raise @core.Invalid("source differs from adopted work")
      }
      if @fs.path_exists(dir + "/report.json") {
        check_round(dir, job.original.scene, trial.scene, job.id)
      }
      Some(trial.changes)
    }
    _ => raise @core.Invalid("invalid work")
  }
  let basis = selection.scene.take(id, writes?)
  if look && basis is Object(m) {
    if work != Json::null() {
      raise @core.Invalid("choose either --look or --work")
    }
    m["mode"] = "look"
    m["edit"] = Json::empty_object()
  }
  (selection, id, file, basis)
}

///|
fn take_edit(
  book : @core.Catalog,
  path : String,
  dest : String,
  work : Json,
  look~ : Bool = false,
) -> Unit raise {
  ensure_new(dest)
  check_destination(dest)
  let pick = read(path)
  let (_, _, _, basis) = take_basis(book, pick, work, look~)
  guard basis is Object(m) &&
    m.get("edit") is Some(Object(edit)) &&
    (look || !edit.is_empty()) else {
    raise @core.Invalid("no explicit edits in selection")
  }
  let record : Json = {
    "format": 1,
    "edit": Json::object(edit),
    "basis": basis,
    "pick": pick,
    "work": work,
  }
  save_new(dest, record)
  let summary = m.copy()
  summary["saved"] = Json::string(dest)
  if edit.length() > 6 {
    summary["edit"] = Json::object(Map::from_iter(edit.iter().take(6)))
    summary["omitted"] = Json::number((edit.length() - 6).to_double())
  }
  println(Json::object(summary).stringify(escape_slash=false))
}

///|
fn reuse_edit(
  book : @core.Catalog,
  path : String,
  dir : String,
  flags : ArrayView[String],
) -> Unit raise {
  ensure_new(dir)
  let mut i = 0
  let mut style = None
  let mut file = None
  while i + 1 < flags.length() {
    match flags[i] {
      "--style" if style is None => style = Some(read(flags[i + 1]))
      "--file" if file is None => file = Some(flags[i + 1])
      _ => break
    }
    i += 2
  }
  guard i + 1 < flags.length() &&
    (
      flags[i] == "--to" ||
      flags[i] == "--ids" ||
      (flags[i] == "--set" && i + 2 == flags.length())
    ) else {
    raise @core.Invalid(
      "reuse INTENT NEW [--style FILE] [--file FILE] (--to PICK... | --ids ID... | --set SET)",
    )
  }
  let (original, id, origin, look, edit) = read_intent(book, path)
  let input = file.unwrap_or(origin)
  let selection = if input == origin {
    original
  } else {
    let candidate = select_instance(book, input, None, id)
    guard candidate.context is Object(c) && original.context is Object(o) else {
      raise @core.Invalid("missing selection")
    }
    let check = c.copy()
    check["file"] = o["file"]
    if check != o {
      raise @core.Invalid("stale source in target file")
    }
    candidate
  }
  apply_reuse(
    book,
    selection.source,
    selection.expanded,
    selection.scene,
    id,
    edit,
    look,
    style,
    input,
    flags[i:],
    path,
    dir,
    None,
  )
}

///|
fn read_intent(
  book : @core.Catalog,
  path : String,
) -> (Selection, String, String, Bool, Json) raise {
  guard read(path) is Object(m) &&
    m.get("format") == Some(1) &&
    m.get("pick") is Some(pick) &&
    m.get("work") is Some(work) &&
    m.get("edit") is Some(Object(edit)) else {
    raise @core.Invalid("expected saved take record")
  }
  let look = m.get("basis") is Some(Object(record)) &&
    record.get("mode") == Some("look")
  let (original, id, origin, basis) = take_basis(book, pick, work, look~)
  guard m.get("basis") == Some(basis) &&
    basis is Object(b) &&
    b.get("edit") is Some(Object(allowed)) else {
    raise @core.Invalid("stale intent, run take again")
  }
  for key, value in edit {
    guard allowed.get(key) is Some(Object(a)) &&
      value is Object(v) &&
      !v.is_empty() &&
      v.keys().all(k => a.contains(k)) else {
      raise @core.Invalid(key + ": outside saved intent")
    }
  }
  if edit != allowed {
    guard original.context is Object(c) && c.get("focus") is Some(snapshot) else {
      raise @core.Invalid("missing focus")
    }
    ignore(@recipe.preview_focus(snapshot, Json::object(edit), book))
  }
  (original, id, origin, look, Json::object(edit))
}

///|
fn apply_reuse(
  book : @core.Catalog,
  raw : Json,
  expanded : Json,
  scene : @recipe.Scene,
  id : String,
  edit : Json,
  look : Bool,
  style : Json?,
  input : String,
  flags : ArrayView[String],
  path : String,
  dir : String,
  donor : @recipe.Kept?,
) -> Unit raise {
  let i = 0
  let targets = []
  let mut skipped = false
  for arg in flags[i + 1:] {
    if flags[i] == "--set" {
      for key in resolve_set(book, arg, input, raw) {
        if donor is None && key == id {
          skipped = true
        } else {
          targets.push(key)
        }
      }
      if targets.is_empty() {
        raise @core.Invalid("only the source matched")
      }
    } else if flags[i] == "--to" {
      let (dest, key, f) = resolve_pick(book, arg, read(arg))
      if f != input || dest.region is Some(_) || dest.source != raw {
        raise @core.Invalid(arg + ": target belongs to another recipe")
      }
      targets.push(key)
    } else {
      targets.push(arg)
    }
  }
  let batch = scene.reuse(
    raw,
    expanded,
    book,
    id,
    edit,
    targets,
    style?,
    look~,
    donor?,
  )
  guard batch.report is Object(report) else {
    raise @core.Invalid("invalid reuse report")
  }
  if donor is Some(_) {
    report["source"] = Json::string(path)
  }
  if flags[i] == "--set" {
    report["set"] = Json::string(flags[i + 1])
    report["sourceSkipped"] = Json::boolean(skipped)
    report["requested"] = Json::number(targets.length().to_double())
  }
  if look {
    report["mode"] = "look"
    report["styleInput"] = if style is None {
      Json::string("default")
    } else {
      Json::string("provided")
    }
  }
  write_reuse(batch, path, dir, flags[i] == "--set")
}

///|
fn write_reuse(
  batch : @recipe.Reuse,
  path : String,
  dir : String,
  group : Bool,
) -> Unit raise {
  guard batch.report is Object(report) &&
    report.get("targets") is Some(Array(rows)) else {
    raise @core.Invalid("invalid result")
  }
  @fs.create_dir(dir)
  if batch.copy is Some(doc) && batch.pack is Some(pack) {
    let copy = dir + "/result.json"
    save_new(copy, doc)
    let (manifest, _) = write_pack(pack, dir, "", exclusive=true)
    verify_pack(manifest, pack)
    if read(copy) != doc {
      raise @core.Invalid("candidate copy mismatch")
    }
    report["copy"] = Json::string(copy)
    report["pack"] = Json::string(manifest)
    if batch.style is Some(bindings) {
      let path = dir + "/style.json"
      save_new(path, bindings)
      if read(path) != bindings {
        raise @core.Invalid("candidate style mismatch")
      }
      report["style"] = Json::string(path)
    }
  }
  report["report"] = Json::string(dir + "/report.json")
  report["intent"] = Json::string(path)
  save_new(dir + "/report.json", batch.report)
  let summary = report.copy()
  let sample = if group {
    // Surface exceptions before repeated successes, even on the last page.
    let examples = []
    for status in ["conflict", "unchecked", "applied", "same"] {
      if rows
        .iter()
        .find_first(r => {
          r is Object(m) && m.get("status") == Some(Json::string(status))
        })
        is Some(row) {
        examples.push(row)
      }
    }
    examples
  } else {
    rows[:rows.length().min(6)].to_owned()
  }
  summary["targets"] = Json::array(sample)
  summary["omitted"] = Json::number(
    (rows.length() - sample.length()).to_double(),
  )
  if summary.get("impact") is Some(Object(impact)) {
    let copy = impact.copy()
    copy.remove("scope")
    if group &&
      copy.get("changes") is Some(Array(diff)) &&
      diff.length() > 2 &&
      copy.get("omitted") is Some(Number(omitted, ..)) {
      copy["changes"] = Json::array(diff[:2].to_owned())
      copy["omitted"] = Json::number(omitted + (diff.length() - 2).to_double())
    }
    summary["impact"] = Json::object(copy)
  }
  println(Json::object(summary).stringify(escape_slash=false))
}
