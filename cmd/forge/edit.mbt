///|
/// Re-resolve the saved query, including the optional labels, uniqueness
/// across pages, exact asset, inherited values, parent poses and overrides.
fn try_edit(
  book : @core.Catalog,
  path : String,
  patch : String,
  work : String,
  details? : ReplyFile,
) -> Unit raise {
  ensure_new(work)
  let picked = read(path)
  let (original, id, _) = resolve_pick(book, path, picked)
  let delta = if patch.strip_prefix("@") is Some(file) {
    read(file.to_owned())
  } else {
    @json.parse(patch, reject_duplicate_keys=true)
  }
  guard delta is Object(m) && !m.is_empty() else {
    raise @core.Invalid("expected nonempty parameter object")
  }
  let report = original.scene.focus_scope(
    original.expanded,
    id,
    { ".": delta },
    book,
    zone?=original.region,
  )
  if picked is Object(p) &&
    p.get("query") is Some(Object(q)) &&
    q.get("style") is Some(style) &&
    report is Object(r) {
    r["checkStyle"] = style
  }
  save_trial(book, { original, report, }, work, None, true, details?, picked~)
}

///|
/// Compare only against paths from a rebuilt, trusted manifest. Re-running
/// verification is read-only when the output folder already exists.
fn verify_pack(manifest : String, expected : @recipe.Pack) -> Unit raise {
  if read(manifest) != expected.manifest {
    raise @core.Invalid(
      manifest + ": pack differs from current recipe, zone or style",
    )
  }
  for key, raw in expected.meshes {
    let path = folder(manifest) + "meshes/" + key + ".json"
    if @fs.read_file_to_string(path) != raw {
      raise @core.Invalid(path + ": prototype content mismatch")
    }
  }
}

///|
fn check_edit(
  book : @core.Catalog,
  work : String,
  pack : String,
  style : String?,
  copy : String?,
  details? : ReplyFile,
) -> Unit raise {
  let job = load_workspace(book, work, copy, false)
  let trial = evaluate_edit(book, job, false)
  if read(job.copy) != trial.result ||
    (trial.fork is Some(file) && read(file) != trial.template) {
    raise @core.Invalid(job.copy + ": copy differs from current edit")
  }
  if @fs.path_exists(work + "/report.json") {
    check_round(work, job.original.scene, trial.scene, job.id)
  }
  let bindings = match style {
    Some(file) => read(file)
    None => Json::empty_object()
  }
  let before = job.original.scene.pack(
    style=bindings,
    zone?=job.original.region,
  )
  verify_pack(pack, before)
  let region = match job.zone {
    Some(key) => Some(@recipe.World::new(trial.result).zone(key))
    None => None
  }
  let after = trial.scene.pack(style=bindings, zone?=region)
  let report = job.original.scene.pack_impact(
    trial.scene,
    job.id,
    before,
    after,
  )
  let dir = work + "/verified"
  let suffix = job.zone.map(z => "-" + z).unwrap_or("")
  let manifest = dir + "/pack" + suffix + ".json"
  if !@fs.path_exists(dir) {
    @fs.create_dir(dir)
    ignore(write_pack(after, dir, suffix, exclusive=true))
  }
  verify_pack(manifest, after)
  if report is Object(r) {
    r["pack"] = Json::string(manifest)
    r["zone"] = job.zone.map(Json::string).unwrap_or(Json::null())
    r["copy"] = Json::string(job.copy)
    r["prototypes"] = Json::number(after.meshes.length().to_double())
  }
  reply(report, details)
}

///|
fn resolve_pick(
  book : @core.Catalog,
  path : String,
  picked : Json,
) -> (Selection, String, String) raise {
  guard picked is Object(p) &&
    p.get("query") is Some(query) &&
    p.get("context") is Some(Object(c)) &&
    c.get("file") is Some(String(file)) else {
    raise @core.Invalid(path + ": expected a saved locate result")
  }
  let zone = if p.get("worldSearch") != Some(true) &&
    c.get("zone") is Some(String(key)) {
    Some(key)
  } else {
    None
  }
  // Format 1 stores the optional path as null or a one-element array.
  let labels = if p.get("labels") is Some(Array([String(s)])) {
    Some(s)
  } else {
    None
  }
  let found = locate_request(book, file, zone, labels, query, true)
  guard found.pick == Some(picked) &&
    found.selection is Some(original) &&
    p.get("hit") is Some(Object(hit)) &&
    hit.get("id") is Some(String(id)) else {
    raise @core.Invalid(
      path + ": stale or ambiguous selection, run locate again",
    )
  }
  (original, id, file)
}
