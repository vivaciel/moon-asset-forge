///|
priv struct LandPage {
  id : String?
  batch : String?
  near : Near?
  skipped : Bool
  status : String?
  offset : Int32
  limit : Int32
  mut total : Int32
}

///|
fn LandPage::matches(
  self : LandPage,
  id : String,
  batch : String,
  p : @forge.Vec,
  status : String,
) -> Bool {
  if (self.id is Some(key) && key != id) ||
    (self.batch is Some(name) && name != batch) ||
    (self.status is Some(filter) && filter != status) ||
    (self.skipped && status != "blocked" && status != "skipped") ||
    (self.near is Some(area) && !area.contains(p.x, p.z)) {
    return false
  }
  let index = self.total
  self.total += 1
  index >= self.offset && index < self.offset + self.limit
}

///|
fn Occupied::bounds(self : Occupied) -> Json {
  [self.left, self.back, self.right, self.front]
}

///|
/// Evaluate global routing and reservations, but build JSON only for the
/// requested page. Only a grass probe replays edits on nearby families.
pub fn Project::query_land(
  self : Project,
  input : Json,
  request : Json,
  book : @forge.Catalog,
) -> Json raise {
  let q = obj(
    request, "land query", "road point id batch near skipped status offset limit",
  )
  let sample = self.sample_plan(input, book)
  guard sample.land is Some(field) else {
    raise @forge.Invalid("expected land in source plan")
  }
  if q.contains("road") {
    guard q.length() == 1 else {
      raise @forge.Invalid("land: use --road ID alone")
    }
    let result = obj(field.surface.road(str(q, "road", "land")), "road", "")
    result["gap"] = Json::number(
      @forge.number(
        field.options.get_or_default("gap", 0),
        "land.gap",
        0,
        10000,
      ),
    )
    return Json::object(result)
  }
  if q.contains("point") {
    guard q.length() == 1 && q["point"] is Array([x, z]) else {
      raise @forge.Invalid("land: use --point X Z alone")
    }
    let px = @forge.number(x, "x", -1.0e12, 1.0e12)
    let pz = @forge.number(z, "z", -1.0e12, 1.0e12)
    let result = field.surface.probe(px, pz)
    if field.grass is Some(cover) && result is Object(row) {
      let cell = field.surface.row(pz) * field.surface.nx +
        field.surface.column(px)
      let mut allowed = cover.cells[cell]
      if allowed && !sample.items.is_empty() {
        let (kept, _) = field.place(
          sample.items,
          sample.calls,
          alternatives=true,
        )
        // Probe only nearby families. Do not generate grass, require zone
        // cuts or populate a map-wide contact index for a single point.
        let hits = Map([])
        for id, b in envelopes(kept, sample.calls) {
          if px >= b.left - 1.0e-8 &&
            px <= b.right + 1.0e-8 &&
            pz >= b.back - 1.0e-8 &&
            pz <= b.front + 1.0e-8 {
            hits[id] = 0
          }
        }
        self.grass_contacts(sample, kept, hits, book, probe=cell)
        allowed = cover.clearance(px, pz, cover.radius, probe=true) > 0
      }
      row["grass"] = Json::boolean(allowed)
    }
    return result
  }
  let id = q.get("id").map(_ => str(q, "id", "land"))
  let batch = q.get("batch").map(_ => str(q, "batch", "land"))
  if id is Some(key) {
    guard key.split("/").collect() is [a, b] && a != "" && b != "" else {
      raise @forge.Invalid("land --id expects BATCH/KEY")
    }
    if sample.calls.get(a.to_owned()) is Some(m) &&
      m.get("follow") is Some(String(leader)) {
      raise @forge.Invalid("land: query leader " + leader + "/" + b.to_owned())
    }
  }
  if batch is Some(name) {
    guard sample.calls.get(name) is Some(m) && !m.contains("follow") else {
      raise @forge.Invalid("land: expected a leader batch, got " + name)
    }
  }
  guard q.get_or_default("skipped", false) is (true | false) else {
    raise @forge.Invalid("land.skipped: expected boolean")
  }
  let status = q.get("status").map(_ => str(q, "status", "land"))
  if status is Some(v) &&
    v != "placed" &&
    v != "resolved" &&
    v != "blocked" &&
    v != "skipped" {
    raise @forge.Invalid(
      "land.status: use placed, resolved, blocked or skipped",
    )
  }
  let page : LandPage = {
    status,
    id,
    batch,
    near: read_near(q),
    skipped: q.get("skipped") == Some(true),
    offset: page_number(q, "offset", 0, 0, 200000),
    limit: page_number(q, "limit", 5, 1, 100),
    total: 0,
  }
  let (_, report) = field.place(sample.items, sample.calls, inspect=true, page~)
  report
}
