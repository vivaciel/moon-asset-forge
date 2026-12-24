///|
priv struct Selection {
  source : Json
  template : Json
  scene : @recipe.Scene
  expanded : Json
  region : @recipe.Zone?
  context : Json
}

///|
fn folder(file : String) -> String {
  file.rev_before("/").map(p => p.to_owned() + "/").unwrap_or("./")
}

///|
fn select_instance(
  book : @core.Catalog,
  file : String,
  zone : String?,
  id : String,
) -> Selection raise {
  let source = read(file)
  let z = match zone {
    Some(key) => Some(@recipe.World::new(source).zone(key))
    None => None
  }
  let template = match z {
    Some(z) => read(folder(file) + z.file)
    None => source
  }
  let expanded = expand_recipe(template)
  let scene = match z {
    Some(z) => z.build(expanded, book)
    None => @recipe.build(expanded, book)
  }
  make_selection(file, source, template, expanded, scene, z, id)
}

///|
fn make_selection(
  file : String,
  source : Json,
  template : Json,
  expanded : Json,
  scene : @recipe.Scene,
  z : @recipe.Zone?,
  id : String,
) -> Selection raise {
  let zone = z.map(v => v.id)
  let frame = z.map(v => v.frame).unwrap_or(@core.at(0, 0, 0))
  let snapshot = scene.focus(expanded, id, frame~, raw=template)
  let origin : Json = match template {
    Object(doc) =>
      {
        "namespace": doc.get_or_default("namespace", Json::null()),
        "version": doc.get_or_default("version", Json::null()),
      }
    _ => Json::null()
  }
  let context : Json = {
    "origin": origin,
    "file": file,
    "zone": zone.map(Json::string).unwrap_or(Json::null()),
    "template": z.map(v => Json::string(v.file)).unwrap_or(Json::null()),
    "zoneSeed": z
    .map(v => Json::number(v.seed.to_double()))
    .unwrap_or(Json::null()),
    "focus": snapshot,
  }
  { source, template, scene, expanded, region: z, context, }
}

///|
/// Only newly created files can be committed. Clean up an incomplete write.
fn save_new(file : String, doc : Json) -> Unit raise {
  let bytes = @utf8.encode(doc.stringify(indent=2, escape_slash=false) + "\n")
  let f = @fs.create(file, allow_existing=false)
  defer f.close()
  errdefer (@fs.remove_file(file) catch { _ => () })
  f.write(bytes)
}

///|
fn ensure_new(path : String) -> Unit raise {
  if @fs.path_exists(path) {
    raise @core.Invalid(path + ": already exists, choose a new path")
  }
}

///|
fn focus_output(
  scene : @recipe.Scene,
  dir : String,
  work : String,
  key : String?,
  setup? : (Json, Json),
  silent~ : Bool = false,
) -> Unit raise {
  let layout = scene.focus_layout()
  let selected = match key {
    None => Json::null()
    Some(k) => {
      guard layout is Object(m) &&
        m.get("instances") is Some(Array(rows)) &&
        rows
        .iter()
        .find_first(row => {
          row is Object(item) && item.get("key") == Some(Json::string(k))
        })
        is Some(hit) else {
        raise @core.Invalid(
          k + ": unknown preview key, see edit.json or layout.json",
        )
      }
      hit
    }
  }
  let mesh = scene.mesh()
  let obj = @recipe.export_obj(mesh)
  let pack = scene.pack()
  if setup is Some((context, delta)) {
    make_dir(work)
    save_new(work + "/context.json", context)
    save_new(work + "/edit.json", delta)
  }
  make_dir(dir)
  for d in [dir, dir + "/meshes"] {
    if @fs.path_exists(d) && @fs.kind(d, follow_symlink=false) != @fs.Directory {
      raise @core.Invalid(d + ": expected a directory, no symlinks")
    }
  }
  // Unlink only generated files in this view. Never truncate through links.
  for name in ["layout.json", "scene.obj", "pack.json"] {
    let path = dir + "/" + name
    if @fs.path_exists(path) {
      if @fs.kind(path, follow_symlink=false) != @fs.Regular {
        raise @core.Invalid(path + ": expected regular file")
      }
      @fs.remove_file(path)
    }
  }
  let (manifest, _) = write_pack(pack, dir, "", exclusive=true)
  save_new(dir + "/layout.json", layout)
  @fs.write_file(dir + "/scene.obj", @utf8.encode(obj), create_mode=CreateNew)
  let report : Json = {
    "edit": work + "/edit.json",
    "pack": manifest,
    "encoded": pack.encoded,
    "reused": pack.reused,
    "layout": dir + "/layout.json",
    "obj": dir + "/scene.obj",
    "instances": scene.count(),
    "triangles": mesh.faces.length(),
    "instance": selected,
    "warnings": scene.warnings,
  }
  if !silent {
    println(report.stringify(escape_slash=false))
  }
}

///|
fn prepare_focus(
  book : @core.Catalog,
  file : String,
  zone : String?,
  id : String,
  work : String,
) -> Unit raise {
  let existing = @fs.path_exists(work)
  if existing &&
    (
      @fs.kind(work, follow_symlink=false) != @fs.Directory ||
      !@fs.read_dir(work).is_empty()
    ) {
    raise @core.Invalid(work + ": choose a new or empty focus directory")
  }
  let selection = select_instance(book, file, zone, id)
  let isolated = selection.scene.isolate(id)
  let delta = isolated.focus_edits()
  focus_output(
    isolated,
    work + "/base",
    work,
    None,
    setup=(selection.context, delta),
  )
}

///|
fn preview_focus(
  book : @core.Catalog,
  work : String,
  key : String?,
) -> Unit raise {
  if @fs.path_exists(work + "/report.json") {
    raise @core.Invalid("saved review: preview in the original workspace")
  }
  if @fs.path_exists(work + "/swap.json") {
    return apply_focus(book, work, None, preview_key=key)
  }
  guard read(work + "/context.json") is Object(m) &&
    m.get("focus") is Some(snapshot) else {
    raise @core.Invalid("invalid focus context")
  }
  let (scene, _) = @recipe.preview_focus(
    snapshot,
    read(work + "/edit.json"),
    book,
  )
  focus_output(scene, work + "/preview", work, key)
}

///|
fn edit_id(edit : Json) -> String raise {
  guard edit is Object(m) && m.get("id") is Some(String(id)) else {
    raise @core.Invalid("missing edit id")
  }
  id
}

///|
/// Avoid creating duplicate template/zone edits. A collision forks just
/// this zone's recipe. Every other zone keeps its original template.
fn revise_zone(
  selection : Selection,
  zone : String,
  copy : String,
  changes : Array[Json],
  swapped : Bool,
) -> (Json, Json, String?) raise {
  let inherited : Map[String, Bool] = Map([])
  if selection.template is Object(t) && t.get("edits") is Some(Array(edits)) {
    for edit in edits {
      inherited[edit_id(edit)] = true
    }
  }
  let zone_edits = []
  let shared = []
  for e in changes {
    if inherited.contains(edit_id(e)) {
      shared.push(e)
    } else {
      zone_edits.push(e)
    }
  }
  let template = if shared.is_empty() {
    selection.template
  } else {
    @recipe.merge_edits(selection.template, shared)
  }
  let name = copy.rev_after("/").map(s => s.to_owned()).unwrap_or(copy)
  let fork = if shared.is_empty() && !swapped {
    None
  } else {
    Some(name.strip_suffix(".json").unwrap().to_owned() + ".zone.json")
  }
  guard selection.source is Object(source) &&
    source.get("zones") is Some(Array(zones)) else {
    raise @core.Invalid("invalid world")
  }
  let world = source.copy()
  let rows = zones.copy()
  for i, row in zones {
    if row is Object(m) && m.get("id") == Some(Json::string(zone)) {
      let item = m.copy()
      if fork is Some(path) {
        item["recipe"] = Json::string(path)
      }
      rows[i] = if zone_edits.is_empty() {
        Json::object(item)
      } else {
        @recipe.merge_edits(Json::object(item), zone_edits)
      }
    }
    if row is Object(z) && z.get("recipe") is Some(String(path)) {
      let normalized = path
        .split("/")
        .filter(part => part != "." && part != "")
        .map(part => part.to_owned())
        .collect()
        .join("/")
      if normalized == name || Some(normalized) == fork {
        raise @core.Invalid(path + ": destination reserved by world template")
      }
    }
  }
  world["zones"] = Json::array(rows)
  (Json::object(world), template, fork.map(s => folder(copy) + s))
}

///|
priv struct Workspace {
  original : Selection
  zone : String?
  id : String
  copy : String
  snapshot : Json
  swap : Json?
  delta : Json
}

///|
fn load_workspace(
  book : @core.Catalog,
  work : String,
  target : String?,
  writing : Bool,
) -> Workspace raise {
  let saved = read(work + "/context.json")
  guard saved is Object(m) &&
    m.get("file") is Some(String(file)) &&
    m.get("focus") is Some(Object(spec)) &&
    spec.get("id") is Some(String(id)) else {
    raise @core.Invalid("invalid focus context")
  }
  let zone = match m.get("zone") {
    Some(String(key)) => Some(key)
    Some(Null) => None
    _ => raise @core.Invalid("invalid focus zone")
  }
  let copy = target.unwrap_or(
    if zone is None {
      work + "/result.json"
    } else {
      file.strip_suffix(".json").map(s => s.to_owned()).unwrap_or(file) +
      ".focus.json"
    },
  )
  if writing {
    ensure_new(copy)
  }
  guard copy.has_suffix(".json") else {
    raise @core.Invalid("expected a new .json copy")
  }
  let dir = @fs.identity(folder(copy))
  if zone is Some(_) && dir != @fs.identity(folder(file)) {
    raise @core.Invalid(
      "world copy must be beside original to preserve relative recipe paths",
    )
  }
  if writing {
    check_destination(copy)
  }
  let original = select_instance(book, file, zone, id)
  if !original.matches_focus(work, saved, id, true) {
    raise @core.Invalid(id + ": stale focus, prepare again from " + file)
  }
  let swap = optional_doc(work + "/swap.json")
  let delta = read(work + "/edit.json")
  { original, zone, id, copy, snapshot: Json::object(spec), swap, delta, }
}

///|
fn apply_focus(
  book : @core.Catalog,
  work : String,
  target : String?,
  preview_key? : String?,
  review? : String,
  geometry~ : Bool = true,
) -> Unit raise {
  let job = load_workspace(
    book,
    work,
    target,
    review is None && preview_key is None,
  )
  if execute_round(book, work, job, preview_key, review, geometry)
    is Some(report) {
    println(report.stringify(escape_slash=false))
  }
}

///|
priv struct Evaluated {
  scene : @recipe.Scene
  isolated : @recipe.Scene
  result : Json
  template : Json
  fork : String?
  changes : Array[Json]
}

///|
/// One replay path for preview, review, applying a copy and verifying it.
fn evaluate_edit(
  book : @core.Catalog,
  job : Workspace,
  allow_empty : Bool,
) -> Evaluated raise {
  let { original, zone, id, copy, swap, delta, .. } = job
  let (selection, snapshot) = match swap {
    None => (original, job.snapshot)
    Some(request) => swap_selection(book, original, id, zone, request)
  }
  // Empty keys in the old scaffold need not exist in the replacement.
  let patch = if swap is Some(_) && delta is Object(items) {
    let sparse = items.copy()
    for key, v in items {
      if v is Object(params) && params.is_empty() {
        sparse.remove(key)
      }
    }
    Json::object(sparse)
  } else {
    delta
  }
  let (preview, changes) = @recipe.preview_focus(snapshot, patch, book)
  if changes.is_empty() && swap is None && !allow_empty {
    raise @core.Invalid("edit.json: no changes to apply")
  }
  let (result, template, fork) = match zone {
    None => {
      let doc = if changes.is_empty() {
        selection.source
      } else {
        @recipe.merge_edits(selection.source, changes)
      }
      (doc, doc, None)
    }
    Some(key) => revise_zone(selection, key, copy, changes, swap is Some(_))
  }
  let scene = rebuild(book, expand_recipe(template), result, zone)
  if swap is Some(_) {
    original.scene.check_swap(scene, id)
  } else {
    original.scene.check_focus(scene, id)
  }
  let isolated = scene.isolate(id)
  let a = preview.pack()
  let b = isolated.pack()
  if preview.focus_layout() != isolated.focus_layout() ||
    a.manifest != b.manifest ||
    a.meshes != b.meshes {
    raise @core.Invalid(id + ": applied model differs from isolated preview")
  }
  { scene, isolated, result, template, fork, changes, }
}

///|
fn execute_round(
  book : @core.Catalog,
  work : String,
  job : Workspace,
  preview_key : String??,
  review : String?,
  geometry : Bool,
) -> Json? raise {
  let { original, zone, id, copy, swap, delta, .. } = job
  let { scene, isolated, result, template, fork, changes, } = evaluate_edit(
    book,
    job,
    review is Some(_),
  )
  if preview_key is Some(key) {
    focus_output(isolated, work + "/preview", work, key)
    return None
  }
  if review is Some(dir) {
    return Some(
      review_focus(
        dir, work, original, scene, id, delta, swap, changes, geometry, book,
      ),
    )
  }
  if @fs.path_exists(work + "/report.json") {
    check_round(work, original.scene, scene, id)
  }
  if fork is Some(path) {
    ensure_new(path)
    save_new(path, template)
  }
  errdefer (if fork is Some(path) { @fs.remove_file(path) catch { _ => () } })
  save_new(copy, result)
  let report : Json = {
    "copy": copy,
    "zone": zone.map(Json::string).unwrap_or(Json::null()),
    "templateCopy": fork.map(Json::string).unwrap_or(Json::null()),
    "edits": changes,
    "warnings": scene.warnings,
  }
  Some(report)
}
