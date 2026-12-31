///|
/// Accents are virtual siblings. They use normal source/params and mount
/// rows, so authored parts, sockets and seeds remain untouched.
fn accent_switch(m : Obj, id : String, fallback : Bool) -> Bool raise {
  match m.get("accents") {
    None => fallback
    Some(True) => true
    Some(False) => false
    _ => raise @forge.Invalid(id + ".accents 请用 true 或 false")
  }
}

///|
fn accent_names(owner : String, edge : Bool) -> Array[String] {
  if edge {
    [owner + "·收边"]
  } else {
    [owner + "·起接头", owner + "·末接头"]
  }
}

///|
/// Read the endpoint from the already lowered section. This includes both
/// width stations and the corner radius needed to clear a square section.
fn accent_collar(
  shape : Obj,
  first : Bool,
  color : Json,
  light : Json,
) -> Obj? raise {
  let (name, scale) = if shape.get("stations") is Some(Array(levels)) &&
    !levels.is_empty() {
    let row = obj(
      levels[if first { 0 } else { levels.length() - 1 }],
      "stations",
      "",
    )
    (
      str(row, "profile", "stations"),
      @forge.number(row.get_or_default("scale", 1), "scale", 0, 1),
    )
  } else {
    ("main", 1.0)
  }
  let section = arr(params(shape, "profiles", "sweep"), name, "profiles")
  let mut r = 0.0
  let mut x_span = 0.0
  let mut y_span = 0.0
  for point in section {
    guard point is Array([Number(x, ..), Number(y, ..)]) else { return None }
    x_span = x_span.max(x.abs())
    y_span = y_span.max(y.abs())
    r = r.max((x * x + y * y).sqrt())
  }
  // A ribbon has no natural round fitting. Leave it to its author.
  guard x_span.max(y_span) <= 2 * x_span.min(y_span) else { return None }
  let radius = r * scale * 1.32
  guard radius >= 0.001 && radius <= 60 else { return None }
  let mut height = radius * 1.55
  if shape.get("path") is Some(Array([a, b])) {
    let d = @forge.vector(b, "path[1]", -10000, 10000).plus(
      @forge.vector(a, "path[0]", -10000, 10000).times(-1),
    )
    height = height.min(0.4 * (d.x * d.x + d.y * d.y + d.z * d.z).sqrt())
  }
  guard height >= 0.001 else { return None }
  Some({
    "radius": radius,
    "height": height,
    "sides": 16,
    "profile": [
      [0, 0.87, 0.1],
      [0.09, 1, 0.85],
      [0.29, 1, 0.55],
      [0.35, 0.9, 0],
      [0.86, 0.9, 0.2],
      [1, 0.82, 0.65],
    ],
    "color": color,
    "accent": light,
  })
}

///|
/// Use the sampled outline, including smoothed corners. The trim's own
/// path frame gives its bottom-centred anchor relative to the cap drawing.
/// No world positions or meshes are baked into the detail layer.
fn accent_edge(
  book : @forge.Catalog,
  id : String,
  guide : Obj,
  light : Json,
) -> (Obj, Json)? raise {
  let path = arr(guide, "path", id)
  let mut lo = @forge.vec(1000, 1000, 0)
  let mut hi = @forge.vec(-1000, -1000, 0)
  for p in path {
    guard p is Array([Number(x, ..), Number(y, ..)]) else { return None }
    lo = @forge.vec(lo.x.min(x), lo.y.min(y), 0)
    hi = @forge.vec(hi.x.max(x), hi.y.max(y), 0)
  }
  let width = (hi.x - lo.x).min(hi.y - lo.y) * 0.025
  for ratio in [1.0, 0.5, 0.25] {
    let w = width * ratio
    guard w >= 0.0015 else { return None }
    let p = guide.copy()
    p["width"] = Json::number(w)
    p["depth"] = Json::number(w * 0.7)
    p["color"] = light
    sweep_drawing(p)
    let trim = @forge.Runtime::new(book).run(id, "forge/sweep@1", p, 0) catch {
      @forge.Invalid(reason) if reason.contains("sweep folds") => continue
      err => raise err
    }
    let start = @forge.vector(arr(p, "path", id)[0], id, -10000, 10000)
    let offset = start.plus(trim.frame(0).position.times(-1))
    return Some((p, offset.to_json()))
  }
  None
}

///|
fn sketch_accents(
  raw : Obj,
  parts : Obj,
  guides : Map[String, Obj],
  assets : Array[Json],
  rows : Array[Json],
  draft : Bool,
) -> Unit raise {
  let enabled = accent_switch(raw, "sketch", false) && !draft
  let hidden : Map[String, Bool] = Map([])
  let book = if enabled { @library.catalog() } else { Map([]) }
  let n = assets.length()
  for i in 0..<n {
    guard assets[i] is Object(def) && def.get("source") == Some("forge/sweep@1") else {
      continue
    }
    let owner = identifier(def, "sweep")
    let part = params(parts, owner, "parts")
    guard !part.contains("mount") && guides.get(owner) is Some(guide) else {
      continue
    }
    let input = merge(params(part, "params", owner), part)
    let shape = params(def, "params", owner)
    let edge = input.contains("outline") &&
      !input.contains("path") &&
      !input.contains("stations")
    if !edge {
      guard input.get("path") is Some(Array(_)) &&
        (input.contains("width") || input.contains("diameter")) &&
        !input.contains("offset") &&
        !input.contains("stations") &&
        !input.contains("outline") &&
        shape.get("path") is Some(Array(path)) &&
        path.length() >= 2 &&
        path[0] != path[path.length() - 1] else {
        continue
      }
    }
    let names = accent_names(owner, edge)
    if !enabled || !accent_switch(part, owner, true) {
      for id in names {
        if !parts.contains(id) {
          hidden[id] = true
        }
      }
      continue
    }
    let tint : Obj = Map([])
    if shape.get("color") is Some(color) {
      tint["color"] = color
    }
    let base = @forge.color(book["forge/sweep@1"].resolve(tint, owner), "color")
    let light = base.times(0.62).plus(@forge.vec(94, 90, 83)).to_json()
    for k, id in names {
      // A normal, hand-authored part with this name always wins.
      if parts.contains(id) || id.length() > 256 {
        continue
      }
      let call : Obj = {
        "id": id,
        "asset": id,
        "mount": owner,
        "orient": "path",
      }
      let (source, spec) = if edge {
        guard accent_edge(book, id, guide, light) is Some((p, offset)) else {
          continue
        }
        call["at"] = 1
        call["offset"] = offset
        ("forge/sweep@1", p)
      } else {
        let first = k == 0
        guard accent_collar(shape, first, base.times(0.65).to_json(), light)
          is Some(p) else {
          continue
        }
        let sign = if first { 1.0 } else { -1.0 }
        call["at"] = if first { 0 } else { 1 }
        call["pitch"] = Json::number(90 * sign)
        call["offset"] = [0, 0, sign * @forge.num(p, "height") * 0.06]
        ("forge/lathe@1.0.0", p)
      }
      assets.push({ "id": id, "source": source, "params": Json::object(spec) })
      rows.push(Json::object(call))
    }
  }
  // Only hide edits owned by disabled generated parts, on this deep copy.
  // An unrelated stale edit must still fail normal validation.
  guard !hidden.is_empty() else { return }
  fn hide_edits(doc : Obj, repeated : Bool) -> Unit {
    guard doc.get("edits") is Some(Array(edits)) else { return }
    doc["edits"] = Json::array(
      edits.filter(row => {
        guard row is Object(m) && m.get("id") is Some(String(id)) else {
          return true
        }
        let key = if repeated {
          id.split("/").drop(2).collect().join("/")
        } else {
          id
        }
        if hidden.contains(key) {
          return m.get("asset") != Some(Json::string(key))
        }
        !(key.rev_before("/") is Some(parent) &&
        hidden.contains(parent.to_owned()) &&
        parent.has_suffix("·收边") &&
        (key.has_suffix("/face") || key.has_suffix("/rim")) &&
        m.get("asset") == Some("forge/sweep-band@1"))
      }),
    )
  }
  hide_edits(raw, raw.contains("repeat"))
  if raw.get("repeat") is Some(batches) {
    for batch in repeat_rows(batches) {
      if batch is Object(row) {
        hide_edits(row, false)
      }
    }
  }
}
