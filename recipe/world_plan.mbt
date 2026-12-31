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
  land : Json?
  // Only plan_snapshot requests the spatial and dependency index.
  index : Json?
}

///|
priv struct Partition {
  zone : Zone
  inverse : @forge.Transform
  groups : Map[String, Array[@forge.Placement]]
  styles : Obj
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
  tiled~ : Bool = false,
) -> Json raise {
  replay_slots(
    source,
    self.groups,
    self.styles,
    self.edits,
    relative=if global { None } else { Some(self) },
    tiled~,
  )
}

///|
/// Also used by the pre-grass pass, which needs only the retained author
/// calls, in world coordinates, without terrain or generated vegetation.
fn replay_slots(
  source : Obj,
  groups : Map[String, Array[@forge.Placement]],
  styles : Obj,
  edits : Array[Json],
  relative~ : Partition? = None,
  tiled~ : Bool = false,
) -> Json raise {
  let data = source.copy()
  data.remove("spaces")
  if relative is None {
    data["edits"] = Json::array(edits)
  }
  data["seedScope"] = "shared"
  let scene = []
  for row in arr(source, "scene", "plan") {
    let m = obj(row, "scene", "")
    if m.get("follow") is Some(String(leader)) {
      if groups.contains(leader) {
        scene.push(row)
      }
      continue
    }
    let name = identifier(m, "scene")
    guard groups.get(name) is Some(items) else { continue }
    let spec = m.copy()
    if !styles.is_empty() || spec.contains("slotDefaults") {
      let defaults = params(spec, "slotDefaults", name)
      spec.remove("slotDefaults")
      let changes : Obj = Map([])
      for item in items {
        if styles.get(name + "/" + item.key) is Some(style) {
          changes[item.key] = Json::object(
            overlay(obj(style, name, ""), params(defaults, item.key, name)),
          )
        } else if defaults.get(item.key) is Some(style) {
          changes[item.key] = style
        }
      }
      if !changes.is_empty() {
        spec["slotDefaults"] = Json::object(changes)
      }
    }
    scene.push(
      slot_call(
        spec,
        if relative is Some(part) {
          items.map(item => {
            let pose = part.inverse.compose(item.pose)
            // The generated ground spans this exact zone. Subtracting a
            // large world origin back out of a tiny half-extent can cause
            // adjacent tiles to disagree on their shared edge by an ulp.
            let localized = if tiled && name == "terrain" {
              {
                ..pose,
                position: @forge.vec(
                  part.zone.area.width / 2,
                  pose.position.y,
                  part.zone.area.depth / 2,
                ),
              }
            } else {
              pose
            }
            { ..item, pose: localized, }
          })
        } else {
          items
        },
      ),
    )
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
  self.plan_with_capture(input, book)
}

///|
fn Project::plan_with_capture(
  self : Project,
  input : Json,
  book : @forge.Catalog,
  capture? : (String, SharedSlots) -> Unit raise,
  review? : LandReview,
  routes? : Array[Json],
  observe? : (String, RoutedSlot, String, String?) -> Unit raise,
) -> WorldPlan raise {
  let sample = self.sample_plan(input, book, capture?)
  let { raw, grid, calls, edits, land, .. } = sample
  let (inputs, report) = match land {
    None => {
      if review is Some(summary) {
        summary.stage = "replay"
        for item in sample.items {
          if !calls[item.batch].contains("follow") {
            summary.placed += 1
          }
        }
      }
      (sample.items, None)
    }
    Some(field) => {
      if routes is Some(output) {
        for
          row in arr(obj(field.surface.expanded(), "land", ""), "roads", "land") {
          output.push(
            field.surface.road(str(obj(row, "road", ""), "id", "road")),
          )
        }
      }
      let summary = review.unwrap_or(LandReview::new())
      let (kept, report) = field.place(sample.items, calls, review=summary)
      summary.stage = "replay"
      if summary.edit_warning != "" {
        sample.warnings.insert(0, summary.edit_warning)
      }
      if summary.manual > 0 {
        sample.warnings.insert(0, summary.warning)
      }
      if report is Object(m) &&
        m["skipped"] is Array(skips) &&
        !skips.is_empty() {
        sample.warnings.push(
          "land: skipped " +
          skips.length().to_string() +
          " leader slots, see land.json",
        )
      }
      (kept, Some(report))
    }
  }
  let indices : Map[String, Int32] = Map([])
  let specs = match grid {
    Some(grid) => grid.partition(inputs, calls, indices)
    None => sample.explicit
  }
  let rows = zone_rows(specs)
  let manifest : Json = {
    "format": 1,
    "seed": seed(raw, "plan"),
    "zones": rows,
  }
  let rectangles = routes.map(_ => [])
  let world = read_world(manifest, index?=rectangles)
  // Capture author batches before injecting synthetic terrain calls.
  let index = if routes is Some(paths) && rectangles is Some(boxes) {
    let contacts = match land {
      Some(field) => field.surface.road_contacts()
      None => Some(Map([]))
    }
    Some(snapshot_index(sample, boxes, paths, contacts))
  } else {
    None
  }
  let parts : Array[Partition] = []
  let tiles : Map[String, Json] = Map([])
  let grass = land.bind(field => field.grass)
  if grass is Some(_) {
    self.grass_contacts(sample, inputs, indices, book)
  }
  for i, zone in world.zones {
    if land is Some(field) {
      let (asset, call) = field.ground(zone)
      let defs = [asset]
      let list = [call]
      if grass is Some(cover) {
        let items = cover.slots(zone, field.styles)
        if !items.is_empty() {
          defs.push(cover.asset)
          list.push(slot_call(cover.call(), items))
        }
      }
      // Synthetic layers follow the same placement and replay checks.
      // Their footprint never pushes author-defined slots or moves a seam.
      for row in list {
        let m = obj(row, "ground", "")
        calls[identifier(m, "ground")] = m
      }
      let unit : Json = {
        "format": 1,
        "seed": raw["seed"],
        "assets": Json::array(defs),
        "scene": Json::array(list),
      }
      ignore(
        assemble(unit, book, route=item => {
          if inputs.length() >= 200000 {
            raise @forge.Invalid(
              "land: global root budget exceeded including terrain",
            )
          }
          indices[item.batch + "/" + item.item.key] = i
          inputs.push(item)
        }),
      )
      tiles[zone.id] = asset
    }
    parts.push({
      zone,
      inverse: zone.frame.inverse(),
      groups: Map([]),
      styles: Map([]),
      edits: [],
    })
  }
  let mut positions = 0
  let slots : Array[Json] = []
  let owners : Map[String, Partition] = Map([])
  // Dispatch top-level poses only. No children or per-instance generator
  // calls are issued until the owning zone has been established.
  let expected : Map[String, (String, Int32, @forge.Transform)] = Map([])
  for input in inputs {
    let { batch, item, asset, branch, .. } = input
    let key = item.key
    let id = batch + "/" + key
    let call = calls[batch]
    let part = if call.get("follow") is Some(String(leader)) {
      guard owners.get(leader + "/" + key) is Some(part) else {
        raise @forge.Invalid(id + ": missing leader slot")
      }
      part
    } else {
      let part = match indices.get(id) {
        Some(index) => parts[index]
        None => owner_at(parts, id, item.pose.position)
      }
      let items = part.groups.get_or_default(batch, [])
      items.push(item)
      part.groups[batch] = items
      if land is Some(field) && field.styles.get(id) is Some(style) {
        part.styles[id] = style
      }
      positions += 1
      part
    }
    if observe is Some(receive) {
      let leader = if call.get("follow") is Some(String(name)) {
        Some(name)
      } else {
        None
      }
      receive(id, input, part.zone.id, leader)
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
  // Both batch and slot key are slash-free. This selects the owner only;
  // the normal edit consumer still validates the complete path and asset.
  for item in edits {
    let id = str(obj(item, "edit", ""), "id", "edit")
    guard id.split("/").take(2).collect() is [batch, key] &&
      owners.get(batch.to_owned() + "/" + key.to_owned()) is Some(part) else {
      let root = id.split("/").take(2).collect().join("/")
      raise @forge.Invalid("stale target " + id + skipped_reason(report, root))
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
    let source = if tiles.get(zone.id) is Some(asset) {
      let copy = raw.copy()
      let defs = arr(raw, "assets", "plan").copy()
      defs.push(asset)
      let list = arr(raw, "scene", "plan").copy()
      // materialize substitutes the concrete slots owned by this zone.
      list.push({ "id": "terrain", "asset": "terrain" })
      if grass is Some(cover) && part.groups.contains("groundGrass") {
        defs.push(cover.asset)
        list.push(Json::object(cover.call()))
      }
      copy["assets"] = Json::array(defs)
      copy["scene"] = Json::array(list)
      copy
    } else {
      raw
    }
    let recipe = part.materialize(source, tiled=land is Some(_))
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
    let absolute = build(
      self.expand(part.materialize(source, global=true)),
      book,
    )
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
    index,
    world: manifest,
    recipes,
    slots,
    positions,
    instances,
    warnings: sample.warnings,
    land: report,
  }
}

///|
priv struct PlanSample {
  raw : Obj
  grid : Grid?
  explicit : Array[Json]
  calls : Map[String, Obj]
  downstream : Map[String, String]?
  edits : Array[Json]
  items : Array[RoutedSlot]
  warnings : Array[String]
  land : Landscape?
}

///|
fn Project::sample_plan(
  self : Project,
  input : Json,
  book : @forge.Catalog,
  capture? : (String, SharedSlots) -> Unit raise,
) -> PlanSample raise {
  let original = obj(
    input, "plan", "format seed zones land moves assets spaces scene edits about namespace version",
  )
  let raw = original.copy()
  let zones = value(raw, "zones")
  let grid = if zones is Object(_) { Some(read_grid(zones)) } else { None }
  let has_land = raw.contains("land")
  if has_land &&
    arr(raw, "assets", "plan").any(v => {
      v is Object(def) && def.get("id") == Some("terrain")
    }) {
    raise @forge.Invalid("land reserves asset id terrain")
  }
  raw.remove("moves")
  raw.remove("land")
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
    if has_land && name == "terrain" {
      raise @forge.Invalid("land reserves batch id terrain")
    }
    if calls.contains(name) {
      raise @forge.Invalid("scene: duplicate " + name)
    }
    calls[name] = call
  }
  let edits = if raw.contains("edits") { arr(raw, "edits", "plan") } else { [] }
  raw.remove("edits")
  // Sample rules once. Keep only placements and their already resolved
  // slot bounds until automatic seams (if requested) are known.
  let inputs : Array[RoutedSlot] = []
  fn collect(item : RoutedSlot) -> Unit raise {
    if inputs.length() >= 200000 {
      raise @forge.Invalid(
        "world-plan: global root budget exceeded (200000 including followers), split the plan",
      )
    }
    inputs.push(item)
  }
  let mut routed = None
  let roads = road_pass(original, raw, calls, grid, inputs, land => {
    routed = Some(land)
  })
  let planned = assemble(
    self.expand(Json::object(raw)),
    book,
    route=collect,
    roads?,
    capture?,
  ) catch {
    @forge.Invalid(msg) if msg.contains("placement budget exceeded") =>
      raise @forge.Invalid(
        msg + " (max 20000 per rule, split the call or increase spacing)",
      )
    e => raise e
  }
  if roads is Some(_) {
    let groups : Map[String, Array[RoutedSlot]] = Map([])
    for entry in inputs {
      let group = groups.get_or_default(entry.batch, [])
      group.push(entry)
      groups[entry.batch] = group
    }
    inputs.clear()
    for name, _ in calls {
      if groups.get(name) is Some(group) {
        inputs.append(group)
      }
    }
  }
  let moves = apply_moves(original, inputs, calls, edits, planned.warnings)
  let land = if has_land {
    guard grid is Some(region) else {
      raise @forge.Invalid(
        "land: provide zones as a grid with width, depth, rows and columns",
      )
    }
    let landscape_data = if routed is Some(field) {
      let boxes = region.envelopes(inputs, calls)
      {
        ..field,
        boxes,
        moves,
        intents: read_intents(field.options, calls, boxes),
      }
    } else {
      landscape(original, region, inputs, calls, moves)
    }
    let field = landscape_data.apply_bands(inputs, calls, region)
    Some({ ..field, grass: field.ground_grass(raw, calls, book), })
  } else {
    None
  }
  let explicit = if grid is None { arr(original, "zones", "plan") } else { [] }
  {
    raw,
    grid,
    explicit,
    downstream: roads.map(pass => pass.downstream),
    calls,
    edits,
    items: inputs,
    warnings: planned.warnings,
    land,
  }
}

///|
/// Give host algorithms the actual reserved bounds, world poses and stable
/// keys before filtering. No partitioning, mesh generation or edit replay.
pub fn Project::land_candidates(
  self : Project,
  input : Json,
  book : @forge.Catalog,
) -> Json raise {
  let sample = self.sample_plan(input, book)
  guard sample.land is Some(field) else {
    raise @forge.Invalid("expected land in source plan")
  }
  let (_, report) = field.place(sample.items, sample.calls, inspect=true)
  report
}

///|
fn zone_rows(specs : Array[Json]) -> Array[Json] raise {
  let rows : Array[Json] = []
  for i, item in specs {
    let at = "zones[\{i}]"
    let spec = obj(item, at, "id width depth position yaw scale").copy()
    spec["recipe"] = Json::string("zones/" + identifier(spec, at) + ".json")
    rows.push(Json::object(spec))
  }
  rows
}

///|
/// Freeze definition bindings, retain editable rules and expose the same
/// resolved routes used for planning. No second sampling pass.
pub fn Project::plan_snapshot(
  self : Project,
  input : Json,
  book : @forge.Catalog,
) -> (Json, WorldPlan, Array[Json]) raise {
  let copy = obj(self.expand(input), "plan", "")
  let source = obj(input, "plan", "")
  for key in ["about", "namespace", "version"] {
    if source.get(key) is Some(v) {
      copy[key] = v
    }
  }
  let routes = []
  let frozen = Json::object(copy)
  let result = Project::new().plan_with_capture(frozen, book, routes~)
  (frozen, result, routes)
}
