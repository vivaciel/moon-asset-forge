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
  origin : Scene,
  source : Map[String, Node],
  id : String,
) -> Map[String, Node] raise {
  let dest = self.relative_nodes(id)
  for key, n in source {
    guard dest.get(key) is Some(t) else {
      raise @forge.Invalid(id + ": missing child " + key)
    }
    if origin.node_source(n) != self.node_source(t) ||
      (
        key != "." &&
        relative_key(source["."].id, n.parent.unwrap()) !=
        relative_key(id, t.parent.unwrap())
      ) {
      raise @forge.Invalid(
        t.id + ": source or parent mismatch, expected " + origin.node_source(n),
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
  style : Json?
  fork : (String, Json)?
}

///|
/// Isolated replays preflight each target. Only the safe, disjoint
/// selections are merged. One final rebuild and pair of packs per batch.
/// With world=(manifest, zone ID, new world basename), raw and expanded are
/// the zone template. copy is the world and fork is an optional new template.
pub fn Scene::reuse(
  self : Scene,
  raw : Json,
  expanded : Json,
  book : @forge.Catalog,
  id : String,
  edit : Json,
  targets : Array[String],
  style~ : Json = Json::empty_object(),
  look~ : Bool = false,
  donor? : Kept,
  world? : (Json, String, String),
) -> Reuse raise {
  let origin = match donor {
    Some(item) => item.scene
    None => self
  }
  let source = origin.relative_nodes(id)
  let patch = obj(edit, "edit", "")
  guard !targets.is_empty() && look == patch.is_empty() else {
    raise @forge.Invalid("expected targets and edits")
  }
  let appearance = if look { Some(look_index(self.pack(style~))) } else { None }
  let bindings : Obj = Map([])
  let occupied : Map[String, Bool] = Map([])
  if donor is None {
    for _, n in source {
      occupied[n.id] = true
    }
  }
  let reference = match donor {
    Some(item) if look => Some(item.index)
    _ => appearance
  }
  let accepted : Map[String, Scene] = Map([])
  let rows : Array[Json] = []
  let changes : Array[Json] = []
  let mut same = 0
  let mut conflicts = 0
  let mut unknown = 0
  for target in targets {
    for key, _ in self.branch(target) {
      if occupied.contains(key) {
        raise @forge.Invalid(key + ": overlapping targets or source")
      }
      occupied[key] = true
    }
    let row : Obj = { "id": target }
    try {
      let dest = self.compatible(origin, source, target)
      let snapshot = self.focus(expanded, target)
      let (delta, paths) = match reference {
        None => (self.sparse_patch(dest, patch), Map([]))
        Some(index) => {
          let diff = index.compare(source, appearance.unwrap(), dest)
          row["before"] = diff
          let delta = if diff is Object(m) && m["mesh"] == 0 && m["pose"] == 0 {
            Json::empty_object()
          } else {
            self.look_patch(origin, source, dest, snapshot, book)
          }
          (delta, index.materials(appearance.unwrap(), source, dest, style))
        }
      }
      if delta is Object(items) && items.is_empty() && paths.is_empty() {
        if reference is Some(index) {
          ignore(
            index.compare(
              source,
              appearance.unwrap(),
              dest,
              require_mesh=true,
              require_material=true,
            ),
          )
        }
        same += 1
        row["status"] = "same"
      } else {
        let (preview, writes) = preview_focus(snapshot, delta, book)
        if reference is Some(index) {
          let isolated = look_index(preview.pack())
          ignore(
            index.compare(
              source,
              isolated,
              preview.compatible(origin, source, target),
              require_mesh=true,
            ),
          )
        }
        for key, v in paths {
          bindings[key] = v
        }
        if !paths.is_empty() {
          row["paths"] = Json::object(paths)
        }
        changes.append(writes)
        accepted[target] = preview
        row["status"] = "applied"
        row["edit"] = delta
      }
      if look {
        row["exact"] = true
      }
    } catch {
      MissingGeometry(msg) => {
        unknown += 1
        row["status"] = "unchecked"
        row["reason"] = Json::string(msg)
      }
      @forge.Invalid(msg) => {
        conflicts += 1
        row["status"] = "conflict"
        row["reason"] = Json::string(msg)
      }
      e => raise e
    }
    rows.push(Json::object(row))
  }
  let info : Obj = {
    "source": id,
    "applied": accepted.length(),
    "same": same,
    "conflicts": conflicts,
    "unchecked": unknown,
    "targets": rows,
    "uncheckedAspects": if look {
      ["visibility"]
    } else {
      ["visibility", "appearance"]
    },
  }
  if world is Some((_, zone, _)) {
    info["zone"] = Json::string(zone)
  }
  let report = Json::object(info)
  if accepted.is_empty() {
    return { report, copy: None, pack: None, style: None, fork: None, }
  }
  let (result, next, region, fork) = match world {
    None =>
      if changes.is_empty() {
        (raw, self, None, None)
      } else {
        (
          merge_edits(raw, changes),
          build(merge_edits(expanded, changes), book),
          None,
          None,
        )
      }
    Some((manifest, key, name)) => {
      let (world, template, fork) = revise_zone(
        manifest, raw, key, name, changes,
      )
      let zone = World::new(world).zone(key)
      let data = if fork is Some(_) {
        let doc = obj(expanded, key, "").copy()
        doc["edits"] = value(obj(template, key, ""), "edits")
        Json::object(doc)
      } else {
        expanded
      }
      (world, zone.build(data, book), Some(zone), fork.map(f => (f, template)))
    }
  }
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
    for _, n in next.compatible(self, original, target) {
      let prev = original[relative_key(target, n.id)]
      if n.seed != prev.seed || n.asset != prev.asset {
        raise @forge.Invalid(n.id + ": seed or binding changed")
      }
    }
  }
  let before = match appearance {
    Some(index) => index.pack
    None => self.pack(style~)
  }
  let revised = match reference {
    Some(index) => index.with_bindings(style, bindings)
    None => None
  }
  let after = next.pack(style=revised.unwrap_or(style), zone?=region)
  if reference is Some(index) {
    let final_index = look_index(after)
    for target in roots {
      ignore(
        index.compare(
          source,
          final_index,
          next.compatible(origin, source, target),
          require_mesh=true,
          require_material=true,
        ),
      )
    }
  }
  info["impact"] = self.pack_diff(next, roots, before, after)
  { report, copy: Some(result), pack: Some(after), style: revised, fork, }
}
