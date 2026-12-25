///|
fn Selection::matches_focus(
  self : Selection,
  work : String,
  saved : Json,
  id : String,
  geometry : Bool,
) -> Bool raise {
  self.context == saved &&
  (
    !geometry ||
    self.scene.isolate(id).pack().manifest == read(work + "/base/pack.json")
  )
}

///|
priv struct Proposal {
  original : Selection
  report : Json
}

///|
fn propose_focus(
  book : @core.Catalog,
  work : String,
  geometry : Bool,
  all : Bool,
) -> Proposal raise {
  if @fs.path_exists(work + "/swap.json") ||
    @fs.path_exists(work + "/report.json") {
    raise @core.Invalid(
      "expected parameter workspace, use focus-review for swaps or saved rounds",
    )
  }
  let saved = read(work + "/context.json")
  guard saved is Object(m) &&
    m.get("file") is Some(String(file)) &&
    m.get("focus") is Some(Object(snapshot)) &&
    snapshot.get("id") is Some(String(id)) else {
    raise @core.Invalid("invalid focus context")
  }
  let zone = match m.get("zone") {
    Some(String(s)) => Some(s)
    Some(Null) => None
    _ => raise @core.Invalid("invalid focus zone")
  }
  let original = select_instance(book, file, zone, id)
  let report : Json = if !original.matches_focus(work, saved, id, geometry) {
    {
      "status": "stale",
      "error": id + ": stale focus, prepare again from " + file,
    }
  } else {
    original.scene.focus_scope(
      original.expanded,
      id,
      read(work + "/edit.json"),
      book,
      zone?=original.region,
      geometry~,
      all~,
    ) catch {
      @core.Invalid(msg) => { "status": "invalid", "error": msg }
      err => raise err
    }
  }
  guard report is Object(r) else { raise @core.Invalid("invalid scope report") }
  r["target"] = Json::string(id)
  r["zone"] = m["zone"]
  if !(r.get("scope") is Some(String(_))) {
    r["scope"] = Json::null()
    r["complete"] = false
    r["geometry"] = false
  } else {
    r["next"] = if geometry {
      if r["scope"] == r["target"] {
        ["focus-preview", work]
      } else {
        ["focus-retry", work, "NEW"]
      }
    } else {
      ["focus-scope", work]
    }
  }
  { original, report, }
}

///|
fn scope_report(
  book : @core.Catalog,
  work : String,
  geometry : Bool,
  all : Bool,
) -> Unit {
  let report : Json = propose_focus(book, work, geometry, all).report catch {
      e =>
        {
          "status": "unknown",
          "complete": false,
          "geometry": false,
          "scope": Json::null(),
          "error": e.to_string(),
        }
    }
  println(report.stringify(escape_slash=false))
}

///|
/// Keep the new workspace out of every directory of the old one, including
/// paths reached via symlinked parents.
fn separate_work(work : String, dest : String) -> Unit raise {
  ensure_new(dest)
  let original = @fs.identity(work)
  let mut parent = folder(dest)
  while true {
    let current = @fs.identity(parent)
    if current == original {
      raise @core.Invalid("choose a new directory outside " + work)
    }
    parent += "../"
    if @fs.identity(parent) == current {
      break
    }
  }
}

///|
fn retry_focus(book : @core.Catalog, work : String, dir : String) -> Unit raise {
  separate_work(work, dir)
  let proposal = propose_focus(book, work, true, false)
  save_trial(book, proposal, dir, optional_doc(work + "/intent.json"), false)
}

///|
fn save_trial(
  book : @core.Catalog,
  proposal : Proposal,
  dir : String,
  intent : Json?,
  summary : Bool,
  details? : ReplyFile,
  picked? : Json,
) -> Unit raise {
  let { original, report, } = proposal
  guard report is Object(r) &&
    r.get("scope") is Some(String(root)) &&
    r.get("edit") is Some(delta) &&
    original.context is Object(c) else {
    raise @core.Invalid(report.stringify(escape_slash=false))
  }
  let frame = original.region.map(z => z.frame).unwrap_or(@core.at(0, 0, 0))
  let snapshot = original.scene.focus(
    original.expanded,
    root,
    frame~,
    raw=original.template,
  )
  let (preview, _) = @recipe.preview_focus(snapshot, delta, book)
  let context = c.copy()
  context["focus"] = snapshot
  @fs.create_dir(dir)
  focus_output(
    original.scene.isolate(root),
    dir + "/base",
    dir,
    None,
    setup=(Json::object(context), delta),
    silent=true,
  )
  if intent is Some(v) {
    save_new(dir + "/intent.json", v)
  }
  focus_output(preview, dir + "/preview", dir, None, silent=summary)
  if picked is Some(p) {
    save_new(dir + "/selection.json", p)
  }
  if summary {
    if r.get("owner") == r.get("target") {
      r.remove("owner")
    }
    if r.get("reason") is Some(Null) {
      r.remove("reason")
    }
    r["zone"] = c["zone"]
    r["preview"] = {
      "obj": dir + "/preview/scene.obj",
      "pack": dir + "/preview/pack.json",
    }
    r["next"] = ["focus-apply", dir]
    r["unchecked"] = ["full-pack", "visibility"]
    reply(report, details)
  }
}
