///|
/// A bounded summary by top-level role. No vertex generation or serialization
/// of child transforms. Ask find for a precise path after choosing a role.
pub fn Scene::overview(self : Scene) -> Json {
  let counts : Map[(String, String), Int32] = Map([])
  let samples : Map[(String, String), String] = Map([])
  let mut placements = 0
  for n in self.nodes {
    if n.parent is Some(_) {
      continue
    }
    placements += 1
    let original = self.refinements.original.get_or_default(n.id, n.asset)
    let key = (original, n.asset)
    if !counts.contains(key) {
      samples[key] = n.id
    }
    counts[key] = counts.get_or_default(key, 0) + 1
  }
  let roles : Array[Json] = []
  for key, count in counts {
    if roles.length() == 32 {
      break
    }
    roles.push({
      "asset": key.0,
      "using": key.1,
      "count": count,
      "sample": samples[key],
    })
  }
  {
    "placements": placements,
    "refined": self.refinements.original.length(),
    "nodes": self.count(),
    "roles": roles,
    "omittedRoles": counts.length() - roles.length(),
    "warningCount": self.warnings.length(),
  }
}

///|
/// The world index is useful before loading *any* of its templates.
pub fn World::overview(self : World) -> Json {
  let counts : Map[String, Int32] = Map([])
  let samples : Map[String, String] = Map([])
  let mut changed = 0
  let overrides : Array[String] = []
  for zone in self.zones {
    if !counts.contains(zone.file) {
      samples[zone.file] = zone.id
    }
    counts[zone.file] = counts.get_or_default(zone.file, 0) + 1
    if !zone.refine.is_empty() || !zone.edits.is_empty() {
      changed += 1
      if overrides.length() < 32 {
        overrides.push(zone.id)
      }
    }
  }
  let templates : Array[Json] = []
  for file, count in counts {
    if templates.length() == 32 {
      break
    }
    templates.push({ "recipe": file, "zones": count, "sample": samples[file] })
  }
  {
    "zones": self.zones.length(),
    "zonesWithOverrides": changed,
    "overrideZones": overrides,
    "templates": templates,
    "omittedTemplates": counts.length() - templates.length(),
  }
}
