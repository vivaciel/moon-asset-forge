///|
/// 材质表可跨分区共用。只报告本包没用到的路径，不删原表，也不影响旧配方。
fn finish_report(
  pack : Json,
  style : Json,
  report : @core.Params,
  views : Json?,
) -> Unit {
  let empty : @core.Params = Map([])
  fn fields(doc : Json, key : String) -> @core.Params {
    if doc is Object(obj) && obj.get(key) is Some(Object(entries)) {
      entries
    } else {
      empty
    }
  }
  let bindings = fields(style, "paths")
  let doc = views.unwrap_or(Json::object(empty))
  let wear = Json::object(fields(doc, "weathering"))
  let pins = fields(doc, "finishPaths")
  let overrides = fields(wear, "paths")
  let need_paths = !pins.is_empty() || !overrides.is_empty()
  let need_slots = !fields(doc, "finishes").is_empty() ||
    !fields(wear, "slots").is_empty()
  if bindings.is_empty() && !need_paths && !need_slots {
    return
  }
  guard pack is Object(manifest) &&
    manifest.get("instances") is Some(Array(rows)) else {
    return
  }
  let region = if manifest.get("zone") is Some(Object(zone)) &&
    zone.get("id") is Some(String(name)) {
    name + "/"
  } else {
    ""
  }
  let keys : Map[String, Bool] = Map([])
  let shapes : Map[String, Bool] = Map([])
  let slots : Map[String, Bool] = Map([])
  for row in rows {
    guard row is Object(item) && item.get("id") is Some(String(key)) else {
      continue
    }
    if bindings.contains(key) {
      keys[key] = true
    }
    if item.contains("mesh") && item.get("material") is Some(String(name)) {
      if need_paths {
        let path = region + key
        if pins.contains(path) || overrides.contains(path) {
          shapes[path] = true
        }
      }
      if need_slots {
        slots[name] = true
      }
    }
  }
  let warning = match report.get("warnings") {
    Some(Array(items)) => items.copy()
    _ => []
  }
  fn check(
    label : String,
    names : @core.Params,
    used : Map[String, Bool],
  ) -> Unit {
    let missing = []
    let mut count = 0
    for k, _ in names {
      if !used.contains(k) {
        count += 1
        if missing.length() < 3 {
          missing.push(k)
        }
      }
    }
    if count > 0 {
      warning.push(
        Json::string(
          label +
          " 有 " +
          count.to_string() +
          " 条未匹配本包，已跳过 " +
          missing.join("、"),
        ),
      )
    }
  }
  check("style.paths", bindings, keys)
  check("finishes", fields(doc, "finishes"), slots)
  check("finishPaths", pins, shapes)
  check("weathering.slots", fields(wear, "slots"), slots)
  check("weathering.paths", overrides, shapes)
  report["warnings"] = Json::array(warning)
}
