///|
fn optional_doc(file : String) -> Json? raise {
  if @fs.path_exists(file) {
    Some(read(file))
  } else {
    None
  }
}

///|
fn rebuild(
  book : @core.Catalog,
  data : Json,
  world : Json,
  zone : String?,
) -> @recipe.Scene raise {
  match zone {
    None => @recipe.build(data, book)
    Some(key) => @recipe.World::new(world).zone(key).build(data, book)
  }
}

///|
fn swap_selection(
  book : @core.Catalog,
  original : Selection,
  id : String,
  zone : String?,
  request : Json,
) -> (Selection, Json) raise {
  let (template, source) = match zone {
    None => {
      let (doc, _) = original.scene.swap(original.template, id, request)
      (doc, doc)
    }
    Some(key) => {
      guard original.source is Object(m) &&
        m.get("zones") is Some(Array(zones)) &&
        zones
        .iter()
        .find_first(row => {
          row is Object(z) && z.get("id") == Some(Json::string(key))
        })
        is Some(row) else {
        raise @core.Invalid("missing zone " + key)
      }
      let (doc, updated) = original.scene.swap(
        original.template,
        id,
        request,
        zone=row,
      )
      let source = m.copy()
      source["zones"] = Json::array(
        zones.map(z => if z == row { updated.unwrap() } else { z }),
      )
      (doc, Json::object(source))
    }
  }
  let data = expand_recipe(template)
  let scene = rebuild(book, data, source, zone) catch {
    @core.Invalid(message) =>
      raise @core.Invalid(
        id +
        " swap: " +
        message +
        " See trace.swapLimit and overrideIds. Keep compatible child IDs or migrate edits explicitly.",
      )
    e => raise e
  }
  let snapshot = scene.focus(data, id)
  ({ ..original, template, source, scene, }, snapshot)
}

///|
fn review_model(
  scene : @recipe.Scene,
  path : String,
  isolated : Bool,
  geometry : Bool,
) -> Json raise {
  @fs.create_dir(path)
  if isolated {
    ignore(write_pack(scene.pack(), path, "", exclusive=true))
  }
  save_new(
    path + "/layout.json",
    if isolated {
      scene.focus_layout()
    } else {
      scene.layout()
    },
  )
  if !geometry {
    return { "instances": scene.count(), "triangles": Json::null() }
  }
  let mesh = scene.mesh()
  @fs.write_file(
    path + "/scene.obj",
    @utf8.encode(@recipe.export_obj(mesh)),
    create_mode=CreateNew,
  )
  {
    "instances": scene.count(),
    "vertices": mesh.vertices.length(),
    "triangles": mesh.faces.length(),
    "bounds": @recipe.bounds(mesh),
  }
}

///|
fn comparison(before : Json, after : Json) -> Json {
  let delta = if before is Object(a) &&
    after is Object(b) &&
    a.get("triangles") is Some(Number(x, ..)) &&
    b.get("triangles") is Some(Number(y, ..)) {
    Json::number(y - x)
  } else {
    Json::null()
  }
  { "before": before, "after": after, "triangleDelta": delta }
}

///|
/// Never replace a previous round. report.json is written last and is the
/// completion marker; an interrupted export cannot masquerade as a review.
fn review_focus(
  dir : String,
  work : String,
  original : Selection,
  scene : @recipe.Scene,
  id : String,
  delta : Json,
  swap : Json?,
  changes : Array[Json],
  geometry : Bool,
  book : @core.Catalog,
) -> Json raise {
  ensure_new(dir)
  let intent = optional_doc(work + "/intent.json").unwrap_or(
    Json::empty_object(),
  )
  guard intent is Object(_) else {
    raise @core.Invalid("intent.json: expected object")
  }
  let trace = original.scene.explain(id, original.template, book)
  let impact = original.scene.impact(scene, id)
  let old = original.scene.isolate(id)
  let new_scene = scene.isolate(id)
  @fs.create_dir(dir)
  let single = comparison(
    review_model(old, dir + "/base", true, true),
    review_model(new_scene, dir + "/preview", true, true),
  )
  let context = comparison(
    review_model(original.scene, dir + "/before", false, geometry),
    review_model(scene, dir + "/after", false, geometry),
  )
  save_new(dir + "/context.json", original.context)
  save_new(dir + "/edit.json", delta)
  save_new(dir + "/intent.json", intent)
  if swap is Some(doc) {
    save_new(dir + "/swap.json", doc)
  }
  let report : Json = {
    "id": id,
    "trace": trace,
    "impact": impact,
    "edits": changes,
    "selection": single,
    "context": context,
    "warnings": scene.warnings,
  }
  save_new(dir + "/report.json", report)
  let summary : Json = {
    "report": dir + "/report.json",
    "selection": single,
    "context": context,
    "impact": impact,
  }
  summary
}

///|
fn reapply(
  book : @core.Catalog,
  old : String,
  regenerated : String,
  copy : String,
  base? : String,
) -> Unit raise {
  ensure_new(copy)
  if !copy.has_suffix(".json") {
    raise @core.Invalid("expected new .json file")
  }
  check_destination(copy)
  let source = read(old)
  let previous = @recipe.build(expand_recipe(source), book)
  let fresh = read(regenerated)
  let (raw, changed) = if base is Some(path) {
    let before = read(path)
    ignore(@recipe.build(expand_recipe(before), book))
    ignore(@recipe.build(expand_recipe(fresh), book))
    @recipe.reapply_parts(before, source, fresh)
  } else {
    (fresh, [])
  }
  let current = @recipe.build(expand_recipe(raw), book)
  // A regenerated template must already account for earlier replacements.
  // Do not silently drop a single override on an unrelated placement.
  if source is Object(m) && m.get("refine") is Some(Array(rows)) {
    for row in rows {
      guard raw is Object(fresh) &&
        fresh.get("refine") is Some(Array(targets)) &&
        targets.contains(row) else {
        raise @core.Invalid(
          "reapply only copies edits. Restore or migrate missing refine " +
          row.stringify(escape_slash=false),
        )
      }
    }
  }
  let ids = changed
  let (candidate, result) = if changed.is_empty() ||
    (source is Object(doc) && doc.get("edits") is Some(Array([_, ..]))) {
    let merged = previous.reapply(current, raw)
    let result = @recipe.build(expand_recipe(merged), book)
    previous.check_reapplied(result)
    (merged, result)
  } else {
    (raw, current)
  }
  if source is Object(m) && m.get("edits") is Some(Array(rows)) {
    for row in rows {
      let id = edit_id(row)
      if base is None || !ids.contains(id) {
        ids.push(id)
      }
    }
  }
  save_new(copy, candidate)
  let report : Json = {
    "reapplied": ids,
    "copy": copy,
    "instances": result.count(),
    "warnings": result.warnings,
  }
  println(report.stringify(escape_slash=false))
}

///|
fn check_destination(copy : String) -> Unit raise {
  let dir = @fs.identity(folder(copy))
  for path in ["project", "examples"] {
    if @fs.path_exists(path) && dir == @fs.identity(path) {
      raise @core.Invalid(
        "avoid catalog conflicts: choose a copy outside " + path,
      )
    }
  }
}

///|
/// Applying the saved round binds approval to the actual reviewed scene.
fn check_round(
  work : String,
  before : @recipe.Scene,
  after : @recipe.Scene,
  id : String,
) -> Unit raise {
  guard read(work + "/report.json") is Object(doc) &&
    doc.get("id") == Some(Json::string(id)) &&
    doc.get("context") is Some(Object(sizes)) &&
    sizes.get("before") is Some(Object(stats)) else {
    raise @core.Invalid("invalid review report")
  }
  for (name, scene) in [("before", before), ("after", after)] {
    let dir = work + "/" + name
    if scene.layout() != read(dir + "/layout.json") ||
      (
        stats.get("triangles") != Some(Json::null()) &&
        @recipe.export_obj(scene.mesh()) !=
        @fs.read_file_to_string(dir + "/scene.obj")
      ) {
      raise @core.Invalid(
        id + ": stale review " + name + ", run focus-review again",
      )
    }
  }
  // The board reads these files directly, including in --layout rounds.
  for (name, scene) in [("base", before), ("preview", after)] {
    let isolated = scene.isolate(id)
    let path = work + "/" + name + "/scene.obj"
    if !@fs.path_exists(path) ||
      @recipe.export_obj(isolated.mesh()) != @fs.read_file_to_string(path) {
      raise @core.Invalid(
        id + ": stale review " + name + "/scene.obj, run focus-review again",
      )
    }
    if name == "preview" &&
      isolated.pack().manifest != read(work + "/preview/pack.json") {
      raise @core.Invalid(id + ": stale reviewed model, run focus-review again")
    }
  }
}
