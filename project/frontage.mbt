///|
fn frontage_gaps(v : Json, path : String) -> Array[(Double, Double)] raise {
  guard v is Array(ranges) && ranges.length() <= 128 else {
    raise @f.Invalid(path + ": expected up to 128 intervals")
  }
  let result = []
  for interval in ranges {
    guard interval is Array([a, b]) else {
      raise @f.Invalid(path + ": expected [start,end]")
    }
    let start = @f.number(a, path, 0, 1.0e12)
    result.push((start, @f.number(b, path, start, 1.0e12)))
  }
  result
}

///|
fn frontage_face(v : Json, path : String) -> Unit raise {
  if v is Array([x, z]) {
    ignore(@f.number(x, path, -1.0e12, 1.0e12))
    ignore(@f.number(z, path, -1.0e12, 1.0e12))
  } else if v != "road" && v != "tangent" {
    raise @f.Invalid(path + ": expected road, tangent or target [x,z]")
  }
}

///|
/// Reuse the distance grid and stable keys. Gaps select centres only.
fn frontage(
  space : @f.Space,
  unit : @f.Footprint,
  p : @f.Params,
  seed : Int32,
) -> @f.Plan raise {
  guard space is Path(path) else { raise @f.Invalid("expected polyline") }
  let face = p["face"]
  let gaps = frontage_gaps(p["gaps"], "gaps")
  let (half, gap) = path.clearance()
  let (length, depth) = if unit.size is Some(s) {
    if face == "road" {
      (s.x, s.z)
    } else if face == "tangent" {
      (s.z, s.x)
    } else {
      (s.x + s.z, s.x + s.z)
    }
  } else {
    let d = 2.0 * unit.radius.unwrap_or(0.0)
    (d, d)
  }
  let settings = p.copy()
  if p["spacing"] == "auto" {
    settings["spacing"] = Json::number((length + gap).max(3))
  }
  if p["start"] == "auto" {
    settings["start"] = Json::number((length / 2).max(1.5))
  }
  if p["side"] is String(mode) {
    let sign = if mode == "left" { -1.0 } else { 1.0 }
    settings["side"] = Json::number(sign * (half + depth / 2 + gap).max(3))
  }
  let side = @f.num(settings, "side")
  if face == "road" && side == 0 {
    raise @f.Invalid("face road needs nonzero side")
  }
  let rotated = if face == "road" && unit.size is Some(size) {
    @f.footprint(size=@f.vec(size.z, size.y, size.x))
  } else {
    unit
  }
  let samples = along(space, rotated, settings, seed)
  let result = []
  for i, item in samples.placements {
    let d = @f.num(settings, "start") +
      i.to_double() * @f.num(settings, "spacing")
    if gaps.any(range => d >= range.0 - 1.0e-9 && d <= range.1 + 1.0e-9) {
      continue
    }
    let point = item.pose.position
    let pose = if face == "tangent" {
      item.pose
    } else {
      let target = if face is Array([Number(x, ..), Number(z, ..)]) {
        @f.vec(x, point.y, z)
      } else {
        let center = path.sample(d.min(path.length())).position
        @f.vec(center.x, point.y, center.z)
      }
      @f.Polyline::new([point, target]).sample(0).pose catch {
        @f.Invalid(_) =>
          raise @f.Invalid(item.key + ": facing target coincides with centre")
        e => raise e
      }
    }
    result.push({ ..item, pose, })
  }
  { placements: result, warnings: samples.warnings, }
}

///|
fn register_frontage(book : @f.Catalog) -> Unit raise {
  let example : Json = {
    "format": 1,
    "seed": 1,
    "assets": [{ "id": "unit", "source": "studio/marker@1" }],
    "spaces": [{ "id": "street", "points": [[0, 0, 0], [12, 0, 0]] }],
    "scene": [
      {
        "id": "row",
        "asset": "unit",
        "rule": "studio/frontage@1",
        "space": "street",
      },
    ],
  }
  @f.register(book, {
    id: "studio/frontage@1",
    purpose: "临街沿实际道路、河岸或边界布置，朝向道路或指定目标，留出入口",
    tags: [
      "沿街", "店面", "道路", "入口", "路径", "沿路", "沿线", "朝向",
      "河岸", "两侧",
    ],
    contract: "Path 的局部 -Z 沿切线或朝向目标，按中心里程留空，实际占地由全局 land 校验。docs/road-space.md",
    fields: {
      "start": @f.field(
        Structured("auto | metres", (v, at) => {
          if v != "auto" {
            ignore(@f.number(v, at, 0, 10000))
          }
        }),
        "auto",
        "起始里程",
      ),
      "spacing": @f.field(
        Structured("auto | metres", (v, at) => {
          if v != "auto" {
            ignore(@f.number(v, at, 0.001, 10000))
          }
        }),
        "auto",
        "按占地或预留及净距定中心间距",
      ),
      "side": @f.field(
        Structured("right | left | auto | metres", (v, at) => {
          if v != "right" && v != "left" && v != "auto" {
            ignore(@f.number(v, at, -10000, 10000))
          }
        }),
        "right",
        "有符号侧偏，沿路径面向前方时正右负左",
      ),
      "includeEnd": @f.field(Flag, false, "包含命中的终点"),
      "face": @f.field(
        Structured("road | tangent | [x,z]", frontage_face),
        "road",
        "朝向路心、切线或路径坐标系中的目标",
      ),
      "gaps": @f.field(
        Structured("[[start,end],...]", (v, at) => ignore(frontage_gaps(v, at))),
        [],
        "跳过中心里程落入闭区间的槽，不重编号",
      ),
    },
    algorithm: Spatial("project/frontage.mbt#frontage", example, frontage),
  })
}
