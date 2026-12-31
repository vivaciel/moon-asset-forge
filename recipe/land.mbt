///|
priv struct Landscape {
  surface : @land.Surface
  grass : GroundGrass?
  groups : Map[String, Array[Band]]
  filtered : Map[String, String]
  styles : Obj
  readings : Obj
  boundary : Occupied
  options : Obj
  boxes : Map[String, Occupied]
  moves : Obj
  intents : Map[String, Intent]
  edited : Map[String, String]
}

///|
fn landscape(
  raw : Obj,
  grid : Grid,
  inputs : Array[RoutedSlot],
  calls : Map[String, Obj],
  moves : Obj,
  routing~ : Bool = false,
) -> Landscape raise {
  let m = obj(
    value(raw, "land"),
    "land",
    "terrain step relief roads maxGrade blocks gap avoid protect omit absolute color roadColor intent bands grass",
  )
  let terrain = m.get_or_default("terrain", "flat")
  if terrain is Array(_) && (m.contains("step") || m.contains("relief")) {
    raise @forge.Invalid(
      "land: the supplied height grid already defines step and relief",
    )
  }
  let surface = @land.Surface::new(
    grid.origin,
    grid.width,
    grid.depth,
    seed(raw, "plan"),
    terrain~,
    step=@forge.number(m.get_or_default("step", 2), "land.step", 0.01, 200000),
    relief=@forge.number(m.get_or_default("relief", 3), "land.relief", 0, 4000),
  )
  if m.contains("blocks") {
    surface.block(arr(m, "blocks", "land"))
  }
  let boxes = grid.envelopes(inputs, calls)
  let result : Landscape = {
    surface,
    grass: None,
    groups: Map([]),
    filtered: Map([]),
    styles: Map([]),
    readings: Map([]),
    boundary: grid.boundary(),
    options: m,
    boxes,
    moves,
    intents: if routing {
      Map([])
    } else {
      read_intents(m, calls, boxes)
    },
    edited: edited_leaders(raw, calls),
  }
  let fixed = result.names("protect", calls)
  let max_grade = m
    .get("maxGrade")
    .map(v => @forge.number(v, "land.maxGrade", 0, 10000))
  if m.contains("roads") {
    let keepout : Array[Json] = []
    let gap = @forge.number(m.get_or_default("gap", 0), "land.gap", 0, 10000)
    for item in inputs {
      let id = item.batch + "/" + item.item.key
      if fixed.contains(item.batch) || fixed.contains(id) {
        let b = boxes[id]
        keepout.push([
          (b.left - gap).max(grid.origin.x),
          (b.back - gap).max(grid.origin.z),
          (b.right + gap).min(grid.origin.x + grid.width),
          (b.front + gap).min(grid.origin.z + grid.depth),
        ])
      }
    }
    surface.pave(arr(m, "roads", "land"), keepout~, max_grade?)
  }
  result
}

///|
/// Make just the sampled heights and routed roads explicit. The rest of
/// the input stays procedural, including placement and avoidance.
pub fn Project::expand_land(
  self : Project,
  input : Json,
  book : @forge.Catalog,
) -> Json raise {
  let raw = obj(input, "plan", "").copy()
  guard self.sample_plan(input, book).land is Some(land) else {
    raise @forge.Invalid("expected land in source plan")
  }
  let options = land.options.copy()
  options.remove("step")
  options.remove("relief")
  let result = obj(land.surface.expanded(), "surface", "")
  options["terrain"] = result["terrain"]
  options["roads"] = result["roads"]
  raw["land"] = Json::object(options)
  Json::object(raw)
}

///|
fn Landscape::names(
  self : Landscape,
  name : String,
  calls : Map[String, Obj],
) -> Map[String, Bool] raise {
  let result = Map([])
  if self.options.contains(name) {
    for entry in arr(self.options, name, "land") {
      guard entry is String(id) && !result.contains(id) else {
        raise @forge.Invalid("land." + name + ": expected unique names")
      }
      if name == "protect" && id.contains("/") {
        guard self.boxes.contains(id) else {
          raise @forge.Invalid("land.protect: missing leader " + id)
        }
      } else if name != "omit" {
        guard calls.get(id) is Some(call) && !call.contains("follow") else {
          raise @forge.Invalid(
            "land." + name + ": expected a leader batch, got " + id,
          )
        }
      }
      result[id] = true
    }
  }
  result
}

///|
priv struct Clearance {
  surface : @land.Surface
  occupied : Map[Int32, Array[Occupied]]
  gap : Double
  mut work : Int32
}

///|
/// Compare reservations in world XZ, independent of which zone will own
/// the anchor. Only inspect buckets touched by the expanded footprint.
fn Clearance::conflict(
  self : Clearance,
  b : Occupied,
  reserve~ : Bool = true,
) -> Occupied? raise {
  let s = self.surface
  let gap = self.gap
  let l = b.left - gap
  let r = b.right + gap
  let t = b.back - gap
  let end = b.front + gap
  for j in s.row(t)..<(s.row(end) + 1) {
    for i in s.column(l)..<(s.column(r) + 1) {
      self.work += 1
      if self.work > 32000000 {
        raise @forge.Invalid(
          "land: clearance budget exceeded, adjust step or split plan",
        )
      }
      let name = s.obstacle(i, j)
      let x = s.origin.x + i.to_double() * s.dx
      let z = s.origin.z + j.to_double() * s.dz
      if name != "" &&
        l < x + s.dx - 1.0e-8 &&
        r > x + 1.0e-8 &&
        t < z + s.dz - 1.0e-8 &&
        end > z + 1.0e-8 {
        return Some({
          id: name,
          left: x,
          back: z,
          right: x + s.dx,
          front: z + s.dz,
        })
      }
      if self.occupied.get(j * s.nx + i) is Some(bucket) {
        self.work += bucket.length()
        if self.work > 32000000 {
          raise @forge.Invalid("land: clearance work budget exceeded")
        }
        for other in bucket {
          if b.overlaps(other, gap) {
            return Some(other)
          }
        }
      }
    }
  }
  if reserve {
    self.reserve_box(b)
  }
  None
}

///|
fn Occupied::overlaps(self : Occupied, other : Occupied, gap : Double) -> Bool {
  self.left - gap < other.right - 1.0e-8 &&
  self.right + gap > other.left + 1.0e-8 &&
  self.back - gap < other.front - 1.0e-8 &&
  self.front + gap > other.back + 1.0e-8
}

///|
fn Clearance::reserve_box(self : Clearance, b : Occupied) -> Unit {
  let s = self.surface
  for j in s.row(b.back)..<(s.row(b.front) + 1) {
    for i in s.column(b.left)..<(s.column(b.right) + 1) {
      let n = j * s.nx + i
      let bucket = self.occupied.get_or_default(n, [])
      bucket.push(b)
      self.occupied[n] = bucket
    }
  }
}

///|
/// Process protected batches first. Keep source order in the output.
/// Do not change any key, angle, random choice or per-instance branch.
fn Landscape::place(
  self : Landscape,
  inputs : Array[RoutedSlot],
  calls : Map[String, Obj],
  inspect~ : Bool = false,
  alternatives~ : Bool = false,
  page? : LandPage,
  capture? : (RoutedSlot) -> Unit,
  review~ : LandReview = LandReview::new(),
) -> (Array[RoutedSlot], Json) raise {
  let s = self.surface
  let m = self.options
  let policy = m.get_or_default("avoid", "skip")
  if policy != "skip" && policy != "error" && policy != "off" {
    raise @forge.Invalid("land.avoid: use skip, error or off")
  }
  let fixed = self.names("protect", calls)
  let absolute = self.names("absolute", calls)
  let omit = self.names("omit", calls)
  let index : Clearance = {
    surface: s,
    gap: @forge.number(m.get_or_default("gap", 0), "land.gap", 0, 10000),
    occupied: Map([]),
    work: 0,
  }
  let trials = self.settle(inputs, calls, index, fixed, omit, policy)
  let mut failure = ""
  let shifts : Map[String, Double] = Map([])
  let skipped : Array[Json] = []
  let candidates : Array[Json] = []
  for priority in [true, false] {
    for input in inputs {
      let { batch, item, .. } = input
      let id = batch + "/" + item.key
      if (fixed.contains(batch) || fixed.contains(id)) != priority ||
        calls[batch].contains("follow") {
        continue
      }
      let actual = trials.replaced.get_or_default(id, input)
      let b = trials.boxes.get_or_default(id, self.boxes[id])
      let p = actual.item.pose.position
      let y = if absolute.contains(batch) { 0.0 } else { s.height(p.x, p.z) }
      let blocker = trials.failures.get(id)
      let reason = blocker.map(o => o.id)
      let intent = self.strategy(batch, id)
      let resolved = trials.boxes.contains(id)
      if resolved {
        let reasons = trials.attempts[id]
        let before = self.grounded(input, absolute.contains(batch))
        let after = self.grounded(actual, absolute.contains(batch))
        review.resolved.push({
          "id": id,
          "step": reasons.length(),
          "blockedBy": reasons[0],
          "from": before.position.to_json(),
          "to": after.position.to_json(),
          "scale": after.scale,
        })
        if review.edit_warning == "" && self.edited.get(id) is Some(edit) {
          review.edit_warning = "land.intent: existing edit " +
            edit +
            " follows alternative " +
            id +
            ", verify in world space"
        }
      }
      let required = priority ||
        self.moves.contains(id) ||
        self.edited.contains(id) ||
        (match intent {
          Some(rule) => rule.required
          None => policy == "error" && reason != Some("omit")
        })
      let manual = calls[batch].contains("slots")
      let status = if resolved {
        "resolved"
      } else if blocker is None {
        "placed"
      } else if required {
        "blocked"
      } else {
        "skipped"
      }
      if inspect &&
        (page is None || (page is Some(q) && q.matches(id, batch, p, status))) {
        let world = {
          ..actual.item.pose,
          position: @forge.vec(p.x, p.y + y, p.z),
        }
        let candidate : Obj = {
          "id": id,
          "asset": input.asset,
          "world": transform_json(world),
          "bounds": b.bounds(),
          "blockedBy": reason.map(Json::string).unwrap_or(Json::null()),
        }
        if trials.attempts.get(id) is Some(reasons) {
          candidate["rejected"] = Json::array(reasons.map(Json::string))
          candidate["original"] = transform_json(
            self.grounded(input, absolute.contains(batch)),
          )
          if resolved {
            candidate["step"] = Json::number(reasons.length().to_double())
          }
        }
        if page is Some(_) {
          if self.moves.get(id) is Some(change) {
            candidate["move"] = change
          }
          candidate["status"] = Json::string(status)
          candidate["onFail"] = if policy == "off" {
            Json::string("off")
          } else if required {
            Json::string("error")
          } else {
            Json::string("skip")
          }
          if page is Some(q) && q.id is Some(_) && blocker is None {
            candidate["pin"] = {
              "id": id,
              "pose": transform_json(actual.item.pose),
            }
          }
          if self.readings.get(id) is Some(values) {
            candidate["bands"] = values
          }
          if self.styles.get(id) is Some(style) {
            candidate["bandDefaults"] = style
          }
          candidate["manual"] = Json::boolean(manual)
          if intent is Some(_) {
            candidate["intent"] = Json::string(
              if self.intents.contains(id) {
                id
              } else {
                batch
              },
            )
          }
          if self.edited.get(id) is Some(edit) {
            candidate["edit"] = Json::string(edit)
          }
          candidate["seed"] = Json::number(input.branch.to_double())
          candidate["ground"] = s.probe(p.x, p.z)
          candidate["absolute"] = Json::boolean(absolute.contains(batch))
          candidate["protected"] = Json::boolean(priority)
          if blocker is Some(by) && by.id != "omit" {
            candidate["blockingBounds"] = by.bounds()
          }
        }
        candidates.push(Json::object(candidate))
      }
      if reason is Some(by) {
        review.note(id, by, required, manual && intent is None && by != "omit")
        if !required && (intent is Some(_) || by == "omit") {
          review.explicit_skips += 1
        }
        if required && failure == "" {
          failure = if !priority &&
            !self.moves.contains(id) &&
            (policy != "error" || intent is Some(_)) &&
            self.edited.get(id) is Some(edit) {
            "stale target " +
            edit +
            " (blocked by " +
            by +
            ", check land PLAN --id " +
            id +
            ")"
          } else {
            "land: " +
            id +
            " conflicts with " +
            by +
            ", check land PLAN --preflight"
          }
        }
        if page is None {
          skipped.push({ "id": id, "blockedBy": by })
        }
      } else {
        if !resolved {
          review.placed += 1
        }
        if capture is Some(send) {
          send(actual)
        }
        shifts[id] = y
      }
    }
  }
  review.stage = "placement"
  if !inspect && !alternatives && failure != "" {
    raise @forge.Invalid(failure)
  }
  if page is Some(q) {
    let left = (q.total - q.offset - candidates.length()).max(0)
    let short : Obj = {
      "total": q.total,
      "offset": q.offset,
      "remaining": left,
      "candidates": candidates,
      "avoid": policy,
      "gap": index.gap,
      "scope": "global sampling before partition and edits",
    }
    if left > 0 {
      short["nextOffset"] = Json::number(
        (q.offset + candidates.length()).to_double(),
      )
    }
    return ([], Json::object(short))
  }
  let kept = []
  for original in inputs {
    let input = trials.replaced.get_or_default(
      original.batch + "/" + original.item.key,
      original,
    )
    let { batch, item, .. } = input
    let leader = match calls[batch].get("follow") {
      Some(String(name)) => name
      _ => batch
    }
    if shifts.get(leader + "/" + item.key) is Some(y) {
      let p = item.pose.position
      let pose = { ..item.pose, position: @forge.vec(p.x, p.y + y, p.z), }
      kept.push({ ..input, item: { ..item, pose, }, })
    }
  }
  let report : Obj = {
    "columns": s.nx,
    "rows": s.nz,
    "cell": [s.dx, s.dz],
    "kept": shifts.length(),
    "skipped": skipped,
    "avoid": policy,
  }
  if !review.resolved.is_empty() {
    report["resolved"] = Json::array(review.resolved)
  }
  if inspect {
    report["candidates"] = Json::array(candidates)
  }
  (kept, Json::object(report))
}

///|
fn Landscape::ground(self : Landscape, zone : Zone) -> (Json, Json) raise {
  let (position, tile) = self.surface.tile(
    zone.frame.position,
    zone.area.width,
    zone.area.depth,
  )
  if self.grass is Some(grass) {
    grass.mark(tile, zone.frame.position)
  }
  let params : Obj = { "tile": tile }
  for name in ["color", "roadColor"] {
    if self.options.get(name) is Some(color) {
      params[name] = color
    }
  }
  let asset : Json = {
    "id": "terrain",
    "source": "forge/terrain@1",
    "params": Json::object(params),
  }
  let call : Json = {
    "id": "terrain",
    "asset": "terrain",
    "slots": [{ "key": zone.id, "position": position.to_json() }],
  }
  (asset, call)
}

///|
fn skipped_reason(report : Json?, root : String) -> String {
  if report is Some(Object(m)) && m.get("skipped") is Some(Array(items)) {
    for item in items {
      if item is Object(row) &&
        row.get("id") == Some(Json::string(root)) &&
        row.get("blockedBy") is Some(String(by)) {
        return " (blocked by " +
          by +
          ", check land PLAN --point X Z or choose another position)"
      }
    }
  }
  ""
}
