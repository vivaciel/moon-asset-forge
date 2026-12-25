///|
/// The concrete sibling is part of the binding, even if another guide
/// evaluates to an identical point. Record the versioned alias when known.
fn Evidence::mount_binding(self : Evidence, n : Node) -> Json? {
  guard self.scene.mounts.get(n.id) is Some(Object(m)) else { return None }
  let value = m.copy()
  if m.get("asset") is Some(String(asset)) && self.refs.get(asset) is Some(link) {
    value["ref"] = link
  }
  Some(Json::object(value))
}

///|
fn mount_index(chain : Array[Json]) -> Int32? {
  for i, row in chain {
    if row is Object(m) && m.contains("mount") {
      return Some(i)
    }
  }
  None
}

///|
/// Only allow the named mounted subtree to move rigidly. Its local parts
/// and all ancestors above it must still agree. At its enclosing group
/// ignore unrelated sibling additions/removals, never the two participants.
fn mount_compatible(old : Obj, fresh : Obj, id : String) -> Bool raise {
  let a = arr(old, "binding", id)
  let b = arr(fresh, "binding", id)
  guard mount_index(a) is Some(index) && a.length() == b.length() else {
    return false
  }
  let left = read_slots(arr(old, "poses", id), id)
  let right = read_slots(arr(fresh, "poses", id), id)
  guard left.length() == a.length() && right.length() == a.length() else {
    return false
  }
  if (left[index].pose.scale - right[index].pose.scale).abs() >
    1.0e-8 * left[index].pose.scale {
    return false
  }
  let inv_a = left[index].pose.inverse()
  let inv_b = right[index].pose.inverse()
  for i, row in a {
    let before = obj(row, id, "").copy()
    let after = obj(b[i], id, "").copy()
    if i == index + 1 &&
      before.contains("children") &&
      after.contains("children") {
      let m = obj(a[index], id, "")
      let mount = params(m, "mount", id)
      let guide = str(mount, "guide", id)
      let owner = if mount.contains("batch") {
        str(mount, "batch", id)
      } else {
        str(m, "id", id)
      }
      for path in [owner, guide] {
        let key = path.split("/").collect().last().unwrap().to_owned()
        if params(before, "children", id).get(key) !=
          params(after, "children", id).get(key) {
          return false
        }
      }
      before.remove("children")
      after.remove("children")
    }
    if before != after {
      return false
    }
    if i > index && !same_pose(left[i].pose, right[i].pose) {
      return false
    }
    if i < index &&
      !same_pose(inv_a.compose(left[i].pose), inv_b.compose(right[i].pose)) {
      return false
    }
  }
  true
}

///|
/// Compute possible mount baselines from a real recipe build. Mismatches
/// stay on their old baseline so normal replay reports the conflict.
pub fn Project::mount_facts(
  self : Project,
  snapshots : Array[Json],
  input : Json,
  book : @forge.Catalog,
) -> Json raise {
  let evidence = self.edit_evidence(input, book)
  let sources = preservation_sources(input)
  let facts : Obj = Map([])
  let mut mounted = false
  for snapshot in snapshots {
    for change in validate_preservation(obj(snapshot, "snapshot", "")) {
      let row = obj(change, "change", "")
      let id = str(row, "id", "change")
      let old = params(row, "before", id)
      guard mount_index(arr(old, "binding", id)) is Some(_) else { continue }
      mounted = true
      guard evidence.nodes.get(id) is Some(n) else { continue }
      let fresh = evidence.witness(n, sources)
      if mount_compatible(old, fresh, id) {
        facts[id] = { "binding": fresh["binding"], "poses": fresh["poses"] }
      }
    }
  }
  if !mounted {
    raise @forge.Invalid("--follow-mount requires a recorded named mounting")
  }
  Json::object(facts)
}

///|
/// Keep the sealed original rounds. Only the placement evidence changes,
/// never the recorded field values used in the three-way merge.
pub fn align_mount(snapshots : Array[Json], facts : Json) -> Array[Json] raise {
  let active = obj(facts, "mountBaseline", "")
  let seen = Map([])
  let out = []
  for snapshot in snapshots {
    let copy = obj(snapshot, "snapshot", "").copy()
    let changes = []
    for change in validate_preservation(copy) {
      let row = obj(change, "change", "").copy()
      let id = str(row, "id", "change")
      guard active.get(id) is Some(Object(fresh)) else {
        changes.push(change)
        continue
      }
      let before = params(row, "before", id).copy()
      guard mount_compatible(before, fresh, id) else {
        raise @forge.Invalid(id + ": incompatible mount baseline")
      }
      before["binding"] = fresh["binding"]
      before["poses"] = fresh["poses"]
      row["before"] = Json::object(before)
      changes.push(Json::object(row))
      seen[id] = true
    }
    copy["changes"] = Json::array(changes)
    out.push(Json::object(copy))
  }
  if seen.length() != active.length() {
    raise @forge.Invalid("unmatched mount baseline")
  }
  out
}
