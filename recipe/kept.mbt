///|
/// A kept object is a small editable recipe plus its effective style.
/// No source workspace or project file is opened when it is replayed.
pub struct Kept {
  priv info : Obj
  priv scene : Scene
  priv index : LookIndex
  priv recipe : Json
  edit : Json
}

///|
fn rebase_key(root : String, key : String) -> String {
  if key == "." {
    root
  } else {
    root + "/" + key
  }
}

///|
fn rebase_edits(
  edits : Array[Json],
  from : String,
  to : String,
) -> Array[Json] raise {
  let result = []
  for item in edits {
    let m = obj(item, "edit", "").copy()
    m["id"] = Json::string(
      rebase_key(to, relative_key(from, str(m, "id", "edit"))),
    )
    result.push(Json::object(m))
  }
  result
}

///|
/// A child created by SDK code has no recipe invocation. Try the exact
/// registered algorithm with the resolved root parameters, then compare
/// the replay to the original branch before allowing it onto the shelf.
fn Scene::child_spec(
  self : Scene,
  root : Node,
  book : @forge.Catalog,
) -> (Obj, Map[String, Terms]) raise {
  let entry = @forge.lookup(book, self.node_source(root), root.id)
  let name = "part"
  let branch = self.branch(root.id)
  let definition : Obj = {
    "id": name,
    "source": entry.id,
    "params": Json::object(root.config),
  }
  let (_, inherited) = self.project_defaults(root, branch, Map([]))
  if !inherited.is_empty() {
    let defaults = Map([])
    for key, edit in inherited {
      put_default(defaults, key, edit.asset, edit.params)
    }
    definition["childDefaults"] = Json::object(defaults)
  }
  let edits : Array[Json] = []
  for id, n in branch {
    if self.overrides.get(id) is Some(patch) {
      edits.push({
        "id": id,
        "asset": if id == root.id {
          name
        } else {
          n.asset
        },
        "params": Json::object(patch),
      })
    }
  }
  let tags = entry.tags.copy()
  if root.part is Some(p) && p.slot is Some(slot) {
    tags.push(slot)
  }
  let terms : Terms = { key: entry.id, title: entry.purpose, tags, }
  (
    {
      "asset": name,
      "assets": [Json::object(definition)],
      "patch": {},
      "edits": edits,
    },
    Map([(name, terms)]),
  )
}

///|
/// A socket can be added *after* constructing the part. The detached
/// algorithm must still reproduce it. A generator outside an SDK parent
/// can become a plain recipe node, with no sockets.
fn verify_mount(a : Node, b : Node) -> Unit raise {
  let sockets = a.part.map(p => p.sockets).unwrap_or(Map([]))
  let other = b.part.map(p => p.sockets).unwrap_or(Map([]))
  if !same_bounds(a.bounds, b.bounds) || sockets != other {
    raise @forge.Invalid(
      a.id + ": footprint or sockets depend on the original assembly",
    )
  }
}

///|
/// Freeze just the selected invocation's transitive closure. Flatten only
/// effective style bindings; unrelated paths, materials and parents stay out.
pub fn Project::keep(
  self : Project,
  scene : Scene,
  raw : Json,
  expanded : Json,
  id : String,
  book : @forge.Catalog,
  style~ : Json = {},
  edit? : Json,
) -> Json raise {
  let root = scene.node(id)
  if root.invocation is Some(_) {
    return scene.keep_invocation(
      root,
      obj(scene.focus(expanded, id), "focus", ""),
      self.scene_terms(raw, scene, book),
      book,
      style,
      edit,
    )
  }
  let owner = scene.focus_owner(id).id
  fn fallback(msg : String) -> @forge.Invalid {
    @forge.Invalid(
      msg +
      "; select recipe owner " +
      owner +
      " with locate --id, then keep that selection",
    )
  }
  try {
    let (spec, terms) = scene.child_spec(root, book)
    scene.keep_invocation(root, spec, terms, book, style, edit)
  } catch {
    @forge.Invalid(msg) => raise fallback(msg)
    MissingGeometry(msg) => raise fallback(msg)
    e => raise e
  }
}

///|
fn Scene::keep_invocation(
  scene : Scene,
  root : Node,
  spec : Obj,
  terms : Map[String, Terms],
  book : @forge.Catalog,
  style : Json,
  edit : Json?,
) -> Json raise {
  let id = root.id
  let assets = arr(spec, "assets", "focus")
  let about : Obj = Map([])
  let codes : Map[String, Bool] = Map([])
  for item in assets {
    let m = obj(item, "definition", "")
    let key = identifier(m, "definition")
    let meta = terms[key]
    if meta.title != "" {
      about[key] = { "purpose": meta.title, "tags": meta.tags }
    }
    if m.get("source") is Some(String(code)) {
      codes[code] = true
    }
    if m.get("children") is Some(Array(children)) {
      for child in children {
        if child is Object(c) && c.get("rule") is Some(String(code)) {
          codes[code] = true
        }
      }
    }
  }
  let asset = str(spec, "asset", "focus")
  let edits = rebase_edits(arr(spec, "edits", "focus"), id, "unit")
  let recipe : Json = {
    "format": 1,
    "seed": 42,
    "assets": assets,
    "about": Json::object(about),
    "scene": [{ "id": "unit", "asset": asset, "override": spec["patch"] }],
    "edits": edits,
  }
  let source = scene.relative_nodes(id)
  let previous = look_index(scene.pack(style~))
  let paths : Obj = Map([])
  let materials : Obj = Map([])
  let palette = previous.palette()
  for key, n in source {
    let row = previous.visible(n.id)
    if n.part is Some(p) {
      codes[p.source] = true
    }
    if row.get("material") is Some(String(name)) {
      materials[name] = palette[name]
      if name != "default" {
        paths[rebase_key("unit", key)] = { "material": name }
      }
    }
  }
  let bindings : Json = {
    "paths": Json::object(paths),
    "materials": Json::object(materials),
  }
  let portable = build(recipe, book)
  let checks : Obj = Map([])
  let isolated = look_index(portable.pack_with_checks(bindings, None, checks~))
  let dest = portable.compatible(scene, source, "unit")
  for key, original in source {
    if root.invocation is None {
      verify_mount(original, dest[key])
    }
    guard original.config == dest[key].config else {
      raise @forge.Invalid(
        original.id + ": parameters differ after isolated replay",
      )
    }
  }
  ignore(
    previous.compare(
      source,
      isolated,
      dest,
      require_mesh=true,
      require_material=true,
    ),
  )
  if root.invocation is None && isolated.pack.meshes.is_empty() {
    raise @forge.Invalid(id + ": no independently verifiable mesh")
  }
  let current = obj(scene.take(id), "edits", "")
  let delta = edit.unwrap_or(current["edit"])
  ignore(preview_focus(portable.focus(recipe, "unit"), delta, book))
  let meta = terms[asset]
  let info : Json = {
    "asset": asset,
    "registeredAs": meta.key,
    "source": scene.node_source(source["."]),
    "instance": id,
    "footprint": dimensions(source["."].bounds),
    "nodes": source.length(),
    "edits": edits.length(),
    "purpose": if meta.title == "" {
      asset
    } else {
      meta.title
    },
    "tags": meta.tags,
    "requires": codes.keys().collect(),
    "materials": materials.keys().collect(),
  }
  // Preserve local installation evidence without taking the original parent
  // or turning its transform and random stream into placement defaults.
  if root.invocation is None && info is Object(row) && root.part is Some(part) {
    let original = previous.visible(id)
    row["mount"] = {
      "parent": root.parent.map(Json::string).unwrap_or(Json::null()),
      "local": transform_json(root.pose),
      "slot": part.slot.map(Json::string).unwrap_or(Json::null()),
      "sockets": value(original, "sockets"),
      "originalSeed": root.seed,
      "replaySeed": dest["."].seed,
    }
  }
  {
    "format": 1,
    "info": info,
    "recipe": recipe,
    "style": bindings,
    "edit": delta,
    "proof": isolated.pack.manifest,
    "meshChecksV1": Json::object(checks),
  }
}

///|
pub fn Kept::open(record : Json, book : @forge.Catalog) -> Kept raise {
  let m = obj(
    record, "kept", "format info recipe style edit proof meshChecksV1",
  )
  guard m.get("format") == Some(1) else {
    raise @forge.Invalid("unsupported kept version")
  }
  let recipe = value(m, "recipe")
  let data = obj(recipe, "kept recipe", "format seed assets about scene edits")
  let scene = build(recipe, book)
  guard arr(data, "scene", "recipe") is [Object(call)] &&
    call.get("id") == Some("unit") &&
    scene.branch("unit").length() == scene.count() else {
    raise @forge.Invalid("expected one kept root")
  }
  let snapshot = scene.focus(recipe, "unit")
  guard snapshot is Object(s) && s.get("assets") == data.get("assets") else {
    raise @forge.Invalid("unrelated kept definitions")
  }
  let saved = params(m, "meshChecksV1", "kept")
  let checks = saved.copy()
  let style = value(m, "style")
  let index = look_index(
    if saved.is_empty() {
      scene.pack(style~)
    } else {
      scene.pack_with_checks(style, None, checks~)
    },
  )
  if !replay_matches(value(m, "proof"), index.pack.manifest, saved, checks) {
    raise @forge.Invalid(
      "kept output changed, check generator versions or keep a new revision",
    )
  }
  let edit = value(m, "edit")
  ignore(preview_focus(snapshot, edit, book))
  { info: params(m, "info", "kept"), scene, index, recipe, edit, }
}

///|
/// Add a single new top-level instance. Reuse identical frozen definitions
/// only. Existing placements, project refs and instance patches stay live.
pub fn Kept::place(
  self : Kept,
  project : Project,
  raw : Json,
  placement : Json,
  book : @forge.Catalog,
  style~ : Json = {},
) -> Reuse raise {
  let call = obj(
    placement, "placement", "id position yaw pitch roll scale seed absolute",
  ).copy()
  let key = identifier(call, "placement")
  if key == "." || key == ".." {
    raise @forge.Invalid("invalid placement id")
  }
  let doc = obj(raw, "recipe", "").copy()
  if call.contains("absolute") {
    guard doc.contains("zones") &&
      doc.get("land") is Some(Object(options)) &&
      call["absolute"] is (true | false) else {
      raise @forge.Invalid(
        "placement.absolute requires a land plan and boolean",
      )
    }
    if call["absolute"] == true {
      let land = options.copy()
      let names = if land.contains("absolute") {
        arr(land, "absolute", "land").copy()
      } else {
        []
      }
      names.push(Json::string(key))
      land["absolute"] = Json::array(names)
      doc["land"] = Json::object(land)
    }
    call.remove("absolute")
  }
  // Materialize one world-space slot. Keep the root pose on the batch,
  // so position, yaw, pitch, scale and seed use the regular placement rules.
  let id = if doc.contains("zones") {
    guard doc.contains("assets") && doc.contains("scene") else {
      raise @forge.Invalid(
        "place expects a recipe or global plan, not a world manifest. Use plan.json, or borrow --zone KEY for existing targets",
      )
    }
    if !call.contains("position") {
      raise @forge.Invalid(
        "place into a global plan requires an explicit world position, e.g. {\"id\":\"item\",\"position\":[2,0,1]}",
      )
    }
    call["slots"] = [{ "key": "one", "position": [0, 0, 0] }]
    key + "/one"
  } else {
    key
  }
  let saved = obj(self.recipe, "item", "")
  let (kept_name, unit) = self.import_definitions(doc, saved, false)
  call["asset"] = Json::string(kept_name)
  call["override"] = unit.get_or_default("override", {})
  let placements = arr(doc, "scene", "recipe").copy()
  placements.push(Json::object(call))
  doc["scene"] = Json::array(placements)
  let edits = rebase_edits(arr(saved, "edits", "item"), "unit", id)
  for item in edits {
    if item is Object(row) && row.get("id") == Some(Json::string(id)) {
      row["asset"] = Json::string(kept_name)
    }
  }
  let result = if edits.is_empty() {
    Json::object(doc)
  } else {
    merge_edits(Json::object(doc), edits)
  }
  let (original, next, zone) = if doc.contains("zones") {
    // Validate each complete plan, but draw only the destination zone.
    let before = project.world_plan(raw, book)
    let after = project.world_plan(result, book)
    let region = placement_region(before, after, id)
    fn replay(plan : WorldPlan) -> (Scene, Zone) raise {
      let zone = World::new(plan.world).zone(region)
      (zone.build(project.expand(plan.recipes[zone.file]), book), zone)
    }
    let (base, _) = replay(before)
    let (trial, target) = replay(after)
    (base, trial, Some(target))
  } else {
    (
      build(project.expand(raw), book),
      build(project.expand(result), book),
      None,
    )
  }
  let source = self.scene.relative_nodes("unit")
  let dest = next.compatible(self.scene, source, id)
  if self.info.contains("mount") {
    for key, old in source {
      verify_mount(old, dest[key])
      if old.config != dest[key].config {
        raise @forge.Invalid(id + ": detached parameters changed on placement")
      }
    }
  }
  let before = original.pack(style~, zone?)
  let trial = look_index(next.pack(style~, zone?))
  let paths = self.index.materials(trial, source, dest, style)
  let revised = self.index.with_bindings(style, paths)
  let after = match revised {
    None => trial
    Some(v) => look_index(next.pack(style=v, zone?))
  }
  let diff = self.index.compare(
    source,
    after,
    dest,
    require_mesh=true,
    require_material=true,
  )
  let impact = original.pack_diff(next, [id], before, after.pack, adding=true)
  let report : Json = {
    "id": id,
    "exact": true,
    "differences": diff,
    "impact": impact,
    "targets": [{ "id": id, "status": "placed" }],
    "uncheckedAspects": ["visibility", "collisions"],
  }
  if zone is Some(target) && report is Object(r) {
    r["zone"] = Json::string(target.id)
    r["kind"] = "plan"
  }
  let counts : Map[String, Int32] = Map([])
  for key, n in dest {
    if key != "." &&
      after.rows[n.id] is Object(row) &&
      row.get("material") is Some(String(name)) {
      counts[name] = counts.get_or_default(name, 0) + 1
    }
  }
  if report is Object(r) && counts.keys().any(name => name != "default") {
    let names = counts.keys().collect()
    r["partMaterials"] = Json::array(
      names[:names.length().min(6)].map(name => {
        "key": name,
        "count": counts[name],
      }),
    )
    r["moreMaterials"] = Json::number((names.length() - 6).max(0).to_double())
  }
  {
    report,
    copy: Some(result),
    pack: Some(after.pack),
    style: revised,
    fork: None,
  }
}

///|
/// Share dependency and name conflict checks across one-off and rule imports.
fn Kept::import_definitions(
  self : Kept,
  doc : Obj,
  saved : Obj,
  persistent : Bool,
) -> (String, Obj) raise {
  let defs = arr(doc, "assets", "recipe").copy()
  let known : Obj = Map([])
  for def in defs {
    known[identifier(obj(def, "asset", ""), "asset")] = def
  }
  let metadata = params(doc, "about", "recipe").copy()
  let about = params(saved, "about", "item")
  let unit = obj(arr(saved, "scene", "item")[0], "unit", "")
  let old = str(unit, "asset", "unit")
  let kept_name = if self.info.get("id") is Some(String(key)) {
    (if persistent { "adopted:" } else { "kept:" }) + key
  } else {
    old
  }
  for original_def in arr(saved, "assets", "item") {
    let definition = obj(original_def, "asset", "").copy()
    let name = identifier(definition, "asset")
    if name == kept_name && old != kept_name {
      raise @forge.Invalid(kept_name + ": name conflicts with dependency")
    }
    let key = if name == old { kept_name } else { name }
    definition["id"] = Json::string(key)
    if persistent && name == old {
      promote_defaults(definition, saved, unit)
    }
    let def = Json::object(definition)
    match known.get(key) {
      Some(old) =>
        if old != def {
          raise @forge.Invalid(
            key + ": different local definition, rename first",
          )
        }
      None => {
        defs.push(def)
        if name == old && self.info.get("purpose") is Some(String(purpose)) {
          metadata[key] = {
            "purpose": purpose,
            "tags": self.info.get_or_default("tags", []),
          }
        } else if about.get(key) is Some(v) {
          metadata[key] = v
        }
      }
    }
  }
  doc["assets"] = Json::array(defs)
  if !metadata.is_empty() {
    doc["about"] = Json::object(metadata)
  }
  (kept_name, unit)
}

///|
/// A plan can append generated terrain slots after real objects. Compare
/// under stable IDs, including seeds, assets, transforms and zone owners.
fn placement_region(
  before : WorldPlan,
  after : WorldPlan,
  id : String,
) -> String raise {
  let prior = World::new(before.world)
  let current = World::new(after.world)
  let slots = Map([])
  for slot in after.slots {
    let key = str(obj(slot, "slot", ""), "id", "slot")
    if slots.contains(key) {
      raise @forge.Invalid("duplicate slot " + key)
    }
    slots[key] = slot
  }
  guard slots.get(id) is Some(Object(item)) &&
    item.get("zone") is Some(String(region)) else {
    raise @forge.Invalid(
      id + ": no new placement" + skipped_reason(after.land, id),
    )
  }
  for z in prior.zones {
    if !same_region(z, current.zone(z.id)) {
      raise @forge.Invalid(
        id +
        ": would change automatic boundary of " +
        z.id +
        ", move away from the seam or replan the grid first",
      )
    }
  }
  for slot in before.slots {
    let key = str(obj(slot, "slot", ""), "id", "slot")
    if slots.get(key) != Some(slot) {
      raise @forge.Invalid(
        id +
        ": existing world slot changed " +
        key +
        ", try a different position",
      )
    }
  }
  if before.slots.length() + 1 != after.slots.length() {
    raise @forge.Invalid(id + ": expected only one added placement")
  }
  region
}
