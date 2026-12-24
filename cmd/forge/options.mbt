///|
/// A candidate is an independent round against the same original scene.
fn option_summary(report : Json, key : String, label : String) -> Json raise {
  guard report is Object(summary) &&
    summary.get("selection") is Some(Object(selection)) &&
    selection.get("after") is Some(Object(part)) &&
    summary.get("context") is Some(Object(context)) &&
    context.get("after") is Some(Object(scene)) &&
    summary.get("impact") is Some(Object(impact)) &&
    impact.get("added") is Some(Array(added)) &&
    impact.get("removed") is Some(Array(removed)) &&
    impact.get("changed") is Some(Array(changed)) &&
    impact.get("existingEdits") is Some(Array(edits)) else {
    raise @core.Invalid("invalid focus-review summary")
  }
  let preserved = []
  let updated = []
  let moved = []
  for edit in edits {
    if edit is Object(row) {
      if row.get("moved") is Some(True) {
        moved.push(row["id"])
      }
      if row["before"] == row["after"] {
        preserved.push(row["id"])
      } else {
        updated.push(row["id"])
      }
    }
  }
  {
    "id": key,
    "label": label,
    "round": "rounds/" + key,
    "triangles": part["triangles"],
    "delta": selection["triangleDelta"],
    "sceneTriangles": scene["triangles"],
    "sceneDelta": context["triangleDelta"],
    "added": added.length(),
    "removed": removed.length(),
    "changed": changed.length(),
    "outside": impact["outsideNodes"],
    "preserved": preserved,
    "revised": updated,
    "movedEdits": moved,
  }
}

///|
fn focus_options(
  book : @core.Catalog,
  work : String,
  file : String,
  dir : String,
  geometry : Bool,
) -> Unit raise {
  ensure_new(dir)
  let job = load_workspace(book, work, None, false)
  let plan = read(file)
  guard plan is Array(rows) && !rows.is_empty() else {
    raise @core.Invalid(
      file + ": expected a nonempty array of {id,label?,edit?,swap?}",
    )
  }
  let names : Map[String, Bool] = Map([])
  let options = []
  for i, row in rows {
    let at = "candidate[\{i}]"
    guard row is Object(m) &&
      m.get("id") is Some(String(key)) &&
      key.length() >= 1 &&
      key.length() <= 80 &&
      key
      .to_array()
      .every(c => {
        (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '_'
      }) else {
      raise @core.Invalid(
        at + ".id: use 1..80 lowercase letters, digits, - or _",
      )
    }
    if names.contains(key) {
      raise @core.Invalid(at + ".id: duplicate " + key)
    }
    names[key] = true
    for field, _ in m {
      if !["id", "edit", "swap", "label"].contains(field) {
        raise @core.Invalid(at + "." + field + ": unknown field")
      }
    }
    let label = match m.get("label") {
      None => key
      Some(String(s)) => s
      _ => raise @core.Invalid(at + ".label: expected string")
    }
    options.push((key, label, m))
  }
  @fs.create_dir(dir)
  @fs.create_dir(dir + "/rounds")
  save_new(dir + "/plan.json", plan)
  let good : Array[Json] = []
  let rejected : Array[Json] = []
  for (key, label, m) in options {
    let swap = match m.get("swap") {
      Some(Null) => None
      None => job.swap
      v => v
    }
    try {
      let delta = @recipe.overlay_focus(
        job.delta,
        m.get_or_default("edit", Json::empty_object()),
      )
      if swap is None &&
        delta is Object(patches) &&
        patches.values().all(v => v is Object(fields) && fields.is_empty()) {
        raise @core.Invalid("empty candidate: supply edit or swap")
      }
      let run = { ..job, swap, delta, }
      let report = execute_round(
        book,
        work,
        run,
        None,
        Some(dir + "/rounds/" + key),
        geometry,
      )
      good.push(option_summary(report.unwrap(), key, label))
    } catch {
      @core.Invalid(msg) =>
        rejected.push({ "id": key, "label": label, "error": msg })
      e => raise e
    }
  }
  guard job.snapshot is Object(focus) &&
    focus.get("selected") is Some(Object(selected)) else {
    raise @core.Invalid("missing focus selection")
  }
  let index : Json = {
    "target": job.id,
    "zone": job.zone.map(Json::string).unwrap_or(Json::null()),
    "seed": selected["seed"],
    "candidates": good,
    "rejected": rejected,
  }
  save_new(dir + "/index.json", index)
  if good.is_empty() {
    raise @core.Invalid("all candidates rejected, see " + dir + "/index.json")
  }
  println(index.stringify(escape_slash=false))
}
