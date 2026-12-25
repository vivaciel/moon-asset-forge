///|
/// Query all templates in manifest order, one layout at a time. Keep the
/// validated page and a count, never all node records. IDs remain zone-local.
pub fn Project::locate_world(
  self : Project,
  world : World,
  book : @forge.Catalog,
  request : Json,
  load : (String) -> Json raise,
  labels~ : Json = {},
  roles~ : Json = {},
) -> Json raise {
  let q = obj(
    request, "locate world (use --zone KEY for local filters)", "text id offset limit batch near",
  )
  let near = read_near(q)
  let mut scanned = 0
  // Validate even when no manifest rectangle intersects the search.
  if q.contains("id") {
    ignore(str(q, "id", "locate"))
    if q.contains("text") {
      raise @forge.Invalid("use either id or text")
    }
  }
  if q.contains("batch") {
    ignore(str(q, "batch", "locate"))
  }
  let offset = page_number(q, "offset", 0, 0, 81920000)
  let limit = page_number(q, "limit", 5, 1, 100)
  let names : Map[String, Obj] = Map([])
  let stale = []
  let mut stale_count = 0
  let mut uncertain = false
  let needle = if q.contains("text") {
    str(q, "text", "locate").to_lower()
  } else {
    ""
  }
  for z in world.zones {
    names[z.id] = Map([])
  }
  for path, v in obj(labels, "labels", "") {
    guard v is String(label) && label != "" else {
      raise @forge.Invalid(path + ": expected label string")
    }
    if path.before("/") is Some(key) && names.get(key.to_owned()) is Some(group) {
      group[path] = v
    } else {
      stale_count += 1
      if stale.length() < 5 {
        stale.push(Json::string(path))
      }
      if needle != "" && label.to_lower().contains(needle) {
        uncertain = true
      }
    }
  }
  let page : Array[Json] = []
  let mut total = 0
  let mut zones = 0
  let mut warnings = 0
  let templates : Map[String, (Json, Json)] = Map([])
  let subquery = q.copy()
  for z in world.zones {
    if near is Some(area) && !area.intersects(z) {
      continue
    }
    scanned += 1
    let (raw, data) = match templates.get(z.file) {
      Some(pair) => pair
      None => {
        let raw = load(z.file)
        let pair = (raw, self.expand(raw))
        templates[z.file] = pair
        pair
      }
    }
    let scene = z.build(data, book)
    warnings += scene.warnings.length()
    subquery["offset"] = Json::number(
      (offset - total).max(0).min(20000).to_double(),
    )
    subquery["limit"] = Json::number((limit - page.length()).max(1).to_double())
    let result = self.locate(
      scene,
      raw,
      book,
      Json::object(subquery),
      zone=z,
      labels=Json::object(names[z.id]),
      roles~,
    )
    guard result is Object(r) &&
      r["hits"] is Array(rows) &&
      r["total"] is Number(n, ..) &&
      r["staleCount"] is Number(bad, ..) &&
      r["staleLabels"] is Array(missing) else {
      raise @forge.Invalid("invalid zone report")
    }
    if r.contains("uncertainLabels") {
      uncertain = true
    }
    stale_count += bad.to_int()
    for item in missing {
      if stale.length() < 5 {
        stale.push(item)
      }
    }
    if n > 0 {
      zones += 1
      total += n.to_int()
    }
    for row in rows {
      if page.length() < limit && row is Object(hit) {
        hit["zone"] = Json::string(z.id)
        page.push(row)
      }
    }
  }
  let remaining = (total - offset - page.length()).max(0)
  let status = if total == 0 {
    "none"
  } else if offset >= total {
    "past-end"
  } else if uncertain {
    "stale"
  } else if total == 1 {
    "unique"
  } else {
    "multiple"
  }
  let report : Obj = {
    "zone": Json::null(),
    "zones": world.zones.length(),
    "matchedZones": zones,
    "warningCount": warnings,
    "status": status,
    "total": total,
    "offset": offset,
    "remaining": remaining,
    "staleCount": stale_count,
    "staleLabels": stale,
    "geometry": false,
    "hits": page,
  }
  if near is Some(_) {
    report["near"] = q["near"]
    report["scannedZones"] = Json::number(scanned.to_double())
  }
  if remaining > 0 {
    report["nextOffset"] = Json::number((offset + page.length()).to_double())
  }
  if uncertain {
    report["uncertainLabels"] = true
  }
  if total == 1 && page is [Object(hit)] {
    report["zone"] = hit["zone"]
  }
  if total > 1 {
    report["hint"] = "用 --zone KEY --id ID 限定一件"
    for row in page {
      if row is Object(hit) {
        for
          field in [
            "params", "edit", "childDefaults", "source", "parent", "placement",
          ] {
          hit.remove(field)
        }
      }
    }
  }
  Json::object(report)
}
