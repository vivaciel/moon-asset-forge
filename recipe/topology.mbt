///|
/// Snapshot only. Reuse checked world rectangles and the actual routed
/// surface. A corner alone does not count as a neighbouring edge.
priv struct ZoneRect {
  id : String
  lo : @forge.Vec
  hi : @forge.Vec
  neighbors : Array[String]
}

///|
fn shared_edge(x : Double, z : Double) -> Bool {
  x.min(z) >= -1.0e-8 && x.max(z) > 1.0e-8
}

///|
fn snapshot_index(
  sample : PlanSample,
  boxes : Array[ZoneRect],
  routes : Array[Json],
  contacts : Map[String, Array[String]]?,
) -> Json raise {
  let zones : Obj = Map([])
  for box in boxes {
    zones[box.id] = {
      "rect": [box.lo.x, box.lo.z, box.hi.x, box.hi.z],
      "neighbors": box.neighbors,
    }
  }
  let roads : Obj = Map([])
  for route in routes {
    let row = obj(route, "road", "")
    let id = str(row, "id", "road")
    let points = arr(row, "points", "road")
    guard row["pavedXZ"] is Array([Number(w, ..), Number(d, ..)]) &&
      !points.is_empty() else {
      raise @forge.Invalid("missing paved extent for " + id)
    }
    guard points[0] is Array([Number(x0, ..), Number(z0, ..)]) else {
      raise @forge.Invalid("missing road start for " + id)
    }
    let mut left = x0
    let mut top = z0
    let mut right = x0
    let mut bottom = z0
    for point in points {
      guard point is Array([Number(x, ..), Number(z, ..)]) else {
        raise @forge.Invalid("invalid resolved point on " + id)
      }
      left = left.min(x - w / 2)
      top = top.min(z - d / 2)
      right = right.max(x + w / 2)
      bottom = bottom.max(z + d / 2)
    }
    // Conservative corridor candidates. Do not infer navigability.
    let affected = boxes
      .filter(b => {
        shared_edge(
          right.min(b.hi.x) - left.max(b.lo.x),
          bottom.min(b.hi.z) - top.max(b.lo.z),
        )
      })
      .map(b => b.id)
    roads[id] = {
      "ends": [points[0], points[points.length() - 1]],
      "points": points.length(),
      "rect": [left, top, right, bottom],
      "pavedXZ": row["pavedXZ"],
      "zones": affected,
      "contacts": match contacts {
        Some(graph) => Json::array(graph[id].map(Json::string))
        None => Json::null()
      },
    }
  }
  {
    "format": 1,
    "zones": zones,
    "roads": roads,
    "batches": batch_links(sample),
  }
}

///|
fn sorted_links(keys : Map[String, Bool]) -> Array[String] {
  let names = keys.keys().collect()
  names.sort_by((a, b) => a.to_array().lexical_compare(b.to_array()))
  names
}

///|
/// Walk definitions, not just instances. Even an unused mix option or a
/// currently empty rule can change the next plan.
fn batch_links(sample : PlanSample) -> Json raise {
  let defs = Map([])
  for v in arr(sample.raw, "assets", "plan") {
    let def = obj(v, "asset", "")
    defs[str(def, "id", "asset")] = def
  }
  let bands = match sample.land {
    Some(field) => params(field.options, "bands", "land")
    None => Map([])
  }
  let batches : Obj = Map([])
  let links : Map[String, Array[String]] = Map([])
  for id, call in sample.calls {
    let linked = Map([])
    if bands.get(id) is Some(Array(filters)) {
      for filter in filters {
        if filter is Object(f) && f.get("road") is Some(String(road)) {
          linked[road] = true
        }
      }
    }
    if sample.downstream is Some(by_batch) && by_batch.get(id) is Some(key) {
      linked[key] = true
    }
    if call.get("follow") is Some(String(parent)) &&
      links.get(parent) is Some(inherited) {
      for road in inherited {
        linked[road] = true
      }
    }
    links[id] = sorted_links(linked)
    let assets = Map([])
    let rules = Map([])
    fn visit(row : Obj) -> Unit raise {
      if row.get("rule") is Some(String(rule)) {
        rules[rule] = true
      }
      let options = match row.get("mix") {
        Some(Array(choices)) => choices
        _ => [Json::object(row)]
      }
      for choice in options {
        let asset = str(obj(choice, id, ""), "asset", id)
        if !assets.contains(asset) {
          assets[asset] = true
          if defs.get(asset) is Some(def) &&
            def.get("children") is Some(Array(children)) {
            for child in children {
              visit(obj(child, asset, ""))
            }
          }
        }
      }
    }
    visit(call)
    batches[id] = {
      "rule": value(call, "rule"),
      "rules": sorted_links(rules),
      "assets": sorted_links(assets),
      "follow": value(call, "follow"),
      "roads": links[id],
    }
  }
  Json::object(batches)
}
