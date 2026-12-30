///|
fn method_meta(about : Json, key : String) -> Obj raise {
  let meta = obj(about, "about", "purpose tags note parent").copy()
  for name in ["purpose", "note", "parent"] {
    if meta.contains(name) {
      ignore(str(meta, name, "about"))
    }
  }
  if meta.contains("tags") {
    for tag in arr(meta, "tags", "about") {
      guard tag is String(s) && s != "" else {
        raise @forge.Invalid("about.tags: expected strings")
      }
    }
  }
  meta["version"] = Json::string(
    key.rev_after("@").map(v => v.to_owned()).unwrap_or(""),
  )
  meta["kind"] = "method"
  meta["id"] = Json::string(key)
  meta
}

///|
/// Snapshot project dependencies while leaving algorithm calls editable.
/// Frozen calls store the checked, pre-ground poses, not the avoidance result.
pub fn Project::save_method(
  self : Project,
  input : Json,
  key : String,
  book : @forge.Catalog,
  about~ : Json = Json::empty_object(),
  freeze~ : Bool = false,
) -> Json raise {
  let meta = method_meta(about, key)
  let original = obj(input, "plan", "")
  let refs : Obj = Map([])
  for v in arr(original, "assets", "plan") {
    let a = obj(v, "asset", "")
    if a.get("ref") is Some(link) {
      refs[identifier(a, "asset")] = link
    }
  }
  let frozen = Map([])
  let plan = self.plan_with_capture(input, book, capture=(name, slots) => {
    if freeze {
      frozen[name] = slots.slots.map(item => {
        ..item,
        pose: slots.frame.compose(item.pose),
      })
    }
  })
  let data = obj(self.expand(input), "expanded", "")
  for name in ["about", "namespace", "version"] {
    if original.get(name) is Some(v) {
      data[name] = v
    }
  }
  let batches = []
  let scene = []
  let requirements : Map[String, Bool] = Map([])
  let assets = []
  fn requires(row : Obj) -> Unit {
    for name in ["source", "rule"] {
      if row.get(name) is Some(String(id)) {
        requirements[id] = true
      }
    }
  }
  for v in arr(data, "assets", "plan") {
    let a = obj(v, "asset", "")
    assets.push(identifier(a, "asset"))
    requires(a)
    if a.contains("children") {
      for c in arr(a, "children", "asset") {
        requires(obj(c, "child", ""))
      }
    }
  }
  for v in arr(data, "scene", "plan") {
    let call = obj(v, "batch", "")
    let id = identifier(call, "batch")
    let spec = if frozen.get(id) is Some(items) {
      obj(slot_call(call, items), id, "")
    } else {
      call
    }
    requires(spec)
    scene.push(Json::object(spec))
    let summary : Obj = { "id": id }
    for
      name in [
        "asset", "space", "rule", "follow", "seed", "reserve", "width", "depth",
      ] {
      if spec.get(name) is Some(value) {
        summary[name] = value
      }
    }
    if spec.get("slots") is Some(Array(slots)) {
      summary["slots"] = Json::number(slots.length().to_double())
    }
    if spec.contains("params") {
      summary["params"] = Json::array(
        params(spec, "params", id).keys().map(Json::string).collect(),
      )
    }
    batches.push(Json::object(summary))
  }
  data["scene"] = Json::array(scene)
  if freeze {
    data.remove("spaces")
  }
  let check = Project::new().world_plan(Json::object(data), book)
  guard check.world == plan.world && check.instances == plan.instances else {
    raise @forge.Invalid(key + ": standalone replay changed zones or instances")
  }
  for i, row in plan.slots {
    let before = obj(row, key, "").copy()
    if freeze {
      before["rule"] = Json::null()
    }
    guard check.slots.get(i) == Some(Json::object(before)) else {
      raise @forge.Invalid(
        key + ": standalone replay changed slot " + str(before, "id", key),
      )
    }
  }
  fn normalized(v : Json) -> Obj raise {
    let doc = obj(v, key, "").copy()
    let defs : Obj = Map([])
    for asset in arr(doc, "assets", key) {
      defs[identifier(obj(asset, key, ""), key)] = asset
    }
    doc["assets"] = Json::object(defs)
    return doc
  }
  for file, v in plan.recipes {
    if normalized(self.expand(v)) != normalized(check.recipes[file]) {
      raise @forge.Invalid(
        key + ": standalone replay changed zone recipe " + file,
      )
    }
  }
  let roads = []
  if data.get("land") is Some(Object(land)) {
    requirements["forge/terrain@1"] = true
    if land.contains("roads") {
      for v in arr(land, "roads", "land") {
        roads.push(str(obj(v, "road", ""), "id", "road"))
      }
    }
  }
  if !meta.contains("purpose") {
    meta["purpose"] = Json::string("区域生成方法 " + key)
  }
  meta["mode"] = if freeze {
    Json::string("slots")
  } else {
    Json::string("live")
  }
  meta["seed"] = data["seed"]
  meta["zones"] = Json::number(plan.recipes.length().to_double())
  meta["edits"] = Json::number(
    if data.get("edits") is Some(Array(items)) {
      items.length().to_double()
    } else {
      0.0
    },
  )
  meta["assets"] = Json::array(assets.map(Json::string))
  meta["roads"] = Json::array(roads.map(Json::string))
  meta["batches"] = Json::array(batches)
  meta["refs"] = Json::object(refs)
  meta["requires"] = Json::array(
    requirements.keys().map(Json::string).collect(),
  )
  meta["verified"] = "standalone slots, zones, recipes at save; no mesh"
  {
    "format": "forge-method@1",
    "info": Json::object(meta),
    "plan": Json::object(data),
  }
}

///|
/// Patches select stable row ids. Never walk arbitrary JSON paths or
/// silently add a misspelled selector.
fn method_rows(
  rows : Array[Json],
  changes : Obj,
  kind : String,
) -> Array[Json] raise {
  let pending = changes.copy()
  let next = []
  for v in rows {
    let row = obj(v, kind, "")
    let id = str(row, "id", kind)
    guard pending.get(id) is Some(delta) else {
      next.push(v)
      continue
    }
    pending.remove(id)
    let patch = obj(delta, kind + "." + id, "")
    if patch.contains("id") {
      raise @forge.Invalid(kind + "." + id + ": cannot rename")
    }
    let base = if kind == "assets" &&
      ["ref", "source", "children", "external"].any(k => patch.contains(k)) {
      let replacement : Obj = { "id": id }
      replacement
    } else {
      row.copy()
    }
    if kind == "batches" {
      if patch.contains("slots") {
        for
          name in [
            "rule", "params", "space", "width", "depth", "slots", "slotDefaults",
            "follow", "position", "yaw", "pitch", "roll", "scale",
          ] {
          base.remove(name)
        }
      } else if patch.contains("rule") && patch.get("rule") != base.get("rule") {
        for name in ["params", "slots", "slotDefaults", "follow"] {
          base.remove(name)
        }
      }
      if patch.contains("mix") {
        base.remove("asset")
      }
      if patch.contains("asset") {
        base.remove("mix")
      }
    }
    for name, value in patch {
      if value == Json::null() {
        base.remove(name)
      } else if name == "params" || name == "override" {
        base[name] = Json::object(
          merge(params(base, name, id), obj(value, id, "")),
        )
      } else {
        base[name] = value
      }
    }
    next.push(Json::object(base))
  }
  for id, _ in pending {
    raise @forge.Invalid("unknown " + kind + " selector " + id)
  }
  next
}

///|
pub fn Project::use_method(
  self : Project,
  saved : Json,
  changes : Json,
  book : @forge.Catalog,
) -> (Json, WorldPlan) raise {
  let record = obj(saved, "method", "format info plan")
  guard record.get("format") == Some("forge-method@1") &&
    record.get("plan") is Some(Object(original)) else {
    raise @forge.Invalid("missing method plan or unknown method version")
  }
  let info = params(record, "info", "method")
  let key = str(info, "id", "method")
  for code in arr(info, "requires", key) {
    guard code is String(id) else {
      raise @forge.Invalid(key + ": bad dependency")
    }
    ignore(@forge.lookup(book, id, key + ".requires"))
  }
  let patch = obj(
    changes, key, "zones seed land roads assets batches spaces moves edits",
  )
  let data = original.copy()
  for name, v in patch {
    match name {
      "roads" => ()
      "batches" | "spaces" | "assets" => {
        let field = if name == "batches" { "scene" } else { name }
        data[field] = Json::array(
          method_rows(arr(original, field, key), obj(v, name, ""), name),
        )
      }
      "land" =>
        data["land"] = Json::object(
          merge(params(original, "land", key), obj(v, "land", "")),
        )
      "zones" if v is Object(z) && original.get("zones") is Some(Object(g)) =>
        data["zones"] = Json::object(merge(g, z))
      _ => data[name] = v
    }
  }
  if patch.contains("roads") {
    let land = params(data, "land", key).copy()
    land["roads"] = Json::array(
      method_rows(arr(land, "roads", key), params(patch, "roads", key), "roads"),
    )
    data["land"] = Json::object(land)
  }
  let input = Json::object(data)
  let plan = self.world_plan(input, book)
  (input, plan)
}
