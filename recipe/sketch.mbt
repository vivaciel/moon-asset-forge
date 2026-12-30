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
