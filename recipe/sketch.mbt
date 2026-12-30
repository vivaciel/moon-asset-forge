///|
/// Expand just the drawing input. Stored recipes and edits always use the
/// registered generator's fields, so layout, focus and export stay unchanged.
pub fn shape_params(source : String, input : Json) -> Json raise {
  let p = obj(copy_example(input), "--params", "")
  match source {
    "forge/sweep@1" => {
      if p.contains("outline") {
        guard !p.contains("profiles") && !p.contains("width") else {
          raise @forge.Invalid(
            "outline 已指定截面，请勿同时传 profiles 或 width",
          )
        }
        let points = arr(p, "outline", "--params")
        if points.length() > 1 && points[0] == points[points.length() - 1] {
          ignore(points.pop())
        }
        guard points.length() >= 3 && points.length() <= 96 else {
          raise @forge.Invalid("outline 需要 3 到 96 个 [x,y] 顶点")
        }
        let xy = points.map(pt => {
          guard pt is Array([x, y]) else {
            raise @forge.Invalid("outline 请用 [x,y] 顶点")
          }
          (
            @forge.number(x, "x", -1000, 1000),
            @forge.number(y, "y", -1000, 1000),
          )
        })
        let mut area = 0.0
        for i, a in xy {
          let b = xy[(i + 1) % xy.length()]
          area += a.0 * b.1 - a.1 * b.0
        }
        if area < 0 {
          // Keep vertex 0 fixed. Edge n-1 then becomes edge 0, etc.
          let n = points.length()
          p["profiles"] = { "main": Array::makei(n, i => points[(n - i) % n]) }
          if p.get("bands") is Some(Array(names)) && names.length() == n {
            p["bands"] = Json::array(Array::makei(n, i => names[n - 1 - i]))
          }
        } else {
          p["profiles"] = { "main": points }
        }
        p.remove("outline")
      }
      if p.get("depth") is Some(depth) {
        guard !p.contains("path") && p.get_or_default("bezier", false) == false else {
          raise @forge.Invalid(
            "depth 已指定直线拉伸，请勿同时指定路径或开启 bezier",
          )
        }
        ignore(@forge.number(depth, "depth", 0.000001, 10000))
        p["path"] = [[0, 0, 0], [0, 0, depth]]
        if !p.contains("steps") {
          p["steps"] = 1
        }
        p.remove("depth")
      }
      if p.get("width") is Some(width) {
        guard !p.contains("profiles") else {
          raise @forge.Invalid(
            "width 已指定方形截面，请勿同时传 profiles",
          )
        }
        let half = @forge.number(width, "width", 0.00001, 2000) / 2
        let a = Json::number(-half)
        let b = Json::number(half)
        p["profiles"] = { "main": [[a, a], [b, a], [b, b], [a, b]] }
        p.remove("width")
      }
      if p.get("path") is Some(Array([Array([_, _]), ..])) {
        let rows = arr(p, "path", "--params")
        p["path"] = Json::array(
          rows.map(pt => {
            guard pt is Array([x, y]) else {
              raise @forge.Invalid("path 请统一用 [x,y] 或 [x,y,z]")
            }
            [x, y, 0]
          }),
        )
        if !p.contains("up") {
          p["up"] = [0, 0, 1]
        }
      }
    }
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
/// Give each stroke one stable name for both its definition and placement.
/// No separate shape registry: explicit source/ref and native params still work.
pub fn Project::sketch(
  self : Project,
  input : Json,
  book : @forge.Catalog,
) -> Json raise {
  let raw = obj(copy_example(input), "sketch", "parts seed")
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
    let fields = obj(item, id, "")
    let call : Obj = { "id": id, "asset": id }
    for
      key in ["position", "at", "pin", "fit", "scale", "yaw", "pitch", "align"] {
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
    for k, v in fields {
      if p.contains(k) {
        raise @forge.Invalid(id + ": 重复参数 " + k)
      }
      p[k] = v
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
    if def.get("source") is Some(String(source)) {
      if source == "forge/sweep@1" &&
        !call.contains("position") &&
        !call.contains("at") &&
        !call.contains("align") &&
        (p.contains("outline") || p.contains("path")) {
        call["align"] = "drawing"
      }
      def["params"] = shape_params(source, Json::object(p))
    } else {
      def["params"] = Json::object(p)
    }
    assets.push(Json::object(def))
    rows.push(Json::object(call))
  }
  let result : Json = {
    "format": 1,
    "seed": raw.get_or_default("seed", 42),
    "assets": assets,
    "scene": rows,
  }
  ignore(build(self.expand(result), book))
  result
}
