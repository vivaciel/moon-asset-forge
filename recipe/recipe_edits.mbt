///|
fn Project::edit_evidence(
  self : Project,
  input : Json,
  book : @forge.Catalog,
) -> Evidence raise {
  let scene = build(self.expand(input), book)
  let nodes = Map([])
  for n in scene.nodes {
    nodes[n.id] = n
  }
  let refs : Obj = Map([])
  for item in arr(obj(input, "recipe", ""), "assets", "recipe") {
    let m = obj(item, "asset", "")
    if m.get("ref") is Some(link) {
      refs[identifier(m, "asset")] = link
    }
  }
  { scene, nodes, refs, frame: @forge.at(0, 0, 0), }
}

///|
/// Only explicit adoption of ordinary parameter edits. Structural changes
/// need their own source of truth, even when the old target still exists.
pub fn Project::capture_recipe(
  self : Project,
  base : Json,
  adopted : Json,
  book : @forge.Catalog,
) -> Json raise {
  let a = obj(base, "base", "").copy()
  let b = obj(adopted, "adopted", "").copy()
  a.remove("edits")
  b.remove("edits")
  if a != b {
    raise @forge.Invalid("recipe adoption requires edits only")
  }
  let before = self.edit_evidence(base, book)
  let after = self.edit_evidence(adopted, book)
  let issues = []
  let changes = []
  capture_changes(
    before,
    after,
    "recipe",
    preservation_sources(base),
    Map([]),
    issues,
    changes,
  )
  let record : Obj = {
    "format": "recipe-preserve@1",
    "changes": changes,
    "issues": issues,
    "targets": changes.length(),
  }
  ignore(validate_preservation(record))
  Json::object(record)
}

///|
pub fn Project::preserve_recipe(
  self : Project,
  snapshot : Json,
  input : Json,
  book : @forge.Catalog,
) -> (Json, Json) raise {
  let record = obj(snapshot, "snapshot", "")
  guard record.get("format") == Some("recipe-preserve@1") else {
    raise @forge.Invalid("expected recipe-preserve@1 snapshot")
  }
  let entries = validate_preservation(record)
  let issues = arr(record, "issues", "snapshot").copy()
  let fresh = self.edit_evidence(input, book)
  let edits = edit_index(
    if input is Object(m) && m.get("edits") is Some(Array(items)) {
      items
    } else {
      []
    },
  )
  let details = []
  let rows = []
  let seen = Map([])
  for entry in entries {
    let row = obj(entry, "change", "")
    let id = str(row, "id", "change")
    if seen.contains(id) {
      raise @forge.Invalid("duplicate snapshot key " + id)
    }
    seen[id] = true
    rows.push(row)
  }
  let (applied, already, _) = merge_changes(
    fresh,
    "recipe",
    rows,
    preservation_sources(input),
    edits,
    edits.copy(),
    issues,
    details,
    (row, kind, _) => issues.push({ "id": value(row, "id"), "kind": kind }),
    patch => self.edit_evidence(with_edits(input, patch), book),
  )
  let merged = if applied == 0 { input } else { with_edits(input, edits) }
  let report : Json = {
    "ok": issues.is_empty(),
    "complete": issues.is_empty(),
    "applied": applied,
    "already": already,
    "conflicts": issues.length(),
    "fields": details,
    "issues": issues,
    "geometry": false,
    "style": false,
  }
  (merged, report)
}
