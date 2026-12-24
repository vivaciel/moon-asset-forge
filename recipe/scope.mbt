///|
/// Report exact differences without putting prototype bytes in the response.
fn scope_change(
  id : String,
  old : Json?,
  fresh : Json?,
  direct : Bool,
  all : Bool,
) -> Json {
  let fields : Array[String] = []
  let values : Obj = Map([])
  match (old, fresh) {
    (Some(Object(a)), Some(Object(b))) => {
      let keys = a.copy()
      for key, v in b {
        keys[key] = v
      }
      for key, _ in keys {
        if a.get(key) == b.get(key) {
          continue
        }
        fields.push(key)
        if key != "mesh" && (all || key == "position" || key == "size") {
          values[key] = [
            a.get_or_default(key, Json::null()),
            b.get_or_default(key, Json::null()),
          ]
        }
      }
    }
    (None, _) => fields.push("added")
    _ => fields.push("removed")
  }
  {
    "id": id,
    "direct": direct,
    "fields": fields,
    "values": Json::object(values),
  }
}

///|
/// Plan from a validated scene and its expanded recipe. Layout checks extend
/// through the enclosing scene or zone. Only the owning call is meshed.
pub fn Scene::focus_scope(
  self : Scene,
  expanded : Json,
  id : String,
  delta : Json,
  book : @forge.Catalog,
  zone? : Zone,
  geometry~ : Bool = true,
  all~ : Bool = false,
) -> Json raise {
  let edits = self.changes(id, delta)
  if edits.is_empty() {
    raise @forge.Invalid("edit.json: no changes to apply")
  }
  let direct : Obj = Map([])
  for edit in edits {
    let e = obj(edit, "edit", "")
    direct[str(e, "id", "edit")] = e["params"]
  }
  let next = match zone {
    Some(z) => z.build_trial(expanded, book, false, edits)
    None => build(merge_edits(expanded, edits), book)
  }
  let owner = self.focus_owner(id).id
  let before = self.impact_index(owner, geometry)
  let after = next.impact_index(owner, geometry)
  // A pack carries only bindings for external resources. Never certify
  // a retry that would need a host model for its local OBJ.
  let external = [before, after]
    .iter()
    .flat_map(rows => rows.values())
    .any(row => row is Object(m) && m.contains("external"))
  let diff : Map[String, Bool] = Map([])
  for key, row in before {
    if after.get(key) != Some(row) {
      diff[key] = true
    }
  }
  for key, _ in after {
    if !before.contains(key) {
      diff[key] = true
    }
  }
  let changes : Array[Json] = []
  for key, _ in diff {
    if !all && changes.length() == 6 {
      break
    }
    changes.push(
      scope_change(
        key,
        before.get(key),
        after.get(key),
        direct.contains(key),
        all,
      ),
    )
  }
  let mut candidate = self.node(id)
  let mut reason = Json::null()
  let mut levels = 0
  while true {
    let root = candidate.id
    levels += 1
    let blocked = try {
      self.check_scope(next, root, false)
      // The same actual local prototypes used by impact, including draw
      // closures whose visible metadata did not change.
      let old = self.branch(root)
      let new_nodes = next.branch(root)
      diff
      .keys()
      .find_first(k => !old.contains(k) && !new_nodes.contains(k))
      .map(k => k + ": changed outside selection")
    } catch {
      @forge.Invalid(msg) => Some(msg)
      e => raise e
    }
    if blocked is Some(msg) {
      if root == owner {
        raise @forge.Invalid(msg)
      }
      if levels == 1 {
        reason = Json::string(msg)
      }
      candidate = self.node(candidate.parent.unwrap())
      continue
    }
    let patch : Obj = Map([])
    for key, params in direct {
      patch[relative_key(root, key)] = params
    }
    if external && geometry {
      return {
        "status": "unknown",
        "complete": false,
        "owner": owner,
        "target": id,
        "geometry": false,
        "scope": Json::null(),
        "error": "external resource in " +
        owner +
        ", inspect bindings with --layout",
      }
    }
    let status = if root == id { "keep" } else { "expand" }
    return {
      "status": status,
      "target": id,
      "scope": root,
      "owner": owner,
      "geometry": geometry,
      "complete": geometry,
      "levels": levels,
      "nodes": self.count(),
      "compared": before.length(),
      "reason": reason,
      "edit": Json::object(patch),
      "changed": diff.length(),
      "omitted": diff.length() - changes.length(),
      "changes": changes,
    }
  } nobreak {
    raise @forge.Invalid("no enclosing scope")
  }
}
