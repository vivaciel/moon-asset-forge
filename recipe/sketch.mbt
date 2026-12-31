///|
/// Lower drawing shortcuts only while resolving a part. The original
/// sketch keeps its authored points and widths.
pub fn shape_params(source : String, input : Json) -> Json raise {
  let p = obj(copy_example(input), "--params", "")
  match source {
    "forge/sweep@1" => {
      if p.get("arc") is Some(arc) {
        if p.contains("bend") {
          raise @forge.Invalid(
            "arc 已经是圆弧，bend 请与折线 path 一起用",
          )
        }
        guard arc is Array([r, start, end]) &&
          !p.contains("path") &&
          !p.contains("outline") else {
          raise @forge.Invalid(
            "arc 用 [半径,起始度数,结束度数]，与 path、outline 选一种",
          )
        }
        let radius = @forge.number(r, "arc.radius", 0.000001, 10000)
        let a = @forge.number(start, "arc.start", -360, 360)
        let b = @forge.number(end, "arc.end", -360, 360)
        let span = b - a
        guard span != 0 && span.abs() <= 360 else {
          raise @forge.Invalid(
            "arc 请沿一个方向画至多一圈，整圈可写 0 到 360",
          )
        }
        let count = (span.abs() / 10).ceil().to_int()
        let path : Array[Json] = Array::makei(count + 1, i => {
          let angle = (a + span * i.to_double() / count.to_double()) *
            0.017453292519943295
          [radius * @math.cos(angle), radius * @math.sin(angle)]
        })
        if span.abs() == 360 {
          path[count] = path[0]
        }
        if !p.contains("steps") && p.get("smooth") != Some(true) {
          p["steps"] = 1
        }
        p.remove("arc")
        p["path"] = Json::array(path)
      }
      sweep_drawing(p)
      if p.get("range") is Some(span) {
        p.remove("range")
        p["path"] = @library.sweep_segment(p, span)
        p["steps"] = 1
        p.remove("bezier")
      }
    }
    "forge/rounded-box@1" => {
      if p.get("size") is Some(size) {
        guard size is Array([x, y, z]) &&
          !["width", "height", "depth"].any(k => p.contains(k)) else {
          raise @forge.Invalid(
            "size 需要 [宽,高,深]，请勿与分项尺寸重复",
          )
        }
        p.remove("size")
        p["width"] = x
        p["height"] = y
        p["depth"] = z
      }
      if p.get("bevel") == Some(true) {
        let edges = ["width", "height", "depth"].map(k => {
          guard p.get(k) is Some(edge) else {
            raise @forge.Invalid(
              "bevel:true 请同时给 size 或完整长宽高",
            )
          }
          @forge.number(edge, k, 0.001, 100)
        })
        p["bevel"] = Json::number(
          (edges[0].min(edges[1]).min(edges[2]) * 0.2).min(10),
        )
      }
    }
    "forge/lathe@1.0.0" =>
      if p.get("profile") == Some("sphere") {
        // Keep the lathe's nonzero end rings. Explicit height makes an
        // ellipsoid, otherwise a radius edit updates both dimensions.
        let radius = @forge.number(value(p, "radius"), "radius", 0.001, 100)
        if !p.contains("height") {
          p["height"] = Json::number(2 * radius)
        }
        p["profile"] = Json::array(
          Array::makei(17, i => {
            let angle = i.to_double() * 3.141592653589793 / 16
            let y = if i == 0 {
              0.0
            } else if i == 16 {
              1.0
            } else {
              (1 - @math.cos(angle)) / 2
            }
            [y, @math.sin(angle).max(0.001), 0]
          }),
        )
      } else if p.get("profile") is Some(Array(rows)) {
        p["profile"] = Json::array(
          rows.map(row => {
            match row {
              Array([h, r]) => [h, r, 0]
              _ => row
            }
          }),
        )
      }
    _ => ()
  }
  Json::object(p)
}

///|
fn drawing_fields(source : String, fields : Obj) -> Bool {
  match source {
    "forge/sweep@1" =>
      [
        "outline", "width", "diameter", "bend", "smooth", "depth", "arc", "range",
      ].any(k => fields.contains(k)) ||
      fields.get("path") is Some(Array([Array([_, _]), ..]))
    "forge/rounded-box@1" =>
      fields.contains("size") || fields.get("bevel") == Some(true)
    "forge/lathe@1.0.0" =>
      fields.get("profile") == Some("sphere") ||
      (
        fields.get("profile") is Some(Array(rows)) &&
        rows.any(row => row is Array([_, _]))
      )
    _ => false
  }
}

///|
/// Both parts and full asset definitions enter the same conversion. Keep
/// canonical definitions untouched, including project-owned generator data.
fn drawing_definition(raw : Obj, at : String) -> Obj raise {
  guard raw.get("source") is Some(String(source)) &&
    raw.get("params") is Some(Object(fields)) else {
    return raw
  }
  guard drawing_fields(source, fields) ||
    (
      source == "forge/sweep@1" &&
      (
        fields.contains("rim") ||
        (fields.contains("path") && !fields.contains("up"))
      )
    ) else {
    return raw
  }
  let def = raw.copy()
  let p = fields.copy()
  if source == "forge/sweep@1" && p.get("rim") is Some(color) {
    if p.get("bands") is Some(Array(labels)) &&
      !labels.is_empty() &&
      !labels.contains("rim") {
      raise @forge.Invalid(
        at + ": 自定义 bands 中没有名为 rim 的侧面",
      )
    }
    let defaults = params(raw, "childDefaults", at).copy()
    if defaults.contains("rim") {
      raise @forge.Invalid(at + ": rim 与 childDefaults.rim 重复")
    }
    put_default(defaults, "rim", "forge/sweep-band@1", { "color": color })
    def["childDefaults"] = Json::object(defaults)
    p.remove("rim")
  }
  def["params"] = shape_params(source, Json::object(p)) catch {
    @forge.Invalid(reason) => raise @forge.Invalid(at + ".params: " + reason)
    err => raise err
  }
  def
}

///|
/// Shared by draft expansion and the identity check during regeneration.
fn drawing_source(p : Obj, id : String) -> Json raise {
  if p.contains("outline") || p.contains("path") || p.contains("arc") {
    "forge/sweep@1"
  } else if p.contains("profile") ||
    (p.contains("radius") && p.contains("height")) {
    "forge/lathe@1.0.0"
  } else if p.contains("bevel") {
    "forge/rounded-box@1"
  } else if p.contains("size") {
    "forge/block@1"
  } else if p.contains("span") {
    "forge/surface@1"
  } else {
    raise @forge.Invalid(
      id +
      ": 请指定 source 或 ref，或用 outline、path、profile、size 起形",
    )
  }
}

///|
/// A named path borrows only drawing coordinates. Keep the other part's
/// material, cross section and placement independent. Resolve after all
/// direct strokes so sorting the JSON keys has no effect.
fn borrow_path(def : Obj, guides : Map[String, Obj]) -> Json raise {
  let id = identifier(def, "parts")
  let p = params(def, "params", id)
  let name = str(p, "path", id)
  guard guides.get(name) is Some(guide) else {
    raise @forge.Invalid(
      id +
      ".path 请指向直接画出的 path、arc 或 outline，未找到 " +
      name,
    )
  }
  for k in ["smooth", "bezier", "bend", "arc", "outline"] {
    if p.contains(k) {
      raise @forge.Invalid(
        id + "." + k + " 请在原线 " + name + " 上修改",
      )
    }
  }
  for key in ["path", "bezier", "steps", "up"] {
    if guide.get(key) is Some(v) && (key == "path" || !p.contains(key)) {
      p[key] = v
    }
  }
  Json::object(drawing_definition(def, id))
}

///|
/// A back is a named part with sparse differences. Explicit generators keep
/// their own parameter namespace, as with asset.
fn back_of(part : Obj) -> String? {
  if !part.contains("source") &&
    !part.contains("ref") &&
    !part.contains("asset") &&
    part.get("back") is Some(String(id)) {
    Some(id)
  } else {
    None
  }
}

///|
fn local_z(part : Obj, id : String) -> Double raise {
  let t = pose(part, id)
  let linear = { ..t, position: @forge.vec(0, 0, 0), }
  linear.apply(@forge.vec(0, 0, 1)).z
}

///|
/// An XY outline in drawing coordinates starts at the near end of the
/// extrusion. Reflect its middle plane, including scale and any local turn.
fn drawing_mid_z(part : Obj, id : String) -> Double raise {
  guard part.get("align") is Some("drawing" | "start") ||
    (
      !part.contains("align") &&
      !part.contains("position") &&
      !part.contains("at")
    ) else {
    return 0
  }
  let shape = params(part, "params", id)
  guard (part.contains("outline") || shape.contains("outline")) &&
    !part.contains("path") &&
    !shape.contains("path") else {
    return 0
  }
  let depth = match part.get_or_default("depth", value(shape, "depth")) {
    Number(d, ..) => d
    Null => {
      let path = @library.catalog()["forge/sweep@1"].fields["path"].fallback
      guard path is Array([_, Array([_, _, Number(d, ..)])]) else { return 0 }
      d
    }
    _ => return 0
  }
  local_z(part, id) * depth / 2
}

///|
/// Only reflect the placement in the drawing's Z=0 plane. Authoring a
/// separate name keeps locate, group, repeat and reapply on ordinary IDs.
fn back_part(parts : Obj, id : String, patch : Obj) -> Obj raise {
  guard back_of(patch) is Some(name) else { return patch }
  guard parts.get(name) is Some(Object(front)) && back_of(front) is None else {
    raise @forge.Invalid(
      id + ".back 请指向直接定义的正面部件，检查 " + name,
    )
  }
  let patch = patch.copy()
  patch.remove("back")
  let part = merge(front, patch)
  if front.contains("params") || patch.contains("params") {
    let changes = params(patch, "params", id)
    let nested = overlay(params(front, "params", name), changes)
    for key, _ in changes {
      if !patch.contains(key) {
        part.remove(key)
      }
    }
    for key, _ in patch {
      if !changes.contains(key) {
        nested.remove(key)
      }
    }
    part["params"] = Json::object(nested)
  }
  if front.contains("mount") {
    guard patch.contains("at") ||
      patch.contains("stations") ||
      patch.contains("offset") else {
      raise @forge.Invalid(
        id +
        ": 曲线或曲面没有固定背面，请指定 at、stations 或 offset",
      )
    }
    if patch.contains("at") && !patch.contains("stations") {
      part.remove("stations")
    }
    if patch.contains("stations") && !patch.contains("at") {
      part.remove("at")
    }
    return part
  }
  if !front.contains("position") &&
    !front.contains("at") &&
    !part.contains("align") &&
    !(patch.get("at") is Some(String(_))) &&
    !front.contains("asset") &&
    !front.contains("ref") &&
    front.get_or_default("source", "forge/sweep@1") == "forge/sweep@1" {
    let shape = params(front, "params", name)
    if ["outline", "path", "arc"].any(k => {
        front.contains(k) || shape.contains(k)
      }) {
      part["align"] = "drawing"
    }
  }
  if patch.contains("at") {
    if !patch.contains("position") {
      part.remove("position")
    }
    if patch.get("at") is Some(String(_)) && !patch.contains("align") {
      part.remove("align")
    }
    return part
  }
  if front.get("at") is Some(String(target)) {
    let (host, face) = contact_key(target)
    let other = opposite_face(face)
    part["at"] = Json::string(host + "." + other)
    if !patch.contains("pin") && other != face {
      // A turned decal still touches the panel with the same local side.
      if local_z(front, name) * local_z(part, id) < -1.0e-10 {
        part["pin"] = front.get_or_default("pin", Json::string(other))
      } else if front.get("pin") is Some(String(pin)) {
        part["pin"] = Json::string(opposite_face(pin))
      }
    }
  }
  let key = if front.get("at") is Some(Array(_)) { "at" } else { "position" }
  if patch.contains("position") {
    if key == "at" {
      part.remove("at")
    }
  } else {
    let mid = drawing_mid_z(front, name) + drawing_mid_z(part, id)
    if front.contains(key) || mid != 0 {
      let p = @forge.vector(
        front.get_or_default(key, [0, 0, 0]),
        name + "." + key,
        -100000,
        100000,
      )
      part[key] = [p.x, p.y, -p.z - mid]
    }
  }
  part
}

///|
/// Lower a drawing only in memory. The caller keeps the original for edits.
/// Ordinary recipes pass through untouched, including unresolved project refs.
pub fn recipe_source(input : Json, draft~ : Bool = false) -> Json raise {
  guard input is Object(doc) && doc.contains("parts") else { return input }
  let raw = obj(
    copy_example(input),
    "sketch",
    if doc.contains("repeat") {
      "parts seed repeat spaces edits accents"
    } else {
      "parts seed edits accents"
    },
  )
  let original = params(raw, "parts", "sketch")
  let parts = original.copy()
  for id, item in original {
    if item is Object(part) && back_of(part) is Some(_) {
      parts[id] = Json::object(back_part(original, id, part))
    }
  }
  if parts.is_empty() {
    raise @forge.Invalid("parts 需要至少一个命名部件")
  }
  let assets : Array[Json] = []
  let rows : Array[Json] = []
  let guides : Map[String, Obj] = Map([])
  let borrowed : Array[(Int32, Obj)] = []
  // A JSON object may arrive sorted by key. Visit each support before its
  // dependants without a recursive call stack or changing unrelated order.
  let order : Array[String] = []
  let visited : Map[String, Bool] = Map([])
  for id, _ in parts {
    let mut cursor = id
    let path : Array[String] = []
    while true {
      if visited.get(cursor) == Some(true) {
        break
      }
      if visited.contains(cursor) {
        raise @forge.Invalid(cursor + ": at 连接形成循环")
      }
      guard parts.get(cursor) is Some(item) else {
        raise @forge.Invalid(id + ": 未找到连接目标 " + cursor)
      }
      visited[cursor] = false
      path.push(cursor)
      let current = obj(item, cursor, "")
      if current.get("mount") is Some(String(guide)) {
        cursor = guide
      } else if current.get("at") is Some(String(key)) {
        cursor = contact_key(key).0
      } else {
        break
      }
    }
    while path.pop() is Some(key) {
      visited[key] = true
      order.push(key)
    }
  }
  for id in order {
    let item = parts[id]
    let fields = obj(item, id, "").copy()
    if fields.contains("accents") &&
      !fields.contains("ref") &&
      fields.get_or_default("source", "forge/sweep@1") == "forge/sweep@1" {
      ignore(accent_switch(fields, id, true))
      fields.remove("accents")
    }
    let call : Obj = { "id": id, "asset": id }
    for
      key in [
        "position", "at", "pin", "fit", "scale", "yaw", "pitch", "roll", "align",
      ] {
      if fields.get(key) is Some(v) {
        call[key] = v
        fields.remove(key)
      }
    }
    // lift and stations can also be shape fields. Only take them as
    // placement options when the author explicitly chose a host.
    if fields.contains("mount") {
      for key in ["mount", "face", "orient", "offset", "lift", "stations"] {
        if fields.get(key) is Some(v) {
          call[key] = v
          fields.remove(key)
        }
      }
    } else if call.get("at") is Some(Array(values)) {
      if call.contains("position") {
        raise @forge.Invalid(id + ": position 与坐标 at 重复")
      }
      call["position"] = Json::array(values)
      call.remove("at")
    }
    let p = if fields.contains("params") {
      params(fields, "params", id).copy()
    } else {
      Map([])
    }
    fields.remove("params")
    let def : Obj = { "id": id }
    for key in ["source", "ref"] {
      if fields.get(key) is Some(v) {
        def[key] = v
        fields.remove(key)
      }
    }
    // Borrow the shape, not its pose. A generator's own asset parameter
    // remains available with an explicit source/ref or inside params.
    if fields.contains("asset") &&
      !def.contains("source") &&
      !def.contains("ref") {
      let name = str(fields, "asset", id)
      guard name != id &&
        parts.get(name) is Some(Object(shape)) &&
        (
          !shape.contains("asset") ||
          shape.contains("source") ||
          shape.contains("ref")
        ) else {
        raise @forge.Invalid(
          id + ": asset 请指向 parts 中直接定义的形状 " + name,
        )
      }
      call["asset"] = Json::string(name)
      fields.remove("asset")
    }
    for k, v in fields {
      if p.contains(k) {
        raise @forge.Invalid(id + ": 重复参数 " + k)
      }
      p[k] = v
    }
    if call["asset"] != Json::string(id) {
      if !p.is_empty() {
        call["override"] = Json::object(p)
      }
      rows.push(Json::object(call))
      continue
    }
    if !def.contains("source") && !def.contains("ref") {
      def["source"] = drawing_source(p, id)
    }
    let stroke = def.get("source") == Some("forge/sweep@1")
    let linked = stroke && p.get("path") is Some(String(_))
    if stroke &&
      (linked || !call.contains("position")) &&
      !call.contains("at") &&
      !call.contains("mount") &&
      !call.contains("align") &&
      (p.contains("outline") || p.contains("path") || p.contains("arc")) {
      call["align"] = "drawing"
    }
    def["params"] = Json::object(p)
    if linked {
      borrowed.push((assets.length(), def))
      assets.push(Json::null())
    } else {
      let ready = drawing_definition(def, id) catch {
        @forge.Invalid(msg) if msg.contains("profiles.main[") &&
          p.contains("outline") => {
          let field = if item is Object(m) && m.contains("outline") {
            "outline"
          } else {
            "params.outline"
          }
          let detail = msg.strip_prefix(id + ".params: ").unwrap_or(msg[:])
          raise @forge.Invalid(
            "parts.\{id}.\{field} · assets[\{assets.length()}].params.\{detail}",
          )
        }
        err => raise err
      }
      if stroke {
        let shape = params(ready, "params", id)
        if p.contains("outline") {
          // Use exactly the sampled edge of the face, including smooth corners.
          let edge = arr(params(shape, "profiles", id), "main", id)
          guides[id] = { "path": Json::array(edge + [edge[0]]), "steps": 1 }
        } else if shape.contains("path") {
          guides[id] = shape
        }
      }
      assets.push(Json::object(ready))
    }
    rows.push(Json::object(call))
  }
  for item in borrowed {
    assets[item.0] = borrow_path(item.1, guides)
  }
  if raw.contains("accents") {
    sketch_accents(raw, parts, guides, assets, rows, draft)
  }
  let result : Obj = {
    "format": 1,
    "seed": raw.get_or_default("seed", 42),
    "assets": assets,
    "scene": rows,
  }
  // Project expansion can resolve refs before a catalog is available.
  // Leave measurement to the same group_piece path used by explicit groups.
  for key in ["repeat", "spaces", "edits"] {
    if raw.get(key) is Some(v) {
      result[key] = v
    }
  }
  Json::object(result)
}

///|
/// One placement keeps the original shorthand and default ID. In a list
/// each batch has an authored name, independent of its array index.
fn repeat_rows(value : Json) -> Array[Json] raise {
  match value {
    Array([]) => raise @forge.Invalid("repeat 至少要有一组摆位")
    Array(items) => items.copy()
    _ => [value]
  }
}

///|
fn Project::drawing(
  self : Project,
  input : Json,
  book : @forge.Catalog,
) -> Json raise {
  let data = recipe_source(input)
  guard data is Object(doc) && doc.get("repeat") is Some(value) else {
    return data
  }
  let prototype = obj(
    data, "sketch", "format seed assets scene repeat spaces edits",
  ).copy()
  let batches = repeat_rows(value)
  prototype.remove("repeat")
  prototype.remove("spaces")
  prototype.remove("edits")
  // Pre-placement edits belong to the definition. Later exceptions use
  // the full instance path on the outside of the drawing.
  // Only one copy of a shared set of prototype edits is necessary.
  for item in batches {
    if item is Object(row) && row.get("edits") is Some(edits) {
      if prototype.get("edits") is Some(previous) && previous != edits {
        raise @forge.Invalid(
          identifier(row, "repeat") +
          ": repeat 共用同一原型和原型编辑。单组用 override，单件用顶层 edits",
        )
      }
      prototype["edits"] = edits
    }
  }
  let (name, defs, _) = self.drawing_unit(Json::object(prototype), book)
  for i, item in batches {
    let batch = obj(item, "repeat", "").copy()
    if batches.length() == 1 {
      batch["id"] = batch.get_or_default("id", "group")
    } else if !batch.contains("id") {
      raise @forge.Invalid("repeat[\{i}] 请给每组取一个固定的 id")
    }
    let id = identifier(batch, "repeat")
    guard batch.contains("rule") || batch.contains("slots") else {
      raise @forge.Invalid(id + ": repeat 需要 rule 或 slots")
    }
    if batch.contains("asset") {
      raise @forge.Invalid(
        id + ": repeat 直接复用 parts，无需指定 asset",
      )
    }
    batch.remove("edits")
    batch["asset"] = Json::string(name)
    batches[i] = Json::object(batch)
  }
  let out = doc.copy()
  out.remove("repeat")
  out["assets"] = Json::array(defs)
  out["scene"] = Json::array(batches)
  Json::object(out)
}

///|
/// Explicit conversion remains available for callers which need a full recipe.
pub fn Project::sketch(
  self : Project,
  input : Json,
  book : @forge.Catalog,
) -> Json raise {
  guard input is Object(m) && m.contains("parts") else {
    raise @forge.Invalid("parts 需要至少一个命名部件")
  }
  let result = self.drawing(input, book)
  ignore(build(self.expand(result), book))
  result
}

///|
/// Preserve the original point arrays, names and coordinate convention.
/// Only the named field changes. Generated children use ordinary edits.
fn Scene::edit_drawing(
  self : Scene,
  doc : Obj,
  root : Node,
  source : String,
  delta : Obj,
) -> Json raise {
  let id = root.id
  let out = doc.copy()
  let parts = params(doc, "parts", "sketch").copy()
  let item = params(parts, id, "parts")
  let part = item.copy()
  let nested = params(item, "params", id).copy()
  let edits = self.overrides.get_or_default(id, Map([]))
  for key, value in delta {
    if ["ref", "source", "params", "asset"].contains(key) ||
      (key == "back" && !item.contains("source")) {
      raise @forge.Invalid(
        id + ": 更换定义请直接编辑草稿中的同名部件",
      )
    }
    if source == "forge/sweep@1" &&
      key == "rim" &&
      self.overrides.get(id + "/rim") is Some(rim_edit) &&
      rim_edit.contains("color") {
      raise @forge.Invalid(
        id + "/rim 已单独上色，请直接改这一件的 color",
      )
    }
    if edits.contains(key) {
      raise @forge.Invalid(
        id + "." + key + ": 已有实例覆盖，请改草稿的 edits",
      )
    }
    if item.contains("mount") &&
      ["at", "face", "orient", "offset", "lift", "pin"].contains(key) {
      part[key] = value
    } else if nested.contains(key) {
      nested[key] = value
    } else if key == "position" &&
      !item.contains("mount") &&
      item.get("at") is Some(Array(_)) &&
      !delta.contains("at") {
      part["at"] = value
    } else {
      part[key] = value
    }
  }
  if !nested.is_empty() {
    part["params"] = Json::object(nested)
  }
  if delta.contains("position") &&
    back_of(item) is None &&
    !part.contains("at") &&
    !part.contains("align") &&
    self.alignments.get(id) is Some((mode, _)) {
    part["align"] = Json::string(mode)
  }
  if source == "forge/block@1" &&
    delta.contains("bevel") &&
    back_of(item) is None {
    if part.contains("source") {
      part["source"] = "forge/rounded-box@1"
    }
    for key in ["size", "color"] {
      if !part.contains(key) && !nested.contains(key) {
        part[key] = root.config[key]
      }
    }
  }
  parts[id] = Json::object(part)
  out["parts"] = Json::object(parts)
  Json::object(out)
}
