///|
/// A target is global only if it came from a single world-plan dispatch.
/// The definition of the producing batch matters even at the same pose.
fn preservation_sources(input : Json) -> Obj raise {
  let result : Obj = Map([])
  for item in arr(obj(input, "plan", ""), "scene", "plan") {
    let call = obj(item, "scene", "")
    let follow = value(call, "follow")
    let leader = if follow is String(name) {
      value(result, name)
    } else {
      Json::null()
    }
    result[identifier(call, "scene")] = {
      "rule": value(call, "rule"),
      "follow": follow,
      "leader": leader,
      "space": value(call, "space"),
    }
  }
  result
}

///|
fn Evidence::witness(self : Evidence, n : Node, sources : Obj) -> Obj raise {
  let chain = self.identity(n)
  let poses : Array[Json] = []
  for link in chain {
    let m = obj(link, "binding", "")
    let node = self.nodes[str(m, "id", "binding")]
    // Parameters on the selected asset merge by field. Keep structural bounds.
    if node.id == n.id {
      m.remove("shape")
    }
    m["seed"] = Json::number(node.seed.to_double())
    let pose = obj(transform_json(self.frame.compose(node.world)), "pose", "")
    pose["key"] = Json::string(poses.length().to_string())
    poses.push(Json::object(pose))
  }
  let batch = n.id.split("/").take(1).collect()[0].to_owned()
  {
    "binding": chain,
    "poses": poses,
    "origin": value(sources, batch),
    "params": Json::object(n.config),
    "edit": Json::object(self.scene.overrides.get_or_default(n.id, Map([]))),
  }
}

///|
fn witness_change(a : Obj, b : Obj) -> String? raise {
  if a.get("binding") != b.get("binding") || a.get("origin") != b.get("origin") {
    return Some("binding")
  }
  let left = read_slots(arr(a, "poses", "snapshot"), "poses")
  let right = read_slots(arr(b, "poses", "snapshot"), "poses")
  if left.length() != right.length() {
    return Some("binding")
  }
  for i, item in left {
    if !same_pose(item.pose, right[i].pose) {
      return Some("moved")
    }
  }
  None
}

///|
fn unedited(data : Json) -> Obj raise {
  let m = obj(data, "template", "").copy()
  m.remove("edits")
  m.remove("refine")
  m
}

///|
fn same_region(a : Zone, b : Zone) -> Bool {
  a.frame == b.frame &&
  a.area.width == b.area.width &&
  a.area.depth == b.area.depth &&
  a.seed == b.seed
}

///|
/// Capture concrete parameter and binding evidence now. Applying a record
/// later requires neither the two original worlds nor their live libraries.
pub fn Project::capture_world(
  self : Project,
  input : Json,
  base : World,
  adopted : World,
  load_base : (String) -> Json raise,
  load_adopted : (String) -> Json raise,
  book : @forge.Catalog,
) -> Json raise {
  let original = self.world_plan(input, book)
  let provenance = World::new(original.world)
  let sources = preservation_sources(input)
  let issues : Array[Json] = []
  let changes : Array[Json] = []
  let seen : Map[String, Bool] = Map([])
  let left = Map([])
  let right = Map([])
  for z in base.zones {
    left[z.id] = z
  }
  for z in adopted.zones {
    right[z.id] = z
    if !left.contains(z.id) {
      issues.push({ "kind": "addedZone", "zone": z.id })
    }
  }
  guard left.length() == provenance.zones.length() else {
    raise @forge.Invalid("base world does not match plan.json")
  }
  for zone in provenance.zones {
    guard left.get(zone.id) is Some(before) &&
      same_region(zone, before) &&
      before.refine.is_empty() else {
      raise @forge.Invalid(zone.id + ": base region does not match plan.json")
    }
    let raw = load_base(before.file)
    if raw != original.recipes[zone.file] {
      raise @forge.Invalid(zone.id + ": base template does not match plan.json")
    }
    guard right.get(zone.id) is Some(after) && same_region(zone, after) else {
      issues.push({ "kind": "changedRegion", "zone": zone.id })
      continue
    }
    let copy = load_adopted(after.file)
    let a = audit_zone(before, Map([]), _ => (raw, self.expand(raw)), book)
    let b = audit_zone(after, Map([]), _ => (copy, self.expand(copy)), book)
    let swapped = !after.refine.is_empty() ||
      obj(copy, "template", "").contains("refine")
    if swapped {
      issues.push({
        "kind": "refine",
        "zone": zone.id,
        "targets": b.scene.refinements.original,
      })
    }
    if unedited(raw) != unedited(copy) {
      issues.push({ "kind": "template", "zone": zone.id })
    }
    capture_changes(
      a.evidence(),
      b.evidence(),
      zone.id,
      sources,
      seen,
      issues,
      changes,
    )
  }
  let record : Obj = {
    "format": "world-preserve@1",
    "changes": changes,
    "issues": issues,
    "targets": changes.length(),
  }
  ignore(validate_preservation(record))
  Json::object(record)
}

///|
/// As in overlay(), rules merge one level deeper, by child and option.
priv struct PreservedField {
  child : String?
  key : String
}

///|
fn PreservedField::patch(f : PreservedField, data : Obj) -> Obj raise {
  match f.child {
    None => data
    Some(child) => params(params(data, "rules", "params"), child, "rules")
  }
}

///|
fn PreservedField::state(f : PreservedField, data : Obj) -> Json raise {
  let edit = f.patch(params(data, "edit", "state"))
  let effective = f.patch(params(data, "params", "state"))
  {
    "explicit": edit.contains(f.key),
    "value": value(edit, f.key),
    "effective": value(effective, f.key),
  }
}

///|
fn PreservedField::put(
  f : PreservedField,
  data : Obj,
  from : Obj,
) -> Unit raise {
  let fields = f.patch(data).copy()
  if f.patch(from).get(f.key) is Some(v) {
    fields[f.key] = v
  } else {
    fields.remove(f.key)
  }
  match f.child {
    None =>
      if fields.get(f.key) is Some(v) {
        data[f.key] = v
      } else {
        data.remove(f.key)
      }
    Some(child) => {
      let rules = params(data, "rules", "params").copy()
      if fields.is_empty() {
        rules.remove(child)
      } else {
        rules[child] = Json::object(fields)
      }
      if rules.is_empty() {
        data.remove("rules")
      } else {
        data["rules"] = Json::object(rules)
      }
    }
  }
}

///|
fn changed_fields(old : Obj, next : Obj) -> Array[PreservedField] raise {
  let fields = []
  fn visit(a : Obj, b : Obj, child : String?) -> Unit {
    for key, _ in merge(a, b) {
      if a.get(key) != b.get(key) && !(child is None && key == "rules") {
        fields.push({ child, key, })
      }
    }
  }
  visit(old, next, None)
  let a = params(old, "rules", "edit")
  let b = params(next, "rules", "edit")
  for key, _ in merge(a, b) {
    visit(params(a, key, "rules"), params(b, key, "rules"), Some(key))
  }
  fields
}

///|
priv struct PreserveCheck {
  id : String
  before : Obj
  fields : Array[(PreservedField, Obj)]
}

///|
pub struct PreservedWorld {
  input : Json
  plan : WorldPlan
  report : Json
}

///|
fn plan_index(plan : WorldPlan) -> Map[String, String] raise {
  let owners = Map([])
  for slot in plan.slots {
    let m = obj(slot, "slot", "")
    let id = str(m, "id", "slot")
    if owners.contains(id) {
      raise @forge.Invalid(id + ": ambiguous owner")
    }
    owners[id] = str(m, "zone", "slot")
  }
  owners
}

///|
fn edit_index(edits : Array[Json]) -> Obj raise {
  let table = Map([])
  for item in edits {
    table[str(obj(item, "edit", ""), "id", "edit")] = item
  }
  table
}

///|
fn with_edits(input : Json, edits : Obj) -> Json raise {
  let doc = obj(input, "plan", "").copy()
  if edits.is_empty() {
    doc.remove("edits")
  } else {
    doc["edits"] = Json::array(edits.values().collect())
  }
  Json::object(doc)
}

///|
/// Missing objects are never interpreted as empty overrides. In particular,
/// losing an adopted edit would otherwise request an unintended removal.
fn validate_preservation(record : Obj) -> Array[Json] raise {
  let entries = arr(record, "changes", "snapshot")
  guard record.get("targets") ==
    Some(Json::number(entries.length().to_double())) else {
    raise @forge.Invalid("snapshot.targets: change count mismatch")
  }
  for item in entries {
    let row = obj(item, "snapshot.change", "zone id asset before adopted")
    let id = str(row, "id", "snapshot")
    let name = str(row, "asset", "snapshot")
    ignore(identifier({ "id": value(row, "zone") }, "snapshot.zone"))
    let old = obj(value(row, "before"), id, "binding poses origin params edit")
    let next = obj(value(row, "adopted"), id, "params edit")
    let a = obj(value(old, "edit"), id + ".before.edit", "")
    let b = obj(value(next, "edit"), id + ".adopted.edit", "")
    let fields = changed_fields(a, b)
    guard !fields.is_empty() else {
      raise @forge.Invalid(id + ": empty snapshot change")
    }
    for side in [old, next] {
      let effective = obj(value(side, "params"), id + ".params", "")
      let edit = params(side, "edit", id)
      if overlay(effective, edit) != effective {
        raise @forge.Invalid(id + ": snapshot params disagree with edit")
      }
    }
    let chain = arr(old, "binding", id)
    let poses = arr(old, "poses", id)
    guard old.get("origin") is Some(Object(_)) &&
      chain.length() == poses.length() &&
      chain is [Object(leaf), ..] &&
      leaf.get("asset") == Some(Json::string(name)) else {
      raise @forge.Invalid(id + ": incomplete snapshot binding")
    }
    let mut previous = id
    for index, link in chain {
      let m = obj(link, id, "")
      let path = str(m, "id", id)
      ignore(str(m, "asset", id))
      ignore(str(m, "source", id))
      ignore(seed(m, id))
      guard (if index == 0 {
          path == id
        } else {
          previous.has_prefix(path + "/")
        }) &&
        poses[index] is Object(t) &&
        t.contains("rotation") &&
        t.contains("scale") &&
        t.get("key") == Some(Json::string(index.to_string())) else {
        raise @forge.Invalid(id + ": invalid snapshot parent or pose")
      }
      previous = path
    }
    if record.get("format") == Some("world-preserve@1") &&
      !(id.split("/").take(2).collect() is [batch, key] &&
      previous == batch.to_owned() + "/" + key.to_owned()) {
      raise @forge.Invalid(id + ": missing snapshot root")
    }
    ignore(read_slots(poses, "snapshot.poses"))
  }
  entries
}

///|
/// Resolve against the next plan's own placement dispatch. Never search by
/// nearest neighbour to decide what to write. Hints are for the author only.
pub fn Project::preserve_world(
  self : Project,
  snapshot : Json,
  input : Json,
  book : @forge.Catalog,
) -> PreservedWorld raise {
  let record = obj(snapshot, "snapshot", "")
  guard record.get("format") == Some("world-preserve@1") else {
    raise @forge.Invalid("expected world-preserve@1 snapshot")
  }
  let issues = arr(record, "issues", "snapshot").copy()
  let entries = validate_preservation(record)
  let plan = self.world_plan(input, book)
  let world = World::new(plan.world)
  let sources = preservation_sources(input)
  let owners = plan_index(plan)
  let work : Map[String, Array[Obj]] = Map([])
  let seen : Map[String, Bool] = Map([])
  let sites : Array[AuditSite] = []
  let details : Array[Json] = []
  let cache = Map([])
  let mut applied = 0
  let mut same = 0
  let mut migrated = 0
  let edits = edit_index(
    if input is Object(m) && m.get("edits") is Some(Array(items)) {
      items
    } else {
      []
    },
  )
  fn conflict(row : Obj, kind : String, dest : String?) -> Unit raise {
    let before = params(row, "before", "change")
    let chain = arr(before, "binding", "change")
    let poses = read_slots(arr(before, "poses", "change"), "poses")
    guard chain is [Object(leaf), ..] && poses is [anchor, ..] else {
      raise @forge.Invalid("missing snapshot binding or pose")
    }
    let report : Obj = {
      "id": value(row, "id"),
      "zone": value(row, "zone"),
      "kind": kind,
      "nextZone": dest,
      "before": anchor.pose.position.to_json(),
    }
    issues.push(Json::object(report))
    sites.push({
      position: anchor.pose.position,
      asset: str(row, "asset", "change"),
      source: str(leaf, "source", "binding"),
      report,
      candidates: [],
      count: 0,
    })
  }
  for entry in entries {
    let row = obj(entry, "change", "")
    let id = str(row, "id", "change")
    guard !seen.contains(id) && id.split("/").take(2).collect() is [a, b] else {
      raise @forge.Invalid("duplicate or invalid snapshot key " + id)
    }
    seen[id] = true
    guard owners.get(a.to_owned() + "/" + b.to_owned()) is Some(zone) else {
      conflict(row, "missing", None)
      continue
    }
    let items = work.get_or_default(zone, [])
    items.push(row)
    work[zone] = items
  }
  fn load(name : String) -> (Json, Json) raise {
    guard plan.recipes.get(name) is Some(raw) else {
      raise @forge.Invalid(name + ": missing generated template")
    }
    (raw, self.expand(raw))
  }
  for zone in world.zones {
    guard work.get(zone.id) is Some(items) else { continue }
    let fresh = audit_zone(zone, cache, load, book)
    let proposed = edit_index(zone.edits)
    let (writes, matches, crossings) = merge_changes(
      fresh.evidence(),
      zone.id,
      items,
      sources,
      edits,
      proposed,
      issues,
      details,
      conflict,
      rows => {
        let trial = { ..zone, edits: rows.values().collect(), }
        audit_zone(trial, cache, load, book).evidence()
      },
    )
    applied += writes
    same += matches
    migrated += crossings
  }
  if !sites.is_empty() {
    for zone in world.zones {
      if !cache.contains(zone.file) &&
        sites
        .iter()
        .any(site => {
          inside(zone.frame.inverse().apply(site.position), zone.area)
        }) {
        ignore(audit_zone(zone, cache, load, book))
      }
    }
    audit_sites(sites, world, cache, book)
  }
  let merged = if applied == 0 { input } else { with_edits(input, edits) }
  let result = if applied == 0 { plan } else { self.world_plan(merged, book) }
  if result.slots != plan.slots {
    raise @forge.Invalid("world-plan dispatch changed during replay")
  }
  let report : Json = {
    "ok": issues.is_empty(),
    "complete": issues.is_empty(),
    "conflicts": issues.length(),
    "applied": applied,
    "already": same,
    "migrated": migrated,
    "fields": details,
    "issues": issues,
    "scope": "ordinary edits",
    "geometry": false,
    "style": false,
  }
  { input: merged, plan: result, report, }
}

///|
fn capture_changes(
  a : Evidence,
  b : Evidence,
  region : String,
  sources : Obj,
  seen : Map[String, Bool],
  issues : Array[Json],
  changes : Array[Json],
) -> Unit raise {
  let ids : Map[String, Bool] = Map([])
  for id, _ in a.scene.overrides {
    ids[id] = true
  }
  for id, _ in b.scene.overrides {
    ids[id] = true
  }
  for id, _ in ids {
    if a.scene.overrides.get(id) == b.scene.overrides.get(id) {
      continue
    }
    if seen.contains(id) {
      raise @forge.Invalid(id + ": ambiguous adopted key")
    }
    seen[id] = true
    guard a.nodes.get(id) is Some(n) && b.nodes.get(id) is Some(t) else {
      issues.push({ "zone": region, "kind": "missing", "id": id })
      continue
    }
    let old = a.witness(n, sources)
    let next = b.witness(t, sources)
    if witness_change(old, next) is Some(kind) {
      issues.push({ "zone": region, "kind": kind, "id": id })
      continue
    }
    changes.push({
      "zone": region,
      "id": id,
      "asset": n.asset,
      "before": Json::object(old),
      "adopted": {
        "params": value(next, "params"),
        "edit": value(next, "edit"),
      },
    })
  }
}

///|
/// Field policy and the second build are identical for both kinds of input.
/// Only the host's dispatch and the way edits reach the scene differ.
fn merge_changes(
  fresh : Evidence,
  region : String,
  items : Array[Obj],
  sources : Obj,
  edits : Obj,
  proposed : Obj,
  issues : Array[Json],
  details : Array[Json],
  conflict : (Obj, String, String?) -> Unit raise,
  rebuild : (Obj) -> Evidence raise,
) -> (Int32, Int32, Int32) raise {
  let mut applied = 0
  let mut same = 0
  let mut migrated = 0
  let checks : Array[PreserveCheck] = []
  let results : Array[Json] = []
  for row in items {
    let id = str(row, "id", "change")
    let old = params(row, "before", id)
    let accepted = params(row, "adopted", id)
    guard fresh.nodes.get(id) is Some(n) &&
      row.get("asset") == Some(Json::string(n.asset)) else {
      conflict(
        row,
        if fresh.nodes.contains(id) {
          "binding"
        } else {
          "missing"
        },
        Some(region),
      )
      continue
    }
    let actual = fresh.witness(n, sources)
    if witness_change(old, actual) is Some(kind) {
      conflict(row, kind, Some(region))
      continue
    }
    let patch = params(actual, "edit", id).copy()
    let target = params(accepted, "edit", id)
    let kept = []
    let fields = changed_fields(params(old, "edit", id), target)
    for field in fields {
      let a = field.state(old)
      let b = field.state(accepted)
      let c = field.state(actual)
      let detail : Obj = {
        "zone": region,
        "from": value(row, "zone"),
        "id": id,
        "field": field.key,
        "child": field.child,
        "base": a,
        "adopted": b,
        "next": c,
      }
      if c == b {
        detail["status"] = "already"
      } else if c == a {
        field.put(patch, target)
        detail["status"] = if field.patch(target).contains(field.key) {
          "applied"
        } else {
          "removed"
        }
      } else {
        detail["kind"] = "field"
        issues.push(Json::object(detail))
        continue
      }
      kept.push((field, detail))
    }
    if !kept.is_empty() {
      checks.push({ id, before: old, fields: kept, })
      if patch.is_empty() {
        proposed.remove(id)
      } else {
        proposed[id] = {
          "id": id,
          "asset": n.asset,
          "params": Json::object(patch),
        }
      }
    }
  }
  if checks.is_empty() {
    return (0, 0, 0)
  }
  // A removed override can expose an unexpected inherited value.
  // Restore only the affected fields, then recheck the whole combination.
  try {
    for pass in 0..<2 {
      let verified = rebuild(proposed)
      let mut retry = false
      for check in checks {
        let id = check.id
        guard verified.nodes.get(id) is Some(n) else {
          raise @forge.Invalid(id + ": missing after merge")
        }
        let checked = verified.witness(n, sources)
        if witness_change(check.before, checked) is Some(kind) {
          raise @forge.Invalid(id + ": " + kind)
        }
        let patch = params(checked, "edit", id).copy()
        let original = fresh.scene.overrides.get_or_default(id, Map([]))
        for (field, detail) in check.fields {
          let state = field.state(checked)
          if detail.contains("kind") {
            if state != detail["next"] {
              raise @forge.Invalid(id + ": rollback changed again")
            }
            continue
          }
          if detail["adopted"] != state {
            if pass > 0 {
              raise @forge.Invalid(
                id + ": dependent field changed after rollback",
              )
            }
            field.put(patch, original)
            detail.remove("status")
            detail["kind"] = "rollback"
            detail["observed"] = state
            issues.push(Json::object(detail))
            retry = true
          } else {
            detail["verified"] = state
          }
        }
        if patch.is_empty() {
          proposed.remove(id)
        } else {
          proposed[id] = {
            "id": id,
            "asset": n.asset,
            "params": Json::object(patch),
          }
        }
      }
      if !retry {
        break
      }
    }
  } catch {
    @forge.Invalid(msg) => {
      issues.push({
        "kind": "rollback",
        "zone": region,
        "message": msg,
        "unchecked": checks.map(check => check.id),
      })
      return (0, 0, 0)
    }
    e => raise e
  }
  for check in checks {
    let mut crosses = false
    for (_, detail) in check.fields {
      if detail.contains("kind") {
        continue
      }
      if detail["status"] == "already" {
        same += 1
      } else {
        applied += 1
      }
      crosses = detail["from"] != detail["zone"]
      results.push(Json::object(detail))
    }
    if crosses {
      migrated += 1
    }
    if proposed.get(check.id) is Some(change) {
      edits[check.id] = change
    } else {
      edits.remove(check.id)
    }
  }

  details.append(results)
  (applied, same, migrated)
}
