///|
fn read_params(patch : String) -> Json raise {
  let delta = if patch.strip_prefix("@") is Some(file) {
    read(file.to_owned())
  } else {
    @json.parse(patch, reject_duplicate_keys=true)
  }
  guard delta is Object(m) && !m.is_empty() else {
    raise @core.Invalid("expected nonempty parameter object")
  }
  delta
}

///|
/// Fill the same workspace in memory. A short edit cannot widen its selection
/// or discard an incompatible edit on the draft.
fn edit_one(
  book : @core.Catalog,
  original : Selection,
  hit : @core.Params,
  patch : Json,
  copy : String,
  view : Preview?,
) -> Json raise {
  guard original.region is None &&
    original.context is Object(context) &&
    context.get("focus") is Some(snapshot) &&
    hit.get("id") is Some(String(id)) &&
    hit.get("source") is Some(String(source)) else {
    raise @core.Invalid("请用普通配方和唯一的部件 ID")
  }
  let report : @core.Params = {
    "saved": copy,
    "id": id,
    "next": ["build", copy, "NEW", "--preview"],
    "provide": {
      "NEW": "新目录。已有预览时可把 --preview 换成 --compare 旧目录",
    },
  }
  if original.scene.reshape(
      original.source,
      original.expanded,
      id,
      patch,
      book,
      expand=input => expand_recipe(input),
    )
    is Some((result, followers)) {
    report["hint"] = if view is Some(_) {
      "已重算独立部件和挂接位置，请看图确认。"
    } else {
      "已重算独立部件和挂接位置，未检查相互遮挡。"
    }
    if !followers.is_empty() {
      report["moved"] = Json::number(followers.length().to_double())
      report["following"] = Json::array(
        followers[:followers.length().min(4)].map(Json::string),
      )
    }
    if original.source is Object(doc) && doc.contains("parts") {
      report["reapply"] = [
        "reapply",
        copy,
        "新生成稿.json",
        "合稿.json",
        "--base",
        context["file"],
      ]
    }
    finish_drawing(book, copy, result, report, view, false)
    return Json::object(report)
  }
  let mut selected = original
  let mut swap = None
  if source == "forge/block@1" && patch is Object(m) && m.contains("bevel") {
    let request = rounded_swap(original.source, hit, m)
    swap = Some(request)
    // A prior colour edit belongs to the same visible instance. Carry it
    // onto the new asset without changing the protected draft or neighbours.
    if request is Object(r) &&
      original.template is Object(doc) &&
      doc.get("edits") is Some(Array(edits)) &&
      hit.get("edited") == Some(true) {
      let updated = doc.copy()
      updated["edits"] = Json::array(
        edits.map(item => {
          if item is Object(row) && row.get("id") == Some(Json::string(id)) {
            let edit = row.copy()
            edit["asset"] = r["use"]
            if m.get("color") is Some(color) {
              edit["params"] = { "color": color }
            }
            Json::object(edit)
          } else {
            item
          }
        }),
      )
      selected = { ..original, template: Json::object(updated), }
    }
  }
  let delta : Json = if swap is Some(_) {
    Json::empty_object()
  } else {
    { ".": @recipe.shape_params(source, patch) }
  }
  let job : Workspace = {
    original: selected,
    zone: None,
    id,
    copy,
    snapshot,
    swap,
    delta,
  }
  let trial = evaluate_edit(book, job, false) catch {
    @core.Invalid(reason) if reason.contains("outside selection") =>
      raise @core.Invalid(
        reason +
        "。改动会牵连其他部件，未写副本。可用 focus-scope 查看影响范围。",
      )
    @core.Invalid(reason) if reason.contains("footprint") ||
      reason.contains("strict slot") =>
      raise @core.Invalid(
        reason +
        "。单件修改超出原占位，未写副本。调整尺寸可改配方副本的定义和摆位。",
      )
    err => raise err
  }
  if swap is Some(_) {
    report["hint"] = "只替换此处。加 --draft 仍可查看原占位。"
  }
  finish_drawing(book, copy, trial.result, report, view, false)
  Json::object(report)
}

///|
/// Derive the replacement from the resolved dimensions. Keep the live block
/// definition for all other instances and for --draft.
fn rounded_swap(
  doc : Json,
  hit : @core.Params,
  patch : @core.Params,
) -> Json raise {
  guard hit.get("parent") is Some(Null) &&
    hit.get("edit") is Some(Object(edit)) &&
    edit.keys().all(k => k == "color") &&
    !hit.contains("placement") &&
    hit.get("params") is Some(Object(p)) &&
    p.get("size") is Some(Array([w, h, d])) &&
    doc is Object(root) &&
    root.get("assets") is Some(Array(defs)) else {
    raise @core.Invalid(
      "白盒快捷倒角适用于仅改过颜色或未改过的顶层占位。保留现有编辑可用 focus 换件，或只试渲染亮边。",
    )
  }
  let params : @core.Params = {
    "width": w,
    "height": h,
    "depth": d,
    "color": p["color"],
  }
  for key, value in patch {
    if !["bevel", "segments", "smooth", "color"].contains(key) {
      raise @core.Invalid(
        "白盒倒角保留原尺寸，可一起调 segments、smooth 和 color",
      )
    }
    params[key] = value
  }
  let used : Map[String, Bool] = Map([])
  for item in defs {
    if item is Object(m) && m.get("id") is Some(String(key)) {
      used[key] = true
    }
  }
  let mut name = "rounded"
  let mut i = 1
  while used.contains(name) {
    i += 1
    name = "rounded-" + i.to_string()
  }
  {
    "use": name,
    "assets": [
      {
        "id": name,
        "source": "forge/rounded-box@1",
        "params": Json::object(params),
      },
    ],
  }
}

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
  let delta = read_params(patch)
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
