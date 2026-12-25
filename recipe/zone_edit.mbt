///|
/// Keep sparse edits on the zone. Fork the raw template only when a write
/// overlaps a template edit or changes the definition. The host supplies
/// a fresh world file's basename, and writes any fork in the same folder.
pub fn revise_zone(
  manifest : Json,
  raw : Json,
  zone : String,
  name : String,
  changes : Array[Json],
  swapped~ : Bool = false,
) -> (Json, Json, String?) raise {
  guard name.has_suffix(".json") && !name.contains("/") else {
    raise @forge.Invalid("expected new world file name")
  }
  fn edit_id(edit : Json) -> String raise {
    str(obj(edit, "edit", ""), "id", "edit")
  }
  let inherited : Map[String, Bool] = Map([])
  if raw is Object(t) && t.get("edits") is Some(Array(edits)) {
    for edit in edits {
      inherited[edit_id(edit)] = true
    }
  }
  let zone_edits = []
  let shared = []
  for e in changes {
    if inherited.contains(edit_id(e)) {
      shared.push(e)
    } else {
      zone_edits.push(e)
    }
  }
  let template = if shared.is_empty() { raw } else { merge_edits(raw, shared) }
  let fork = if shared.is_empty() && !swapped {
    None
  } else {
    Some(name.strip_suffix(".json").unwrap().to_owned() + ".zone.json")
  }
  guard manifest is Object(source) && source.get("zones") is Some(Array(zones)) else {
    raise @forge.Invalid("invalid world")
  }
  let world = source.copy()
  let rows = zones.copy()
  let mut found = false
  for i, row in zones {
    if row is Object(m) && m.get("id") == Some(Json::string(zone)) {
      found = true
      let item = m.copy()
      if fork is Some(path) {
        item["recipe"] = Json::string(path)
      }
      rows[i] = if zone_edits.is_empty() {
        Json::object(item)
      } else {
        merge_edits(Json::object(item), zone_edits)
      }
    }
    if row is Object(z) && z.get("recipe") is Some(String(path)) {
      let normalized = path
        .split("/")
        .filter(part => part != "." && part != "")
        .map(part => part.to_owned())
        .collect()
        .join("/")
      if normalized == name || Some(normalized) == fork {
        raise @forge.Invalid(path + ": destination reserved by world template")
      }
    }
  }
  if !found {
    raise @forge.Invalid("missing zone " + zone)
  }
  world["zones"] = Json::array(rows)
  (Json::object(world), template, fork)
}
