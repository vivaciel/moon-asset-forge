///|
/// Local trial only. The atlas host binds the frozen source and runtime,
/// maintains the shard directory and publishes an independent draft.
fn atlas_trial(
  book : @core.Catalog,
  file : String,
  zone : String,
  id : String,
  patch : String,
  dir : String,
) -> Unit raise {
  ensure_new(dir)
  let original = select_instance(book, file, Some(zone), id)
  let delta = if patch.strip_prefix("@") is Some(path) {
    read(path.to_owned())
  } else {
    @json.parse(patch, reject_duplicate_keys=true)
  }
  guard delta is Object(m) &&
    !m.is_empty() &&
    original.context is Object(context) &&
    context.get("focus") is Some(snapshot) else {
    raise @core.Invalid("expected a nonempty parameter patch")
  }
  let job : Workspace = {
    original,
    zone: Some(zone),
    id,
    copy: dir + "/world.json",
    snapshot,
    swap: None,
    delta: { ".": delta },
  }
  let trial = evaluate_edit(book, job, false)
  guard trial.fork is None && trial.changes is [change] && edit_id(change) == id else {
    raise @core.Invalid(id + ": expected one zone override")
  }
  original.scene.check_local(trial.scene, id)
  let merged = @recipe.merge_edits(
    read(folder(file) + "plan.json"),
    trial.changes,
  )
  let impact = original.scene.impact(trial.scene, id)
  @fs.create_dir(dir)
  save_new(job.copy, trial.result)
  save_new(dir + "/plan.json", merged)
  save_new(dir + "/layout.json", trial.scene.layout())
  save_new(dir + "/change.json", change)
  let pack = trial.isolated.pack()
  let (manifest, _) = write_pack(pack, dir + "/preview", "", exclusive=true)
  verify_pack(manifest, pack)
  let result : Json = {
    "scope": "local draft, isolated geometry",
    "zone": zone,
    "id": id,
    "nodes": trial.scene.count(),
    "impact": impact,
  }
  println(result.stringify(escape_slash=false))
}
