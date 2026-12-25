///|
/// Capture the world transform from the same dispatch the plan later checks
/// by replaying the entire zone. No trust in on-disk cached slot tables.
priv struct SlotState {
  pose : @forge.Transform
  seed : Int32
  asset : String
  zone : String
  follow : String?
}

///|
priv struct PlacementIndex {
  rows : Map[String, SlotState]
  blocked : Map[String, String]
  leaders : Map[String, String]
  sources : Obj
  followers : Int32
  tiles : Int32
}

///|
fn Project::placement_index(
  self : Project,
  input : Json,
  book : @forge.Catalog,
) -> PlacementIndex raise {
  let rows = Map([])
  let raw = obj(input, "plan", "")
  let sources : Obj = Map([])
  let mut followers = 0
  let mut tiles = 0
  for item in arr(raw, "assets", "plan") {
    let m = obj(item, "asset", "")
    sources[identifier(m, "asset")] = [value(m, "source"), value(m, "ref")]
  }
  let plan = self.plan_with_capture(input, book, observe=(
    id,
    slot,
    zone,
    follow,
  ) => {
    if raw.contains("land") && slot.batch == "terrain" {
      tiles += 1
      return
    }
    if rows.contains(id) {
      raise @forge.Invalid("duplicate slot " + id)
    }
    let state : SlotState = {
      pose: slot.item.pose,
      asset: slot.asset,
      seed: slot.branch,
      zone,
      follow,
    }
    rows[id] = state
    if follow is Some(_) {
      followers += 1
    }
  })
  let blocked = Map([])
  let leaders = Map([])
  if plan.land is Some(Object(report)) &&
    report.get("skipped") is Some(Array(items)) {
    for item in items {
      let row = obj(item, "skipped", "")
      blocked[str(row, "id", "skipped")] = str(row, "blockedBy", "skipped")
    }
    // Only infer a follower's reason if the batch actually exists on
    // this side. A removed layer did not necessarily fail clearance.
    for item in arr(raw, "scene", "plan") {
      if item is Object(call) && call.get("follow") is Some(String(leader)) {
        leaders[identifier(call, "scene")] = leader
      }
    }
  }
  { rows, blocked, leaders, sources, followers, tiles, }
}

///|
fn reason_summary(counts : Map[String, Int32]) -> Json {
  let examples : Obj = Map([])
  for name, n in counts {
    if examples.length() >= 3 {
      break
    }
    examples[name] = Json::number(n.to_double())
  }
  {
    "counts": Json::object(examples),
    "otherReasons": counts.length() - examples.length(),
  }
}

///|
/// Compare actual placement outcomes, not edits, child definitions or looks.
pub fn Project::diff_plans(
  self : Project,
  before : Json,
  after : Json,
  book : @forge.Catalog,
) -> Json raise {
  let a = self.placement_index(before, book)
  let b = self.placement_index(after, book)
  let result : Obj = {
    "scope": "world roots including followers",
    "before": a.rows.length(),
    "after": b.rows.length(),
    "followers": [a.followers, b.followers],
    "terrainExcluded": [a.tiles, b.tiles],
    "unchecked": [
      "children", "parameters", "geometry", "materials", "visibility",
    ],
  }
  let counts : Map[String, Int32] = Map([])
  let sample : Map[String, Array[String]] = Map([])
  fn note(kind : String, id : String) -> Unit {
    counts[kind] = counts.get_or_default(kind, 0) + 1
    let page = sample.get_or_default(kind, [])
    if page.length() < 2 {
      page.push(id)
    }
    sample[kind] = page
  }
  let entered = Map([])
  let left = Map([])
  fn explain(
    index : PlacementIndex,
    tab : Map[String, Int32],
    id : String,
  ) -> Unit {
    let root = if id.split("/").collect() is [batch, key] &&
      index.leaders.get(batch.to_owned()) is Some(name) {
      name + "/" + key.to_owned()
    } else {
      id
    }
    let by = index.blocked.get_or_default(root, "unknown")
    tab[by] = tab.get_or_default(by, 0) + 1
  }
  let mut same = 0
  let mut changed = 0
  for id, old in a.rows {
    guard b.rows.get(id) is Some(next) else {
      note("removed", id)
      explain(b, left, id)
      continue
    }
    let mut different = false
    if !same_pose(old.pose, next.pose) {
      note("moved", id)
      different = true
    }
    if old.asset != next.asset ||
      a.sources.get(old.asset) != b.sources.get(next.asset) {
      note("assetChanged", id)
      different = true
    }
    if old.seed != next.seed {
      note("seedChanged", id)
      different = true
    }
    if old.follow != next.follow {
      note("layerChanged", id)
      different = true
    }
    if different {
      changed += 1
    } else if old.zone != next.zone {
      note("zoneOnly", id)
    } else {
      same += 1
    }
  }
  for id, _ in b.rows {
    if !a.rows.contains(id) {
      note("added", id)
      explain(a, entered, id)
    }
  }
  for
    kind in [
      "added", "removed", "moved", "assetChanged", "seedChanged", "layerChanged",
      "zoneOnly",
    ] {
    result[kind] = Json::number(counts.get_or_default(kind, 0).to_double())
  }
  result["changed"] = Json::number(changed.to_double())
  result["samePlacement"] = Json::number(same.to_double())
  let examples : Obj = Map([])
  for k, ids in sample {
    examples[k] = Json::array(ids.map(Json::string))
  }
  result["examples"] = Json::object(examples)
  if !entered.is_empty() {
    result["addedReasons"] = reason_summary(entered)
  }
  if !left.is_empty() {
    result["removedReasons"] = reason_summary(left)
  }
  Json::object(result)
}
