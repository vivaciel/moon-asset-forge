///|
/// A distance grid along the centreline. The last endpoint is included
/// only when requested and the grid actually lands on it.
fn along(
  space : @f.Space,
  unit : @f.Footprint,
  p : @f.Params,
  _seed : Int32,
) -> @f.Plan raise {
  guard space is Path(path) else { raise @f.Invalid("expected polyline") }
  let minimum = match (unit.radius, unit.size) {
    (Some(r), _) => 2.0 * r
    (_, Some(s)) => s.z
    _ => raise @f.Invalid("missing longitudinal extent")
  }
  // 老配方放得下时保留 1.5 米和原槽位。只在未指定间距时适配大件。
  let spacing = if p["spacing"] == "auto" {
    minimum.max(1.5)
  } else {
    @f.num(p, "spacing")
  }
  if spacing < minimum {
    raise @f.Invalid("spacing below unit length")
  }
  let start = @f.num(p, "start")
  let side = @f.num(p, "side")
  let end = p.get("includeEnd") is Some(True)
  let slots : Array[@f.Placement] = []
  let length = path.length()
  for i in 0..<20001 {
    let d = start + i.to_double() * spacing
    if d > length + 1.0e-9 || (!end && d >= length - 1.0e-9) {
      break
    }
    if i >= 20000 {
      raise @f.Invalid("path placement budget exceeded")
    }
    let t = path.sample(d.min(length)).pose
    slots.push({
      key: "mark" + i.to_string(),
      pose: t.compose(@f.at(side, 0, 0)),
    })
  }
  { placements: slots, warnings: [], }
}

///|
fn path_spacing(help : String) -> @f.Field {
  @f.field(
    Structured("auto | metres", (v, at) => {
      if v != "auto" {
        ignore(@f.number(v, at, 0.001, 10000))
      }
    }),
    "auto",
    help,
  )
}

///|
/// Same silhouette can be a painted navigation post or a chess pawn.
fn marker(c : @f.Call, p : @f.Params) -> @f.Part raise {
  let h = @f.num(p, "height")
  let r = @f.num(p, "radius")
  let color = @f.color(p, "color")
  let accent = @f.color(p, "band")
  c.part(@f.footprint(radius=r), sockets={ "tip": @f.at(0, h, 0) }, draw=() => {
    @library.revolve(
      [
        @f.vec(0, 1, 0),
        @f.vec(0.09, 1, 0),
        @f.vec(0.2, 0.65, 0),
        @f.vec(0.62, 0.4, 0),
        @f.vec(0.68, 0.68, 1),
        @f.vec(0.74, 0.68, 1),
        @f.vec(0.76, 0.45, 0),
        @f.vec(0.88, 0.75, 0),
        @f.vec(1, 0.1, 0),
      ],
      radius=r,
      height=h,
      color~,
      accent~,
      sides=12,
    )
  })
}

///|
fn guide(c : @f.Call, p : @f.Params) -> @f.Part raise {
  let path : @f.Space = Path(
    @f.Polyline::new([@f.vec(0, 0, 0), @f.vec(0, 0, -@f.num(p, "length"))]),
  )
  let posts = c.bind("studio/marker@1").arrange("line", "studio/along@1", path)
  guard posts.last is Some(last) else { raise @f.Invalid("empty guide") }
  c.part(@f.footprint(), children=posts.items, sockets={ "last": last }, spaces={
    "route": path,
  })
}

///|
fn register_trail(book : @f.Catalog) -> Unit raise {
  @f.register(book, {
    id: "studio/marker@1",
    purpose: "航标柱，带车削色环，也可做棋子",
    tags: ["航标", "棋子"],
    contract: "圆形占地，连接点 tip。使用 library.revolve",
    fields: {
      "height": @f.field(Numeric(0.01, 8), 0.85, "总高（米）"),
      "radius": @f.field(Numeric(0.01, 2), 0.18, "占地半径（米）"),
      "color": @f.field(RGB, [200, 70, 41], "柱身色"),
      "band": @f.field(RGB, [254, 208, 105], "色环"),
    },
    algorithm: Component("project/trail.mbt#marker", marker),
  })
  let example : Json = {
    "format": 1,
    "seed": 1,
    "assets": [{ "id": "u", "source": "studio/marker@1" }],
    "spaces": [{ "id": "bank", "points": [[0, 0, 0], [3, 0, 0]] }],
    "scene": [
      { "id": "line", "asset": "u", "space": "bank", "rule": "studio/along@1" },
    ],
  }
  @f.register(book, {
    id: "studio/along@1",
    purpose: "沿折线等弧长排布",
    tags: ["路径", "折线", "航标", "沿路", "沿线", "等距"],
    contract: "points 折线，朝向切线。间距至少为直径或纵深，不检查弯道相交",
    fields: {
      "start": @f.field(Numeric(0, 10000), 0, "起始距离（米）"),
      "spacing": path_spacing(
        "中心间距（米），默认 1.5，遇大件按直径或纵深放宽",
      ),
      "side": @f.field(Numeric(-100, 100), 0, "局部 X 侧偏（米）"),
      "includeEnd": @f.field(Flag, true, "网格命中终点时保留"),
    },
    algorithm: Spatial("project/trail.mbt#along", example, along),
  })
  @f.register(book, {
    id: "studio/guide@1",
    purpose: "返回末个实放航标的引导线",
    tags: ["航标"],
    contract: "无占地，路径 route，连接点 last。依赖 studio/marker@1 和 studio/along@1",
    fields: {
      "length": @f.field(Numeric(0.01, 100), 4, "线路长度（米）"),
    },
    algorithm: Component("project/trail.mbt#guide", guide),
  })
}
