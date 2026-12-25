///|
/// Native math libraries can disagree in the last bits of sin/cos.
/// Snap only a temporary comparison copy to a 2^-40 grid. Large doubles
/// already fall on that grid. Never change the bytes or key used by hosts.
fn Prepared::replay_key(self : Prepared) -> String {
  fn snap(x : Double) -> Double {
    if x.abs() >= 4096.0 {
      return x
    }
    let scale = 1099511627776.0
    let n = (x * scale).round()
    if n == 0 {
      0.0
    } else {
      n / scale
    }
  }

  let copy : Prepared = {
    positions: self.positions.map(snap),
    normals: self.normals.map(snap),
    colors: self.colors,
    indices: self.indices,
  }
  mesh_key(copy.encode())
}

///|
/// Reconcile only a one-to-one rename of mesh keys. Compare the entire
/// reconstructed manifest so no other field can slip through a fallback.
/// The original proof and the local pack must both remain untouched.
fn replay_matches(
  proof : Json,
  actual : Json,
  saved : Obj,
  checks : Obj,
) -> Bool {
  if proof == actual {
    return true
  }
  guard !saved.is_empty() &&
    proof is Object(old) &&
    old.get("instances") is Some(Array(before)) &&
    actual is Object(now) &&
    now.get("instances") is Some(Array(after)) &&
    now.get("meshes") is Some(Object(current)) &&
    before.length() == after.length() &&
    saved.length() == current.length() else {
    return false
  }
  let aliases : Map[String, String] = Map([])
  let files : Obj = Map([])
  let rows = []
  for i, item in after {
    guard item is Object(row) && row.get("mesh") is Some(String(key)) else {
      rows.push(item)
      continue
    }
    guard before[i] is Object(original) &&
      original.get("mesh") is Some(String(previous)) else {
      return false
    }
    if aliases.get(key) is Some(known) {
      if known != previous {
        return false
      }
    } else {
      // An existing byte key may never be reinterpreted as another prototype.
      guard !files.contains(previous) &&
        saved.get(previous) is Some(String(check)) &&
        (
          key == previous ||
          (!saved.contains(key) && checks.get(key) == Some(Json::string(check)))
        ) else {
        return false
      }
      aliases[key] = previous
      files[previous] = Json::string("meshes/" + previous + ".json")
    }
    let copy = row.copy()
    copy["mesh"] = Json::string(previous)
    rows.push(Json::object(copy))
  }
  let normalized = now.copy()
  normalized["instances"] = Json::array(rows)
  normalized["meshes"] = Json::object(files)
  files.length() == current.length() && Json::object(normalized) == proof
}
