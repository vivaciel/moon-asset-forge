///|
/// The loaded project is immutable throughout the trial. Validate even an
/// unused preset, including its field types and bounds, before comparing zones.
fn Project::preset_value(
  self : Project,
  key : String,
  field : String,
  book : @forge.Catalog,
) -> Json raise {
  let raw = self.materialize(key, key, Map([]), Map([]), 0)
  if !raw.contains("source") {
    raise @forge.Invalid(key + ": expected a generator or component preset")
  }
  let asset = read_asset(
    Json::object(drawing_definition(raw, key)),
    key,
    book,
    @forge.Runtime::new(book),
  )
  asset.bounds.check(key)
  guard asset.kind is Built(_, fields) && fields.get(field) is Some(v) else {
    raise @forge.Invalid(key + ": unknown parameter " + field)
  }
  v
}

///|
/// A live alias keeps its local ID on expansion. Only appended dependencies
/// get their qualified name from the project. A frozen definition can have exactly
/// the same name as a preset without referencing it.
fn Project::bindings(
  self : Project,
  raw : Json,
  expanded : Json,
  key : String,
  field : String,
) -> Map[String, String?] raise {
  let declared : Map[String, Obj] = Map([])
  for item in arr(obj(raw, "recipe", ""), "assets", "recipe") {
    let m = obj(item, "asset", "")
    declared[identifier(m, "asset")] = m
  }
  let result : Map[String, String?] = Map([])
  for item in arr(obj(expanded, "recipe", ""), "assets", "recipe") {
    let id = identifier(obj(item, "asset", ""), "asset")
    let mut link = id
    let mut shadow : String? = None
    if declared.get(id) is Some(m) {
      guard m.get("ref") is Some(String(target)) else { continue }
      if params(m, "params", id).contains(field) {
        shadow = Some(id)
      }
      link = target
    }
    // expand already checked missing definitions, cycles and nesting limits.
    while true {
      if link == key {
        result[id] = shadow
        break
      }
      let binding = self.definition(link, id).raw
      guard binding.get("ref") is Some(String(target)) else { break }
      if shadow is None && params(binding, "params", link).contains(field) {
        shadow = Some(link)
      }
      link = target
    }
  }
  result
}

///|
priv struct SharedTrial {
  original : Json
  candidate : Json
  bindings : Map[String, String?]
}

///|
fn Scene::bound_instances(
  self : Scene,
  bindings : Map[String, String?],
) -> Map[String, Node] {
  let found : Map[String, Node] = Map([])
  for n in self.nodes {
    if n.invocation is Some(_) && bindings.contains(n.asset) {
      found[n.id] = n
    }
  }
  found
}

///|
fn layout_rows(layout : Obj) -> Map[String, Json] raise {
  let result : Map[String, Json] = Map([])
  for row in arr(layout, "instances", "layout") {
    guard row is Object(m) && m.get("id") is Some(String(id)) else {
      raise @forge.Invalid("missing layout ID")
    }
    result[id] = row
  }
  result
}

///|
/// Read once per template, build both versions of every zone. The host
/// returns the raw recipe plus whether its file is the defining library.
fn Project::shared_trial(
  self : Project,
  changed : Project,
  input : Json,
  defining : Bool,
  key : String,
  field : String,
) -> SharedTrial raise {
  let base = self.expand(input)
  let bindings = self.bindings(input, base, key, field)
  let candidate = if defining {
    // When a world uses the library itself as a zone, its own placements
    // use the local name. Replace just that definition in an isolated copy.
    let doc = obj(input, key, "").copy()
    let assets = arr(doc, "assets", key).copy()
    let original = self.entries[key].raw
    let name = identifier(original, key)
    guard assets.search(Json::object(original)) is Some(i) else {
      raise @forge.Invalid(key + ": stale defining template")
    }
    assets[i] = Json::object(changed.entries[key].raw)
    doc["assets"] = Json::array(assets)
    bindings[name] = None
    changed.expand(Json::object(doc))
  } else {
    changed.expand(input)
  }
  { original: base, candidate, bindings, }
}

///|
/// Compare one proposed field by rebuilding each zone, with no project writes.
pub fn Project::world_impact(
  self : Project,
  world : World,
  key : String,
  field : String,
  value : Json,
  book : @forge.Catalog,
  load : (String, String) -> (Json, Bool) raise,
  geometry~ : Bool = true,
  all~ : Bool = false,
) -> Json raise {
  let original = self.definition(key, "world-impact")
  let before_value = self.preset_value(key, field, book)
  let raw = original.raw.copy()
  let patch = params(raw, "params", key).copy()
  patch[field] = value
  raw["params"] = Json::object(patch)
  let changed : Project = { entries: self.entries.copy(), }
  changed.entries[key] = { ..original, raw, }
  let after_value = changed.preset_value(key, field, book)
  let templates : Map[String, SharedTrial] = Map([])
  let affected : Array[String] = []
  let obj_zones : Array[String] = []
  let examples : Array[Json] = []
  let samples : Map[String, Int32] = Map([])
  let details : Array[Json] = []
  let mut referenced = 0
  let mut populated = 0
  let mut nodes = 0
  let mut effective = 0
  let mut overridden = 0
  let mut unchanged = 0
  let mut changed_assets = 0
  let mut changed_rows = 0
  for zone in world.zones {
    let trial = match templates.get(zone.file) {
      Some(t) => t
      None => {
        let (input, defining) = load(zone.file, original.origin)
        let t = self.shared_trial(changed, input, defining, key, field)
        templates[zone.file] = t
        t
      }
    }
    let a = zone.build(trial.original, book)
    let b = zone.build(trial.candidate, book)
    nodes += a.count()
    let hits = a.bound_instances(trial.bindings)
    let targets = b.bound_instances(trial.bindings)
    let used = !trial.bindings.is_empty()
    if used {
      referenced += 1
    }
    if !hits.is_empty() {
      populated += 1
    }
    if hits.length() != targets.length() {
      raise @forge.Invalid(
        zone.id + ": preset instance count changed, compare layouts separately",
      )
    }
    let mut applied = 0
    let mut kept = 0
    for id, n in hits {
      guard targets.get(id) is Some(other) &&
        n.asset == other.asset &&
        n.config.get(field) is Some(old) &&
        other.config.get(field) is Some(new_value) else {
        raise @forge.Invalid(zone.id + "/" + id + ": preset target changed")
      }
      let by = if a.overrides.get(id) is Some(edit) && edit.contains(field) {
        Some("edit")
      } else if n.invocation.unwrap().patch.contains(field) {
        Some("placement")
      } else {
        trial.bindings[n.asset].map(binding => "alias " + binding)
      }
      let status = if by is Some(_) {
        if old != new_value {
          raise @forge.Invalid(zone.id + "/" + id + ": inconsistent override")
        }
        kept += 1
        "overridden"
      } else if old != new_value {
        applied += 1
        "effective"
      } else {
        "unchanged"
      }
      let count = samples.get_or_default(status, 0)
      if all || count < 2 {
        examples.push({
          "zone": zone.id,
          "id": id,
          "status": status,
          "before": old,
          "after": new_value,
          "by": by.map(Json::string).unwrap_or(Json::null()),
        })
        samples[status] = count + 1
      }
    }
    let same = hits.length() - kept - applied
    effective += applied
    overridden += kept
    unchanged += same
    let left = obj(a.layout(), "layout", "")
    let right = obj(b.layout(), "layout", "")
    let table_changed = left["assets"] != right["assets"]
    if table_changed {
      changed_assets += 1
    }
    let rows = layout_rows(left)
    let other_rows = layout_rows(right)
    let ids = []
    for id, row in rows {
      if other_rows.get(id) != Some(row) {
        ids.push(id)
      }
    }
    for id, _ in other_rows {
      if !rows.contains(id) {
        ids.push(id)
      }
    }
    changed_rows += ids.length()
    let obj_changed = geometry && export_obj(a.mesh()) != export_obj(b.mesh())
    if obj_changed {
      obj_zones.push(zone.id)
    }
    if !ids.is_empty() || obj_changed {
      affected.push(zone.id)
    }
    if all {
      details.push({
        "zone": zone.id,
        "referenced": used,
        "instances": hits.length(),
        "effective": applied,
        "overridden": kept,
        "unchanged": same,
        "changed": ids.length(),
        "changedIds": ids,
        "assetsChanged": table_changed,
        "geometryChanged": if geometry {
          obj_changed
        } else {
          Json::null()
        },
      })
    }
  }
  let total = effective + overridden + unchanged
  let report : Json = {
    "preset": key,
    "file": original.origin,
    "field": Json::string(field),
    "before": before_value,
    "after": after_value,
    "complete": geometry,
    "geometry": geometry,
    "zones": world.zones.length(),
    "templates": templates.length(),
    "nodes": nodes,
    "referenced": referenced,
    "populated": populated,
    "assetsChanged": changed_assets,
    "instances": total,
    "effective": effective,
    "overridden": overridden,
    "unchanged": unchanged,
    "changed": changed_rows,
    "affected": affected,
    "objAffected": if geometry {
      obj_zones
    } else {
      Json::null()
    },
    "examples": Json::array(examples),
    "omitted": total - examples.length(),
  }
  if all && report is Object(r) {
    r["details"] = Json::array(details)
  }
  report
}
