///|
fn Occupied::within(self : Occupied, area : Occupied) -> Bool {
  self.left >= area.left - 1.0e-8 &&
  self.right <= area.right + 1.0e-8 &&
  self.back >= area.back - 1.0e-8 &&
  self.front <= area.front + 1.0e-8
}

///|
fn Grid::boundary(self : Grid) -> Occupied {
  {
    id: "boundary",
    left: self.origin.x,
    right: self.origin.x + self.width,
    back: self.origin.z,
    front: self.origin.z + self.depth,
  }
}

///|
/// Optionally reserve selected hits against later samples. For
/// explicit zones require the entire rectangle inside one quarter-turn zone.
pub fn Project::query_space(
  self : Project,
  input : Json,
  request : Json,
  book : @forge.Catalog,
) -> Json raise {
  let q = obj(
    request, "space", "size points rect step limit gap separate beside",
  )
  let beside = q
    .get("beside")
    .map(_ => {
      let id = str(q, "beside", "space")
      guard id.split("/").collect() is [batch, key] && batch != "" && key != "" else {
        raise @forge.Invalid("space.beside: expected BATCH/KEY")
      }
      if ["points", "rect", "step", "limit", "separate"].any(k => q.contains(k)) {
        raise @forge.Invalid("space.beside: combine only with size and gap")
      }
      (id, batch.to_owned(), key.to_owned())
    })
  guard q.get_or_default("separate", false) is (true | false) else {
    raise @forge.Invalid("space.separate: expected boolean")
  }
  let separate = q.get("separate") == Some(true)
  let chosen : Array[Occupied] = []
  let size = match q.get("size") {
    Some(Array([w, d])) =>
      Some(
        (
          @forge.number(w, "width", 0.000001, 200000),
          @forge.number(d, "depth", 0.000001, 200000),
        ),
      )
    None if beside is Some(_) => None
    _ => raise @forge.Invalid("space.size: expected [width,depth]")
  }
  let sample = self.sample_plan(input, book)
  if beside is Some((_, batch, key)) &&
    sample.calls.get(batch) is Some(call) &&
    call.get("follow") is Some(String(leader)) {
    raise @forge.Invalid("space.beside: query leader " + leader + "/" + key)
  }
  let areas : Array[Occupied] = match sample.grid {
    Some(g) => [g.boundary()]
    None => {
      let world = World::new({
        "format": 1,
        "seed": sample.raw["seed"],
        "zones": zone_rows(sample.explicit),
      })
      world.zones.map(z => {
        let a = z.frame.position
        let b = z.frame.apply(@forge.vec(z.area.width, 0, z.area.depth))
        {
          id: z.id,
          left: a.x.min(b.x),
          right: a.x.max(b.x),
          back: a.z.min(b.z),
          front: a.z.max(b.z),
        }
      })
    }
  }
  let review = LandReview::new()
  // Keep the successful alternative before grounding. Its position can
  // differ from both the authored pose and the centre of its family.
  let mut source : RoutedSlot? = None
  let capture : ((RoutedSlot) -> Unit)? = match beside {
    Some((_, batch, key)) if size is None =>
      Some(row => {
        if row.batch == batch && row.item.key == key {
          source = Some(row)
        }
      })
    _ => None
  }
  let (items, minimum) = if sample.land is Some(field) {
    let (kept, _) = field.place(
      sample.items,
      sample.calls,
      alternatives=true,
      review~,
      capture?,
    )
    (
      kept,
      @forge.number(
        field.options.get_or_default("gap", 0),
        "land.gap",
        0,
        10000,
      ),
    )
  } else {
    if capture is Some(record) {
      sample.items.each(record)
    }
    (sample.items, 0.0)
  }
  let gap = @forge.number(
    q.get_or_default("gap", Json::number(minimum)),
    "space.gap",
    minimum,
    10000,
  )
  let boxes = envelopes(items, sample.calls, grid?=sample.grid)
  let reference = beside.map(target => {
    let id = target.0
    guard boxes.get(id) is Some(box) else {
      raise @forge.Invalid("space.beside: no placed leader " + id)
    }
    box
  })
  let (width, depth) = match (size, reference) {
    (Some(dims), _) => dims
    (None, Some(b)) => (b.right - b.left, b.front - b.back)
    _ => raise @forge.Invalid("space: missing size or reference")
  }
  let offset = if source is Some(slot) && reference is Some(b) {
    let p = slot.item.pose.position
    @forge.vec(p.x - (b.left + b.right) / 2, p.y, p.z - (b.back + b.front) / 2)
  } else {
    @forge.vec(0, 0, 0)
  }
  let absolute = if source is Some(slot) && sample.land is Some(field) {
    field.names("absolute", sample.calls).contains(slot.batch)
  } else {
    false
  }
  let index = if sample.land is Some(field) {
    let table : Clearance = {
      surface: field.surface,
      gap,
      occupied: Map([]),
      work: 0,
    }
    for _, b in boxes {
      let s = field.surface
      table.work += (s.column(b.right) - s.column(b.left) + 1) *
        (s.row(b.front) - s.row(b.back) + 1)
      if table.work > 32000000 {
        raise @forge.Invalid("space: reservation budget exceeded")
      }
      table.reserve_box(b)
    }
    Some(table)
  } else {
    None
  }
  let hits : Array[Json] = []
  let mut tested = 0
  let mut free = 0
  let mut work = 0
  fn test_point(
    x : Double,
    z : Double,
    search : Bool,
    direction : String?,
  ) -> Unit raise {
    tested += 1
    let box : Occupied = {
      id: "query",
      left: x - width / 2,
      right: x + width / 2,
      back: z - depth / 2,
      front: z + depth / 2,
    }
    if separate && chosen.any(prev => box.overlaps(prev, gap)) {
      return
    }
    work += areas.length()
    if work > 32000000 {
      raise @forge.Invalid("space: work budget exceeded, narrow search")
    }
    let region = areas.iter().find_first(area => box.within(area))
    let mut obstacle = None
    if region is Some(_) {
      if index is Some(table) {
        obstacle = table.conflict(box, reserve=false)
      } else {
        for _, other in boxes {
          work += 1
          if work > 32000000 {
            raise @forge.Invalid("space: work budget exceeded, narrow search")
          }
          if box.overlaps(other, gap) {
            obstacle = Some(other)
            break
          }
        }
      }
    }
    let fits = region is Some(_) && obstacle is None
    if fits {
      free += 1
      if separate {
        chosen.push(box)
      }
    } else if search {
      return
    }
    let row : Obj = { "fits": fits, "point": [x, z], "bounds": box.bounds() }
    let anchor = @forge.vec(x, 0, z).plus(offset)
    if direction is Some(axis) {
      row["direction"] = Json::string(axis)
    }
    if fits {
      row["slotPosition"] = anchor.to_json()
    }
    if region is None {
      row["blockedBy"] = "boundary"
      if areas.length() == 1 {
        row["blockingBounds"] = areas[0].bounds()
      }
    } else if obstacle is Some(by) {
      row["blockedBy"] = Json::string(by.id)
      row["blockingBounds"] = by.bounds()
    }
    if index is Some(table) &&
      anchor.x >= table.surface.origin.x &&
      anchor.z >= table.surface.origin.z &&
      anchor.x <= table.surface.origin.x + table.surface.width &&
      anchor.z <= table.surface.origin.z + table.surface.depth {
      let y = table.surface.height(anchor.x, anchor.z)
      row["height"] = Json::number(y)
      let world_y = if absolute { anchor.y } else { anchor.y + y }
      row["position"] = [anchor.x, world_y, anchor.z]
    } else {
      row["height"] = Json::null()
      if direction is Some(_) {
        row["position"] = if absolute || index is None {
          anchor.to_json()
        } else {
          [anchor.x, Json::null(), anchor.z]
        }
      }
    }
    if sample.grid is None && region is Some(area) {
      row["zone"] = Json::string(area.id)
    }
    hits.push(Json::object(row))
  }
  fn coord(n : Json) -> Double raise {
    @forge.number(n, "space coordinate", -1.0e12, 1.0e12)
  }
  let mut count = 0
  if reference is Some(b) {
    count = 4
    let x = (b.left + b.right) / 2
    let z = (b.back + b.front) / 2
    test_point(b.left - gap - width / 2, z, false, Some("-X"))
    test_point(b.right + gap + width / 2, z, false, Some("+X"))
    test_point(x, b.back - gap - depth / 2, false, Some("-Z"))
    test_point(x, b.front + gap + depth / 2, false, Some("+Z"))
  } else if q.contains("points") {
    let points = arr(q, "points", "space")
    guard !points.is_empty() &&
      points.length() <= 64 &&
      !q.contains("rect") &&
      !q.contains("step") &&
      !q.contains("limit") &&
      !q.contains("separate") else {
      raise @forge.Invalid(
        "space: use 1..64 points or rect with step, limit and optional separate",
      )
    }
    count = points.length()
    for p in points {
      guard p is Array([x, z]) else {
        raise @forge.Invalid("space.points: expected [x,z]")
      }
      test_point(coord(x), coord(z), false, None)
    }
  } else {
    guard q.get("rect") is Some(Array([x0, z0, x1, z1])) else {
      raise @forge.Invalid("space.rect: expected [minX,minZ,maxX,maxZ]")
    }
    let x = coord(x0)
    let z = coord(z0)
    let w = coord(x1) - x
    let d = coord(z1) - z
    if w <= 0 || d <= 0 {
      raise @forge.Invalid("space.rect: expected increasing coordinates")
    }
    let step = @forge.number(value(q, "step"), "space.step", 0.000001, 200000)
    let limit = page_number(q, "limit", 5, 1, 32)
    fn samples(span : Double, size : Double) -> Int32 {
      ((span - size + 1.0e-8) / step).floor().max(-1.0).min(65536.0).to_int() +
      1
    }
    let columns = samples(w, width)
    let rows = samples(d, depth)
    if columns.to_double() * rows.to_double() > 65536.0 {
      raise @forge.Invalid(
        "space: over 65536 samples, increase step or narrow rect",
      )
    }
    count = columns * rows
    for i in 0..<count {
      test_point(
        x + width / 2 + (i % columns).to_double() * step,
        z + depth / 2 + (i / columns).to_double() * step,
        true,
        None,
      )
      if hits.length() >= limit {
        break
      }
    }
  }
  let result : Obj = {
    "tested": tested,
    "samples": count,
    "freeTested": free,
    "gap": gap,
    "results": hits,
    "scope": if separate {
      Json::string("greedy disjoint XZ, not maximum")
    } else {
      Json::string("independent XZ alternatives")
    },
    "unchecked": ["partition replay", "edits", "mesh"],
    "next": "world-plan PLAN NEW",
  }
  if reference is Some(b) {
    result["beside"] = Json::string(b.id)
    result["referenceBounds"] = b.bounds()
    result["size"] = [width, depth]
    if source is Some(slot) {
      result["positionKind"] = "anchor"
      result["referencePose"] = transform_json(slot.item.pose)
      result["absolute"] = Json::boolean(absolute)
    } else {
      result["positionKind"] = "center"
    }
  }
  if review.blocked > 0 {
    result["blocked"] = Json::number(review.blocked.to_double())
    result["warning"] = "Unresolved placements excluded. Alternatives only, original plan blocked."
    result["next"] = "land PLAN --preflight"
  }
  Json::object(result)
}
