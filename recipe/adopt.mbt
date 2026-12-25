///|
/// Fold a kept invocation into a private, repeatable asset. Keep child
/// guards and sparse parameters, not scene IDs or baked positions.
fn promote_defaults(definition : Obj, saved : Obj, unit : Obj) -> Unit raise {
  let children = params(definition, "childDefaults", "kept").copy()
  let mut root = overlay(
    params(definition, "params", "kept"),
    params(unit, "override", "kept"),
  )
  for item in arr(saved, "edits", "kept") {
    let row = obj(item, "edit", "id asset params")
    let key = relative_key("unit", str(row, "id", "edit"))
    let patch = params(row, "params", "edit")
    if key == "." {
      root = overlay(root, patch)
    } else {
      put_default(children, key, str(row, "asset", "edit"), patch)
    }
  }
  if !root.is_empty() {
    definition["params"] = Json::object(root)
  }
  if !children.is_empty() {
    definition["childDefaults"] = Json::object(children)
  }
}

///|
/// Check the promoted unit at its original replay seed, without relying
/// on any instance-specific material path that won't repeat for new slots.
fn Kept::check_default(
  self : Kept,
  key : String,
  doc : Obj,
  book : @forge.Catalog,
  style : Json,
) -> Unit raise {
  let bindings = obj(style, "style", "").copy()
  bindings.remove("paths")
  let unit = build(
    {
      "format": 1,
      "seed": value(obj(self.recipe, "kept", ""), "seed"),
      "assets": doc["assets"],
      "scene": [{ "id": "unit", "asset": key }],
    },
    book,
  )
  let source = self.scene.relative_nodes("unit")
  let dest = unit.compatible(self.scene, source, "unit")
  let exported = look_index(unit.pack(style=Json::object(bindings)))
  ignore(self.index.materials(exported, source, dest, Json::object(bindings)))
  let diff = self.index.compare(
    source,
    exported,
    dest,
    require_mesh=true,
    require_material=true,
  )
  if diff is Object(row) && row.get("params") != Some(0) {
    raise @forge.Invalid(key + ": promoted parameters differ")
  }
}

///|
/// Switch one existing rule. Refuse implicit reflow and material loss.
/// The caller may still use the resulting asset in other explicit calls.
pub fn Kept::adopt(
  self : Kept,
  project : Project,
  raw : Json,
  rule : String,
  book : @forge.Catalog,
  style~ : Json = {},
) -> Reuse raise {
  if raw is Object(input) && input.contains("zones") {
    raise @forge.Invalid(
      "adopt requires a rule in an ordinary recipe. Use place on the global plan for one instance, or borrow into WORLD --zone KEY for existing targets",
    )
  }
  let original = build(project.expand(raw), book)
  let doc = obj(raw, "recipe", "").copy()
  let calls = arr(doc, "scene", "recipe").copy()
  guard calls
    .iter()
    .find_first(item => {
      item is Object(m) && m.get("id") == Some(Json::string(rule))
    })
    is Some(Object(row)) &&
    (row.contains("rule") || row.contains("slots")) &&
    row.get("asset") is Some(String(old)) else {
    raise @forge.Invalid(
      rule + ": expected a top-level rule or slots with one asset",
    )
  }
  let patch = params(row, "override", rule)
  let config = self.scene.node("unit").config
  if overlay(config, patch) != config {
    raise @forge.Invalid(
      rule + ": conflicting placement override, review before adopting",
    )
  }
  let roots : Array[String] = []
  for id, name in original.batches {
    if name == rule {
      roots.push(id)
    }
  }
  if roots.is_empty() {
    raise @forge.Invalid(rule + ": no units fit, check space and spacing")
  }
  let (key, _) = self.import_definitions(
    doc,
    obj(self.recipe, "kept", ""),
    true,
  )
  let call = row.copy()
  call["asset"] = Json::string(key)
  for i, item in calls {
    if item is Object(m) && m.get("id") == Some(Json::string(rule)) {
      calls[i] = Json::object(call)
    }
  }
  doc["scene"] = Json::array(calls)
  // Only the asset guard on a selected root needs rebasing. Stale child
  // edits are errors, never removed to make an adoption succeed.
  if doc.get("edits") is Some(Array(edits)) {
    doc["edits"] = Json::array(
      edits.map(item => {
        if item is Object(m) &&
          m.get("id") is Some(String(id)) &&
          original.batches.get(id) == Some(rule) &&
          m.get("asset") == Some(Json::string(old)) {
          let next = m.copy()
          next["asset"] = Json::string(key)
          Json::object(next)
        } else {
          item
        }
      }),
    )
  }
  let result = Json::object(doc)
  let expanded = project.expand(result)
  let next = build(expanded, book)
  self.check_default(key, obj(expanded, "expanded", ""), book, style)
  let before = asset_at(original.assets, old, rule)
  let after = asset_at(next.assets, key, rule)
  after.bounds.check_slot(
    before.bounds,
    rule,
    reserve?=original.node(roots[0]).invocation.unwrap().reserve,
  )
  original.check_branches(next, roots, false, true)
  let pack = look_index(next.pack(style~))
  let owners : Map[String, String] = Map([])
  let source = self.scene.relative_nodes("unit")
  let mut exceptions = 0
  for n in next.nodes {
    let root = if n.parent is Some(parent) {
      guard owners.get(parent) is Some(id) else { continue }
      id
    } else {
      guard next.batches.get(n.id) == Some(rule) else { continue }
      if n.asset != key || original.refinements.original.contains(n.id) {
        raise @forge.Invalid(n.id + ": conflicting refinement")
      }
      n.id
    }
    owners[n.id] = root
    if next.overrides.contains(n.id) {
      exceptions += 1
    }
    let rel = relative_key(root, n.id)
    guard source.get(rel) is Some(expected) &&
      self.scene.node_source(expected) == next.node_source(n) else {
      raise @forge.Invalid(n.id + ": kept structure changed")
    }
    let from = self.index.visible(expected.id)
    let to = pack.visible(n.id)
    if from.get("material") != to.get("material") {
      raise @forge.Invalid(
        n.id + ": effective material differs, inspect style bindings",
      )
    }
  }
  if owners.length() != roots.length() * source.length() {
    raise @forge.Invalid(rule + ": kept structure changed")
  }
  let impact = original.pack_diff(next, roots, original.pack(style~), pack.pack)
  let report : Json = {
    "rule": rule,
    "asset": key,
    "previous": old,
    "placements": roots.length(),
    "instanceEdits": exceptions,
    "impact": impact,
    "targets": roots.map(id => { "id": id, "status": "applied" }),
    "uncheckedAspects": ["visibility", "collisions"],
  }
  {
    report,
    copy: Some(result),
    fork: None,
    pack: Some(pack.pack),
    style: if style == Json::empty_object() {
      None
    } else {
      Some(style)
    },
  }
}
