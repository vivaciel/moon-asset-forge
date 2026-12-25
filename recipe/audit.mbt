///|
/// Hold only the input templates between zones. Use the actual zone build,
/// including overrides, descendants, refinements, seeded rules and bounds.
priv struct AuditTemplate {
  data : Json
  refs : Obj
}

///|
priv struct AuditZone {
  zone : Zone
  template : AuditTemplate
  scene : Scene
  nodes : Map[String, Node]
}

///|
fn audit_zone(
  zone : Zone,
  templates : Map[String, AuditTemplate],
  load : (String) -> (Json, Json) raise,
  book : @forge.Catalog,
) -> AuditZone raise {
  let template = match templates.get(zone.file) {
    Some(t) => t
    None => {
      let (raw, data) = load(zone.file)
      let refs : Obj = Map([])
      for item in arr(obj(raw, zone.file, ""), "assets", zone.file) {
        let row = obj(item, zone.file, "")
        if row.get("ref") is Some(link) {
          refs[identifier(row, zone.file)] = link
        }
      }
      let t : AuditTemplate = { data, refs, }
      templates[zone.file] = t
      t
    }
  }
  let scene = zone.build(template.data, book)
  let nodes = Map([])
  for n in scene.nodes {
    nodes[n.id] = n
  }
  { zone, template, scene, nodes, }
}

///|
/// Compare output by key. The position in a JSON array is not an identity.
fn AuditZone::differs(self : AuditZone, other : AuditZone) -> Bool {
  if self.zone.frame != other.zone.frame ||
    self.zone.area.width != other.zone.area.width ||
    self.zone.area.depth != other.zone.area.depth ||
    self.zone.seed != other.zone.seed ||
    self.template.refs != other.template.refs ||
    self.scene.overrides != other.scene.overrides ||
    self.scene.refinements.original != other.scene.refinements.original ||
    self.nodes.length() != other.nodes.length() {
    return true
  }
  for key, n in self.nodes {
    guard other.nodes.get(key) is Some(t) &&
      n.asset == t.asset &&
      n.parent == t.parent &&
      n.pose == t.pose &&
      n.seed == t.seed &&
      n.config == t.config &&
      same_bounds(n.bounds, t.bounds) &&
      self.scene.node_source(n) == other.scene.node_source(t) &&
      n.part.map(p => (p.external, p.slot, p.sockets)) ==
      t.part.map(p => (p.external, p.slot, p.sockets)) else {
      return true
    }
  }
  false
}

///|
/// Local aliases can hide a replacement even when the leaf code and
/// coordinates agree. Compare bindings all the way to the placement.
fn AuditZone::identity(self : AuditZone, target : Node) -> Array[Json] {
  self.evidence().identity(target)
}

///|
priv struct Evidence {
  scene : Scene
  nodes : Map[String, Node]
  refs : Obj
  frame : @forge.Transform
}

///|
fn AuditZone::evidence(self : AuditZone) -> Evidence {
  {
    scene: self.scene,
    nodes: self.nodes,
    refs: self.template.refs,
    frame: self.zone.frame,
  }
}

///|
fn Evidence::identity(self : Evidence, target : Node) -> Array[Json] {
  let chain : Array[Json] = []
  let mut n = target
  while true {
    let row : Obj = {
      "id": n.id,
      "asset": n.asset,
      "source": self.scene.node_source(n),
    }
    if self.mount_binding(n) is Some(host) {
      row["mount"] = host
    }
    if n.invocation is Some(_) {
      if self.refs.get(n.asset) is Some(link) {
        row["ref"] = link
      }
      let a = self.scene.assets[n.asset]
      row["footprint"] = dimensions(a.bounds)
      if a.kind is Built(entry, defaults) {
        // Different local templates can reuse the same name and source.
        // Colour-only variations are not a new structural binding.
        let shape : Obj = Map([])
        for field, value in defaults {
          if !(entry.fields[field].kind is RGB) {
            shape[field] = value
          }
        }
        row["shape"] = Json::object(shape)
      }
      if a.kind is Group(children, _) {
        let bindings : Obj = Map([])
        for c in children {
          bindings[c.name] = Json::array(c.candidates().map(Json::string))
        }
        row["children"] = Json::object(bindings)
      }
    }
    if n.part is Some(part) && part.slot is Some(slot) {
      row["slot"] = Json::string(slot)
    }
    chain.push(Json::object(row))
    guard n.parent is Some(parent) else { break }
    n = self.nodes[parent]
  }
  chain
}

///|
fn AuditZone::describe(self : AuditZone, n : Node) -> Json {
  let row : Obj = {
    "zone": self.zone.id,
    "id": n.id,
    "asset": n.asset,
    "source": self.scene.node_source(n),
    "worldPosition": self.zone.frame.apply(n.world.position).to_json(),
  }
  if self.scene.overrides.get(n.id) is Some(edit) {
    row["fields"] = Json::array(edit.keys().map(Json::string).collect())
  }
  Json::object(row)
}

///|
fn audit_distance(a : @forge.Vec, b : @forge.Vec) -> Double {
  let d = a.plus(b.times(-1))
  (d.x * d.x + d.y * d.y + d.z * d.z).sqrt()
}

///|
/// Candidate hints are restricted to reported conflicts. Even a single
/// matching anchor is not evidence of intent to move an edit.
priv struct AuditSite {
  position : @forge.Vec
  asset : String
  source : String
  report : Obj
  candidates : Array[Json]
  mut count : Int32
}

///|
fn audit_sites(
  sites : Array[AuditSite],
  world : World,
  templates : Map[String, AuditTemplate],
  book : @forge.Catalog,
) -> Unit raise {
  if sites.is_empty() {
    return
  }
  // Only revisit zones covering a reported position. Input is already
  // validated and cached. Never write or remove an edit to obtain a hint.
  for zone in world.zones {
    let inverse = zone.frame.inverse()
    let covered = sites.filter(site => {
      inside(inverse.apply(site.position), zone.area)
    })
    if covered.is_empty() {
      continue
    }
    let scene = zone.build(templates[zone.file].data, book)
    for n in scene.nodes {
      let p = zone.frame.apply(n.world.position)
      for site in covered {
        if n.asset != site.asset ||
          audit_distance(p, site.position) > 1.0e-6 ||
          scene.node_source(n) != site.source {
          continue
        }
        site.count += 1
        if site.candidates.length() < 3 {
          site.candidates.push({
            "zone": zone.id,
            "id": n.id,
            "edited": scene.overrides.contains(n.id),
          })
        }
      }
    }
  }
  for site in sites {
    site.report["atPreviousPosition"] = Json::array(site.candidates)
    site.report["candidateCount"] = Json::number(site.count.to_double())
    site.report["ambiguous"] = Json::boolean(site.count > 1)
  }
}

///|
/// The two loaders return (raw template, expanded template) for each
/// relative path. The host may resolve them against distinct projects.
pub fn World::audit(
  self : World,
  after : World,
  book : @forge.Catalog,
  load_before : (String) -> (Json, Json) raise,
  load_after : (String) -> (Json, Json) raise,
  follow~ : Bool = false,
  all~ : Bool = false,
) -> Json raise {
  let left = Map([])
  let right = Map([])
  let ids : Map[String, Bool] = Map([])
  for zone in self.zones {
    left[zone.id] = zone
    ids[zone.id] = true
  }
  for zone in after.zones {
    right[zone.id] = zone
    ids[zone.id] = true
  }
  let names = ids.keys().collect()
  names.sort()
  let base = Map([])
  let fresh = Map([])
  let affected = []
  let issues : Array[Json] = []
  let moves : Array[Json] = []
  let sites : Array[AuditSite] = []
  let mut edits = 0
  let mut added = 0
  let mut modified = 0
  let mut conflicts = 0
  let mut followed = 0
  let mut complete = true
  fn issue(row : Obj) -> Bool {
    conflicts += 1
    if all || issues.length() < 6 {
      issues.push(Json::object(row))
      return true
    }
    false
  }
  for zone in names {
    let mut valid = true
    fn invalid(side : String, msg : String) -> AuditZone? {
      valid = false
      complete = false
      ignore(
        issue({ "kind": "invalid", "side": side, "zone": zone, "message": msg }),
      )
      None
    }
    let a = match left.get(zone) {
      None => None
      Some(z) =>
        Some(audit_zone(z, base, load_before, book)) catch {
          @forge.Invalid(msg) => invalid("before", msg)
          e => raise e
        }
    }
    let b = match right.get(zone) {
      None => None
      Some(z) =>
        Some(audit_zone(z, fresh, load_after, book)) catch {
          @forge.Invalid(msg) => invalid("after", msg)
          e => raise e
        }
    }
    if !valid {
      affected.push(zone)
      if a is Some(old) {
        edits += old.scene.overrides.length()
        if issues.last() is Some(Object(row)) &&
          row.get("zone") == Some(Json::string(zone)) {
          let prior = old.scene.overrides
            .keys()
            .take(3)
            .map(id => old.describe(old.nodes[id]))
            .collect()
          row["uncheckedEdits"] = Json::number(
            old.scene.overrides.length().to_double(),
          )
          row["beforeExamples"] = Json::array(prior)
        }
      }
      continue
    }
    let changed = !(a is Some(l) && b is Some(r) && !l.differs(r))
    if changed {
      affected.push(zone)
    }
    let prior_conflicts = conflicts
    if b is Some(new_zone) {
      for id, _ in new_zone.scene.overrides {
        if !(a is Some(old) && old.scene.overrides.contains(id)) {
          added += 1
        }
      }
    }
    guard a is Some(old) else { continue }
    for id, edit in old.scene.overrides {
      edits += 1
      let n = old.nodes[id]
      let position = old.zone.frame.apply(n.world.position)
      let row : Obj = { "before": old.describe(n), "after": Json::null() }
      let kind = if b is Some(current) && current.nodes.get(id) is Some(t) {
        let distance = audit_distance(
          position,
          current.zone.frame.apply(t.world.position),
        )
        row["after"] = current.describe(t)
        row["distance"] = Json::number(distance)
        let chain = old.identity(n)
        let next = current.identity(t)
        if chain != next {
          row["oldBinding"] = Json::array(chain)
          row["newBinding"] = Json::array(next)
          "identity"
        } else if current.scene.overrides.get(id) is Some(patch) {
          if edit != patch {
            modified += 1
          }
          if overlay(edit, patch) != patch {
            "fieldsRemoved"
          } else if distance > 1.0e-6 {
            if follow {
              followed += 1
              if all || moves.length() < 6 {
                moves.push(Json::object(row))
              }
              continue
            }
            "moved"
          } else {
            continue
          }
        } else {
          "removed"
        }
      } else {
        "missing"
      }
      row["kind"] = Json::string(kind)
      if issue(row) {
        sites.push({
          position,
          asset: n.asset,
          source: old.scene.node_source(n),
          report: row,
          candidates: [],
          count: 0,
        })
      }
    }
    if !changed && conflicts > prior_conflicts {
      affected.push(zone)
    }
  }
  if complete {
    audit_sites(sites, after, fresh, book)
  }
  let result : Obj = {
    "ok": conflicts == 0,
    "complete": complete,
    "geometry": false,
    "policy": if follow {
      "follow"
    } else {
      "review"
    },
    "zones": names.length(),
    "affectedCount": affected.length(),
    "affected": if all {
      affected
    } else {
      affected[:affected.length().min(24)].to_owned()
    },
    "edits": edits,
    "added": added,
    "modified": modified,
    "followed": followed,
    "moves": moves,
    "conflicts": conflicts,
    "issues": issues,
    "omitted": conflicts - issues.length(),
  }
  if conflicts > 0 {
    result["next"] = "用 world-find FILE ZONE --id ID 复核两稿。只在副本里改动。"
  }
  Json::object(result)
}
