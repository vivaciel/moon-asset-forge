///|
/// Use a replayed round's direct writes, or all explicit overrides in the
/// chosen subtree. Placement defaults and generated followers stay live.
pub fn Scene::take(
  self : Scene,
  id : String,
  writes? : Array[Json],
) -> Json raise {
  let branch = self.branch(id)
  let edit : Obj = Map([])
  let mut descendants = 0
  for key, _ in branch {
    if self.overrides.get(key) is Some(patch) && !patch.is_empty() {
      if key != id {
        descendants += 1
      }
      if writes is None {
        edit[relative_key(id, key)] = Json::object(patch)
      }
    }
  }
  if writes is Some(items) {
    for item in items {
      let row = obj(item, "write", "id asset params")
      let key = str(row, "id", "write")
      let patch = params(row, "params", "write")
      guard branch.get(key) is Some(n) &&
        n.asset == str(row, "asset", "write") &&
        self.overrides.get(key) is Some(current) &&
        overlay(current, patch) == current else {
        raise @forge.Invalid(key + ": active write outside source or stale")
      }
      edit[relative_key(id, key)] = Json::object(patch)
    }
  }
  let root = branch[id]
  {
    "mode": if writes is Some(_) {
      "round"
    } else {
      "overrides"
    },
    "id": id,
    "asset": root.asset,
    "source": self.node_source(root),
    "nodes": branch.length(),
    "rootEdited": self.overrides.contains(id),
    "descendantEdits": descendants,
    "edit": Json::object(edit),
  }
}

///|
fn Scene::relative_nodes(self : Scene, id : String) -> Map[String, Node] raise {
  let out : Map[String, Node] = Map([])
  for key, n in self.branch(id) {
    out[relative_key(id, key)] = n
  }
  out
}

///|
/// Compare actual edges, not just the presence of a slash-prefixed key.
/// Recipe aliases may differ; every invoked generator must still match.
fn Scene::compatible(
  self : Scene,
  source : Map[String, Node],
  id : String,
) -> Map[String, Node] raise {
  let dest = self.relative_nodes(id)
  for key, n in source {
    guard dest.get(key) is Some(t) else {
      raise @forge.Invalid(id + ": missing child " + key)
    }
    if self.node_source(n) != self.node_source(t) ||
      (
        key != "." &&
        relative_key(source["."].id, n.parent.unwrap()) !=
        relative_key(id, t.parent.unwrap())
      ) {
      raise @forge.Invalid(
        t.id + ": source or parent mismatch, expected " + self.node_source(n),
      )
    }
  }
  if dest.length() != source.length() {
    raise @forge.Invalid(id + ": extra children")
  }
  dest
}

///|
fn Scene::sparse_patch(
  self : Scene,
  dest : Map[String, Node],
  edit : Obj,
) -> Json raise {
  let out : Obj = Map([])
  for key, v in edit {
    guard dest.get(key) is Some(t) else {
      raise @forge.Invalid("missing child " + key)
    }
    let patch : Obj = Map([])
    let current = self.overrides.get_or_default(t.id, Map([]))
    for field, value in obj(v, key, "") {
      if field == "rules" {
        raise @forge.Invalid(t.id + ": use focus for nested rule edits")
      }
      if t.config.get(field) == Some(value) {
        continue
      }
      if current.contains(field) {
        raise @forge.Invalid(t.id + ": conflicting override " + field)
      }
      patch[field] = value
    }
    if !patch.is_empty() {
      out[key] = Json::object(patch)
    }
  }
  Json::object(out)
}

///|
pub struct Reuse {
  report : Json
  copy : Json?
  pack : Pack?
}

///|
/// Isolated replays preflight each target. Only the safe, disjoint
/// selections are merged. One final rebuild and pair of packs per batch.
pub fn Scene::reuse(
  self : Scene,
  raw : Json,
  expanded : Json,
  book : @forge.Catalog,
  id : String,
  edit : Json,
  targets : Array[String],
  style~ : Json = Json::empty_object(),
) -> Reuse raise {
  let source = self.relative_nodes(id)
  let patch = obj(edit, "edit", "")
  guard !targets.is_empty() && !patch.is_empty() else {
    raise @forge.Invalid("expected targets and edits")
  }
  let occupied : Map[String, Bool] = Map([])
  for _, n in source {
    occupied[n.id] = true
  }
  let accepted : Map[String, Scene] = Map([])
  let rows : Array[Json] = []
  let changes : Array[Json] = []
  let mut same = 0
  let mut conflicts = 0
  for target in targets {
    for key, _ in self.branch(target) {
      if occupied.contains(key) {
        raise @forge.Invalid(key + ": overlapping targets or source")
      }
      occupied[key] = true
    }
    let row : Json = try {
      let dest = self.compatible(source, target)
      let delta = self.sparse_patch(dest, patch)
      if delta is Object(items) && items.is_empty() {
        same += 1
        { "id": target, "status": "same" }
      } else {
        let (preview, writes) = preview_focus(
          self.focus(expanded, target),
          delta,
          book,
        )
        changes.append(writes)
        accepted[target] = preview
        { "id": target, "status": "applied", "edit": delta }
      }
    } catch {
      @forge.Invalid(msg) => {
        conflicts += 1
        { "id": target, "status": "conflict", "reason": msg }
      }
      e => raise e
    }
    rows.push(row)
  }
  let info : Obj = {
    "source": id,
    "applied": accepted.length(),
    "same": same,
    "conflicts": conflicts,
    "unchecked": 0,
    "targets": rows,
    "uncheckedAspects": ["visibility", "appearance"],
  }
  let report = Json::object(info)
  if changes.is_empty() {
    return { report, copy: None, pack: None, }
  }
  let result = merge_edits(raw, changes)
  let next = build(merge_edits(expanded, changes), book)
  let roots = accepted.keys().collect()
  self.check_branches(next, roots, false, false)
  for target, preview in accepted {
    let actual = next.isolate(target)
    let a = preview.pack()
    let b = actual.pack()
    if preview.focus_layout() != actual.focus_layout() ||
      a.meshes != b.meshes ||
      a.manifest != b.manifest {
      raise @forge.Invalid(
        target + ": combined result differs from isolated preview",
      )
    }
    let original = self.relative_nodes(target)
    for _, n in next.compatible(original, target) {
      let prev = original[relative_key(target, n.id)]
      if n.seed != prev.seed || n.asset != prev.asset {
        raise @forge.Invalid(n.id + ": seed or binding changed")
      }
    }
  }
  let before = self.pack(style~)
  let after = next.pack(style~)
  info["impact"] = self.pack_diff(next, roots, before, after)
  { report, copy: Some(result), pack: Some(after), }
}
