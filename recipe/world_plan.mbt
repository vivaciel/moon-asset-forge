///|
/// Editable, file-system independent output. recipes is keyed by each
/// zone's relative recipe filename. slots records world-space root poses.
pub struct WorldPlan {
  world : Json
  recipes : Map[String, Json]
  slots : Array[Json]
  positions : Int32
  instances : Int32
  warnings : Array[String]
}

///|
priv struct Partition {
  zone : Zone
  inverse : @forge.Transform
  groups : Map[String, Array[@forge.Placement]]
  edits : Array[Json]
}

///|
fn owner_at(
  parts : Array[Partition],
  id : String,
  p : @forge.Vec,
) -> Partition raise {
  let mut owner : Partition? = None
  for part in parts {
    if inside(part.inverse.apply(p), part.zone.area) {
      if owner is Some(other) {
        raise @forge.Invalid(
          id +
          ": ambiguous boundary between " +
          other.zone.id +
          " and " +
          part.zone.id,
        )
      }
      owner = Some(part)
    }
  }
  guard owner is Some(part) else {
    raise @forge.Invalid(id + ": no zone at " + p.to_json().stringify())
  }
  part
}

///|
/// The source call's full frame is already in each slot, including space,
/// translation, yaw and scale. Followers still compose their own offsets.
fn Partition::materialize(
  self : Partition,
  source : Obj,
  global~ : Bool = false,
) -> Json raise {
  let data = source.copy()
  data.remove("spaces")
  if global {
    data["edits"] = Json::array(self.edits)
  }
  data["seedScope"] = "shared"
  let scene = []
  for row in arr(source, "scene", "plan") {
    let m = obj(row, "scene", "")
    if m.get("follow") is Some(String(leader)) {
      if self.groups.contains(leader) {
        scene.push(row)
      }
      continue
    }
    let name = identifier(m, "scene")
    guard self.groups.get(name) is Some(items) else { continue }
    let call = m.copy()
    for
      k in [
        "position", "yaw", "pitch", "scale", "rule", "params", "space", "width",
        "depth",
      ] {
      call.remove(k)
    }
    call["slots"] = slots_json(
      if global {
        items
      } else {
        items.map(item => { ..item, pose: self.inverse.compose(item.pose), })
      },
    )
    scene.push(Json::object(call))
  }
  data["scene"] = Json::array(scene)
  Json::object(data)
}

///|
fn same_pose(a : @forge.Transform, b : @forge.Transform) -> Bool {
  let d = a.position.plus(b.position.times(-1))
  let sign = if a.w * b.w +
    a.axis.x * b.axis.x +
    a.axis.y * b.axis.y +
    a.axis.z * b.axis.z <
    0 {
    -1.0
  } else {
    1.0
  }
  let q = a.axis.plus(b.axis.times(-sign))
  d.x.abs().max(d.y.abs()).max(d.z.abs()) <= 1.0e-6 &&
  (a.scale - b.scale).abs() <= 1.0e-8 * a.scale &&
  (a.w - b.w * sign).abs().max(q.x.abs()).max(q.y.abs()).max(q.z.abs()) <=
  1.0e-8
}

///|
/// Generate in one global frame, then verify every local replay including
/// SDK children, mixed choices, ordinary edits and shared layer poses.
pub fn Project::world_plan(
  self : Project,
  input : Json,
  book : @forge.Catalog,
) -> WorldPlan raise {
  let raw = obj(
    input, "plan", "format seed zones assets spaces scene edits about namespace version",
  ).copy()
  let rows : Array[Json] = []
  for i, item in arr(raw, "zones", "plan") {
    let at = "zones[\{i}]"
    let spec = obj(item, at, "id width depth position yaw scale").copy()
    spec["recipe"] = Json::string("zones/" + identifier(spec, at) + ".json")
    rows.push(Json::object(spec))
  }
  let manifest : Json = {
    "format": 1,
    "seed": seed(raw, "plan"),
    "zones": rows,
  }
  let world = World::new(manifest)
  raw.remove("zones")
  let calls : Map[String, Obj] = Map([])
  for item in arr(raw, "scene", "plan") {
    let call = obj(item, "scene", "")
    let name = identifier(call, "scene")
    if !call.contains("rule") &&
      !call.contains("slots") &&
      !call.contains("follow") {
      raise @forge.Invalid(name + ": world-plan expects rule, slots or follow")
    }
    calls[name] = call
  }
  let edits = if raw.contains("edits") { arr(raw, "edits", "plan") } else { [] }
  raw.remove("edits")
  let parts : Array[Partition] = []
  for zone in world.zones {
    parts.push({
      zone,
      inverse: zone.frame.inverse(),
      groups: Map([]),
      edits: [],
    })
  }
  let mut positions = 0
  let slots : Array[Json] = []
  let owners : Map[String, Partition] = Map([])
  // Dispatch top-level poses only. No children or per-instance generator
  // calls are issued until the owning zone has been established.
  let expected : Map[String, (String, Int32, @forge.Transform)] = Map([])
  fn route(
    batch : String,
    item : @forge.Placement,
    asset : String,
    branch : Int32,
  ) -> Unit raise {
    let key = item.key
    let id = batch + "/" + key
    if owners.length() >= 200000 {
      raise @forge.Invalid(
        "world-plan: global root budget exceeded (200000 including followers), split the plan",
      )
    }
    let call = calls[batch]
    let part = if call.get("follow") is Some(String(leader)) {
      guard owners.get(leader + "/" + key) is Some(part) else {
        raise @forge.Invalid(id + ": missing leader slot")
      }
      part
    } else {
      let part = owner_at(parts, id, item.pose.position)
      let items = part.groups.get_or_default(batch, [])
      items.push(item)
      part.groups[batch] = items
      positions += 1
      part
    }
    owners[id] = part
    expected[id] = (asset, branch, item.pose)
    slots.push({
      "id": id,
      "zone": part.zone.id,
      "batch": batch,
      "key": key,
      "asset": asset,
      "seed": branch,
      "world": transform_json(item.pose),
      "rule": value(call, "rule"),
      "follow": value(call, "follow"),
    })
  }
  let planned = assemble(self.expand(Json::object(raw)), book, route~) catch {
    @forge.Invalid(msg) if msg.contains("placement budget exceeded") =>
      raise @forge.Invalid(
        msg + " (max 20000 per rule, split the call or increase spacing)",
      )
    e => raise e
  }
  // Both batch and slot key are slash-free. This selects the owner only;
  // the normal edit consumer still validates the complete path and asset.
  for item in edits {
    let id = str(obj(item, "edit", ""), "id", "edit")
    guard id.split("/").take(2).collect() is [batch, key] &&
      owners.get(batch.to_owned() + "/" + key.to_owned()) is Some(part) else {
      raise @forge.Invalid("stale target " + id)
    }
    part.edits.push(item)
  }
  let mut instances = 0
  let recipes = Map([])
  for i, part in parts {
    let zone = part.zone
    if !part.edits.is_empty() && rows[i] is Object(spec) {
      spec["edits"] = Json::array(part.edits)
    }
    let recipe = part.materialize(raw)
    recipes[zone.file] = recipe
    let assigned = { ..zone, edits: part.edits, }
    let replay = assigned.build(self.expand(recipe), book) catch {
      @forge.Invalid(msg) if msg.contains("instance budget exceeded") =>
        raise @forge.Invalid(
          msg +
          " (max 20000 nodes per zone, split " +
          zone.id +
          " or reduce density)",
        )
      e => raise e
    }
    // Check against the world-space subset independently, before converting
    // slots to local coordinates. Both builds keep the ordinary zone budget.
    let absolute = build(self.expand(part.materialize(raw, global=true)), book)
    if absolute.count() != replay.count() {
      raise @forge.Invalid(zone.id + ": partition size changed")
    }
    for j, n in replay.nodes {
      let original = absolute.nodes[j]
      if n.parent is None {
        guard expected.get(n.id) is Some((name, branch, pose)) &&
          owners[n.id].zone.id == zone.id &&
          name == n.asset &&
          n.seed == branch &&
          same_pose(pose, original.world) else {
          raise @forge.Invalid(zone.id + "/" + n.id + ": slot replay mismatch")
        }
        if n.invocation is Some(call) && call.reserve is Some(reserve) {
          zone.check_footprint(
            n.world,
            reserve,
            zone.id + "/" + n.id + " reserve",
          )
        }
        expected.remove(n.id)
      }
      guard original.id == n.id &&
        original.parent == n.parent &&
        original.asset == n.asset &&
        original.seed == n.seed &&
        original.config == n.config &&
        same_bounds(original.bounds, n.bounds) &&
        same_pose(original.world, zone.frame.compose(n.world)) else {
        raise @forge.Invalid(
          zone.id + "/" + n.id + ": partition replay mismatch",
        )
      }
    }
    instances += replay.count()
  }
  for id, _ in expected {
    raise @forge.Invalid(id + ": missing from zone replay")
  }
  {
    world: manifest,
    recipes,
    slots,
    positions,
    instances,
    warnings: planned.warnings,
  }
}
