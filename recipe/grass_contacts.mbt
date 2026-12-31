///|
/// Group only retained families. The reservation decides which zone owns a
/// family, never which parts of its courtyard, bridge or shoreline are bare.
fn Project::grass_contacts(
  self : Project,
  sample : PlanSample,
  kept : Array[RoutedSlot],
  owners : Map[String, Int32],
  book : @forge.Catalog,
  probe? : Int32,
) -> Unit raise {
  guard !owners.is_empty() &&
    sample.land is Some(field) &&
    field.grass is Some(cover) else {
    return
  }
  let groups : Map[Int32, Map[String, Array[@forge.Placement]]] = Map([])
  let edits : Map[Int32, Array[Json]] = Map([])
  for entry in kept {
    let { batch, item, .. } = entry
    guard !sample.calls[batch].contains("follow") &&
      owners.get(batch + "/" + item.key) is Some(zone) else {
      continue
    }
    let group = groups.get_or_default(zone, Map([]))
    let slots = group.get_or_default(batch, [])
    slots.push(item)
    group[batch] = slots
    groups[zone] = group
  }
  for edit in sample.edits {
    let id = str(obj(edit, "edit", ""), "id", "edit")
    guard id.split("/").take(2).collect() is [batch, key] &&
      sample.calls.get(batch.to_owned()) is Some(call) else {
      continue
    }
    let name = if call.get("follow") is Some(String(leader)) {
      leader
    } else {
      batch.to_owned()
    }
    if owners.get(name + "/" + key.to_owned()) is Some(zone) {
      let list = edits.get_or_default(zone, [])
      list.push(edit)
      edits[zone] = list
    }
  }
  for zone, group in groups {
    let input = replay_slots(
      sample.raw,
      group,
      field.styles,
      edits.get_or_default(zone, []),
    )
    let scene = build(self.expand(input), book)
    for node in scene.nodes {
      cover.contact(node, scene.node_source(node), probe?)
    }
  }
}

///|
fn GroundGrass::charge(self : GroundGrass) -> Unit raise {
  self.work += 1
  if self.work > 32000000 {
    raise @forge.Invalid("land.grass: contact budget exceeded, split plan")
  }
}

///|
fn GroundGrass::contact(
  self : GroundGrass,
  n : Node,
  source : String,
  probe? : Int32,
) -> Unit raise {
  let t = n.world
  guard @library.ground_contact(source, n.config, n.bounds, t) is Some(solid) else {
    return
  }
  fn insert(key : Int32) -> Unit raise {
    self.charge()
    let bucket = self.contacts.get_or_default(key, [])
    bucket.push(solid)
    self.contacts[key] = bucket
  }
  if probe is Some(cell) {
    insert(cell)
    return
  }
  let p = t.position
  let s = self.surface
  let box : Occupied = {
    id: n.id,
    left: p.x,
    right: p.x,
    back: p.z,
    front: p.z,
  }
  ignore(footprint_inside(t, n.bounds, n.id, v => box.cover_point(v)))
  let margin = self.radius * MAX_PATCH_SCALE
  for j in s.row(box.back - margin)..<(s.row(box.front + margin) + 1) {
    for i in s.column(box.left - margin)..<(s.column(box.right + margin) + 1) {
      let key = j * s.nx + i
      if !self.cells[key] {
        continue
      }
      insert(key)
    }
  }
}

///|
/// A buried slab leaves the dry bank above it intact. A raised deck clears
/// the tallest blades. On slopes, divide the vertical gap by the local
/// grade to bound how far the next tuft can reach towards the waterline.
fn GroundGrass::clearance(
  self : GroundGrass,
  x : Double,
  z : Double,
  radius : Double,
  probe~ : Bool = false,
) -> Double raise {
  let s = self.surface
  guard self.contacts.get(s.row(z) * s.nx + s.column(x)) is Some(bucket) else {
    return radius
  }
  let grade = if probe { 0.0 } else { self.grade(x, z, radius) }
  let y = s.height(x, z)
  let mut reach = radius
  for b in bucket {
    self.charge()
    let gap = (y - b.top).max(b.bottom - y - self.blade * MAX_PATCH_SCALE)
    if gap > 1.0e-8 + grade * reach {
      continue
    }
    let edge = (b.distance)(x, z)
    if edge <= 1.0e-8 && gap <= 1.0e-8 {
      return 0
    }
    let vertical = if gap > 1.0e-8 && grade > 0 { gap / grade } else { 0.0 }
    reach = reach.min(edge.max(vertical))
  }
  reach
}
