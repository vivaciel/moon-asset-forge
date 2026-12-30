///|
/// Lower drawing shortcuts only while resolving a part. The original
/// sketch keeps its authored points and widths.
pub fn shape_params(source : String, input : Json) -> Json raise {
  let p = obj(copy_example(input), "--params", "")
  match source {
    "forge/sweep@1" => sweep_drawing(p)
    "forge/rounded-box@1" =>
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
    "forge/lathe@1.0.0" =>
      if p.get("profile") is Some(Array(rows)) {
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
      ["outline", "width", "smooth", "depth"].any(k => fields.contains(k)) ||
      fields.get("path") is Some(Array([Array([_, _]), ..]))
    "forge/rounded-box@1" => fields.contains("size")
    "forge/lathe@1.0.0" =>
      fields.get("profile") is Some(Array(rows)) &&
      rows.any(row => row is Array([_, _]))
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
    (source == "forge/sweep@1" && fields.contains("rim")) else {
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
/// Lower a drawing only in memory. The caller keeps the original for edits.
/// Ordinary recipes pass through untouched, including unresolved project refs.
pub fn recipe_source(input : Json) -> Json raise {
  guard input is Object(doc) && doc.contains("parts") else { return input }
  let raw = obj(
    copy_example(input),
    "sketch",
    if doc.contains("repeat") {
      "parts seed repeat spaces edits"
    } else {
      "parts seed edits"
    },
  )
  let parts = params(raw, "parts", "sketch")
  if parts.is_empty() {
    raise @forge.Invalid("parts 需要至少一个命名部件")
  }
  let assets : Array[Json] = []
  let rows : Array[Json] = []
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
      if obj(item, cursor, "").get("at") is Some(String(key)) {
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
    if call.get("at") is Some(Array(values)) {
      if call.contains("position") {
        raise @forge.Invalid(id + ": position 与坐标 at 重复")
      }
      call["position"] = Json::array(values)
      call.remove("at")
    }
    let p = params(fields, "params", id)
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
      def["source"] = if p.contains("outline") || p.contains("path") {
        "forge/sweep@1"
      } else if p.contains("profile") {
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
    if def.get("source") == Some("forge/sweep@1") &&
      !call.contains("position") &&
      !call.contains("at") &&
      !call.contains("align") &&
      (p.contains("outline") || p.contains("path")) {
      call["align"] = "drawing"
    }
    def["params"] = Json::object(p)
    assets.push(Json::object(drawing_definition(def, id)))
    rows.push(Json::object(call))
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
  let batch = obj(value, "repeat", "").copy()
  guard batch.contains("rule") || batch.contains("slots") else {
    raise @forge.Invalid("repeat 需要 rule 或 slots")
  }
  prototype.remove("repeat")
  prototype.remove("spaces")
  prototype.remove("edits")
  // Explicit edits made before placement are defaults of the prototype.
  // Subsequent edits live on the outer recipe at their full instance paths.
  if batch.get("edits") is Some(edits) {
    prototype["edits"] = edits
    batch.remove("edits")
  }
  let (name, defs, _) = self.drawing_unit(Json::object(prototype), book)
  batch["id"] = batch.get_or_default("id", "group")
  if batch.contains("asset") {
    raise @forge.Invalid("repeat 直接复用 parts，无需指定 asset")
  }
  batch["asset"] = Json::string(name)
  let out = doc.copy()
  out.remove("repeat")
  out["assets"] = Json::array(defs)
  out["scene"] = [Json::object(batch)]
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
    if ["ref", "source", "params", "asset"].contains(key) {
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
    if nested.contains(key) {
      nested[key] = value
    } else if key == "position" &&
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
    !part.contains("at") &&
    !part.contains("align") &&
    self.alignments.get(id) is Some((mode, _)) {
    part["align"] = Json::string(mode)
  }
  if source == "forge/block@1" && delta.contains("bevel") {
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
