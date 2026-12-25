///|
fn accept_work(
  book : @core.Catalog,
  work : String,
  pack : String,
  dir : String,
  flags : ArrayView[String],
) -> Unit raise {
  separate_work(work, dir)
  let mut style = None
  let mut previous = None
  for i = 0; i < flags.length(); i = i + 2 {
    guard i + 1 < flags.length() else {
      raise @core.Invalid("expected --style FILE or --after RECORD")
    }
    match flags[i] {
      "--style" if style is None => style = Some(read(flags[i + 1]))
      "--after" if previous is None => previous = Some(flags[i + 1])
      _ =>
        raise @core.Invalid(
          "accept WORK ORIGINAL_PACK NEW [--style FILE] [--after RECORD]",
        )
    }
  }
  let job = load_workspace(book, work, None, false)
  guard job.swap is None &&
    job.original.context is Object(c) &&
    c.get("file") is Some(String(file)) else {
    raise @core.Invalid(
      "accept supports parameter edits only, review swaps with focus-apply",
    )
  }
  let project = discover(missing=[])
  let base = job.original.source
  let kind = if job.zone is Some(_) { "world" } else { "recipe" }
  let input = if job.zone is Some(_) {
    let source = folder(file) + "plan.json"
    if !@fs.path_exists(source) {
      raise @core.Invalid(
        "accept requires world-plan output with plan.json; use focus-apply for manual zones",
      )
    }
    read(source)
  } else {
    base
  }
  let signature = author_digest(project, input, base)
  let rounds : Array[Json] = []
  let snapshots : Array[Json] = []
  let adjacent = folder(file) + "record.json"
  let mut prior = Json::null()
  let mut stored = None
  if file.has_suffix("/result.json") ||
    file.has_suffix("/world.json") ||
    file == "world.json" ||
    file == "result.json" {
    if @fs.path_exists(adjacent) {
      stored = Some(adjacent)
    }
    let report = folder(file) + "report.json"
    if @fs.path_exists(report) &&
      read(report) is Object(meta) &&
      meta.get("format") == Some("author-result@1") {
      guard meta.get("ok") == Some(true) && stored is Some(_) else {
        raise @core.Invalid("unresolved candidate or missing record")
      }
    }
  }
  let mut parent_style = None
  if (if previous is Some(_) { previous } else { stored }) is Some(path) {
    let history = read_history(read(path))
    let m = history.meta
    guard history.kind == kind &&
      m.get("copy") is Some(String(old)) &&
      @fs.identity(old) == @fs.identity(file) &&
      m.get("copyDigest") == Some(Json::string(signature)) &&
      (stored is None || read(adjacent) == Json::object(m)) else {
      raise @core.Invalid("stale record or wrong adoption source")
    }
    rounds.append(history.rounds)
    snapshots.append(history.snapshots)
    parent_style = Some(history.style)
    prior = Json::string(snapshot_digest(rounds[rounds.length() - 1]))
  }
  let mut id = job.id
  if optional_doc(work + "/selection.json") is Some(pick) {
    let (_, selected, origin) = resolve_pick(book, work, pick)
    guard origin == file && (selected == id || selected.has_prefix(id + "/")) else {
      raise @core.Invalid("selection does not match trial")
    }
    id = selected
    style = selection_style(pick, style)
  }
  let bindings = style.unwrap_or(parent_style.unwrap_or(Json::empty_object()))
  if parent_style is Some(old) && old != bindings {
    raise @core.Invalid("style changed since adoption; inspect separately")
  }
  let trial = evaluate_edit(book, job, false)
  if @fs.path_exists(work + "/report.json") {
    check_round(work, job.original.scene, trial.scene, job.id)
  } else {
    verify_pack(work + "/preview/pack.json", trial.isolated.pack())
  }
  let before = job.original.scene.pack(
    style=bindings,
    zone?=job.original.region,
  )
  verify_pack(pack, before)
  let after = trial.scene.pack(style=bindings, zone?=job.original.region)
  let impact = job.original.scene.pack_impact(
    trial.scene,
    job.id,
    before,
    after,
  )
  let (snapshot, merged, plan) = if job.zone is Some(_) {
    let source = @recipe.World::new(base)
    fn load(name : String) -> Json raise {
      read(folder(file) + name)
    }
    let snapshot = project.capture_world(
      input,
      source,
      @recipe.World::new(trial.result),
      load,
      load,
      book,
    )
    let next = @recipe.merge_edits(input, trial.changes)
    let planned = project.world_plan(next, book)
    if planned.world != trial.result {
      raise @core.Invalid(
        "world differs from plan.json; preserve earlier changes first",
      )
    }
    (snapshot, next, Some(planned))
  } else {
    (project.capture_recipe(base, trial.result, book), trial.result, None)
  }
  guard snapshot is Object(snapshot_data) &&
    snapshot_data.get("issues") == Some([]) &&
    snapshot_data.get("changes") is Some(Array([_, ..])) else {
    raise @core.Invalid("nothing safely adoptable; check changes and bindings")
  }
  snapshots.push(snapshot)
  rounds.push({
    "number": rounds.length() + 1,
    "prior": prior,
    "source": file,
    "sourceDigest": signature,
    "snapshot": snapshot,
  })
  let retained = project.verify_retained(snapshots, merged, book, plan?)
  guard retained is Object(check) && check.get("ok") == Some(true) else {
    raise @core.Invalid(
      "adoption invalidates previous fields: " + retained.stringify(),
    )
  }
  let history : History = {
    kind,
    rounds,
    snapshots,
    style: bindings,
    meta: Map([]),
  }
  let report : @core.Params = {
    "work": work,
    "originalPack": pack,
    "impact": impact,
    "verifiedFields": check["verified"],
    "conflicts": 0,
    "verification": retained,
  }
  author_output(
    book,
    project,
    dir,
    merged,
    plan,
    file,
    id,
    history,
    report,
    true,
    approved=after,
  )
}

///|
fn rebuild_record(
  book : @core.Catalog,
  path : String,
  file : String,
  dir : String,
) -> Unit raise {
  ensure_new(dir)
  let history = read_history(read(path))
  let project = discover(missing=[])
  let mut input = read(file)
  let world = history.kind == "world"
  if world != is_plan(input) {
    raise @core.Invalid("record and rebuild input kinds differ")
  }
  let mut plan = None
  let reports : Array[Json] = []
  let mut conflicts = 0
  let mut prefix = 0
  if history.snapshots.length() > 1 &&
    input is Object(src) &&
    src.get("edits") is Some(Array([_, ..])) {
    if world {
      plan = Some(project.world_plan(input, book))
    }
    let existing = project.verify_retained(
      history.snapshots,
      input,
      book,
      plan?,
    )
    guard existing is Object(m) &&
      m.get("matchedRounds") is Some(Number(count, ..)) else {
      raise @core.Invalid("missing adoption checkpoint")
    }
    prefix = count.to_int()
  }
  for i, snapshot in history.snapshots {
    if i < prefix {
      reports.push({
        "status": "checkpoint",
        "through": prefix,
        "applied": 0,
        "conflicts": 0,
      })
      continue
    }
    let report = if world {
      let replay = project.preserve_world(snapshot, input, book)
      input = replay.input
      plan = Some(replay.plan)
      replay.report
    } else {
      let (next, result) = project.preserve_recipe(snapshot, input, book)
      input = next
      result
    }
    guard report is Object(r) && r.get("conflicts") is Some(Number(n, ..)) else {
      raise @core.Invalid("invalid replay result")
    }
    reports.push(report)
    conflicts += n.to_int()
  }
  let retained = project.verify_retained(history.snapshots, input, book, plan?)
  guard retained is Object(check) &&
    check.get("issues") is Some(Array(problems)) &&
    history.meta.get("target") is Some(String(id)) else {
    raise @core.Invalid("invalid record verification")
  }
  if conflicts == 0 {
    conflicts = problems.length()
  }
  let report : @core.Params = {
    "record": path,
    "matchedRounds": prefix,
    "verifiedFields": check["verified"],
    "conflicts": conflicts,
    "rounds": reports,
    "verification": retained,
  }
  author_output(
    book,
    project,
    dir,
    input,
    plan,
    file,
    id,
    history,
    report,
    conflicts == 0,
  )
}
