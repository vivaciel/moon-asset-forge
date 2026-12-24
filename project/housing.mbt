///|
/// An explicit row count and a height limit are two different controls.
/// The caller needs the top of real support, even with a partial last row.
fn wall(c : @f.Call, p : @f.Params) -> @f.Part raise {
  let brick = c.bind("forge/brick@1.0.0", args={
    "height": p["brickHeight"],
    "color": p["color"],
    "variation": 14,
  })
  let size = brick.measure().box_size()
  let width = @f.num(p, "width")
  let gap = @f.num(p, "gap")
  let rows = @f.num(p, "rows")
  let height = if p.get("useLimit") is Some(True) {
    @f.num(p, "limit")
  } else {
    rows * size.y + (rows - 1).max(0) * gap
  }
  let course = brick.arrange(
    "bricks",
    "forge/wall@1.0.0",
    Rect({ width, depth: height, }),
    params={ "gap": p["gap"] },
    frame=@f.at(-width / 2, 0, 0),
  )
  guard course.top() is Some(top) else {
    raise @f.Invalid("no supporting bricks")
  }
  c.part(@f.footprint(size=@f.vec(width, top, size.z)), children=course.items, sockets={
    "top": @f.at(0, top, 0),
  })
}

///|
fn house(c : @f.Call, p : @f.Params) -> @f.Part raise {
  let walls = c.bind("studio/wall@1", args=p)
  let left = walls.make("front")
  let right = walls.make("back")
  let support = left.socket("top").position.y
  if (right.socket("top").position.y - support).abs() > 1.0e-8 {
    raise @f.Invalid("front and back: non-coplanar supports")
  }
  let a = left.bounds.box_size()
  let b = right.bounds.box_size()
  let width = a.x.max(b.x)
  let depth = 1.2
  if a.z + b.z > depth {
    raise @f.Invalid("walls overlap")
  }
  let plate = c
    .make("roof", "forge/brick@1.0.0", args={
      "width": width,
      "depth": depth,
      "height": 0.085,
      "color": [161, 68, 46],
    })
    .place(@f.at(0, support, 0))
  let plate_size = plate.bounds.box_size()
  if plate_size.x < width || plate_size.z < depth {
    raise @f.Invalid("roof: insufficient coverage")
  }
  let top = support + plate_size.y
  c.part(
    @f.footprint(size=@f.vec(plate_size.x, top, plate_size.z)),
    children=[
      left.place(@f.at(0, 0, (depth - a.z) / 2)),
      right.place(@f.at(0, 0, (b.z - depth) / 2)),
      plate,
    ],
    sockets={ "eave": plate.pose, "top": @f.at(0, top, 0) },
  )
}

///|
fn register_housing(book : @f.Catalog) -> Unit raise {
  let brick = @f.lookup(book, "forge/brick@1.0.0", "housing")
  let fields : Map[String, @f.Field] = {
    "width": @f.field(Numeric(0.1, 10), 3, "墙宽（米）"),
    "rows": @f.field(
      Count(0, 200),
      10,
      "目标排数，useLimit 开启时忽略",
    ),
    "useLimit": @f.field(Flag, false, "按限高取整排"),
    "limit": @f.field(Numeric(0, 20), 0.6, "墙高上限（米）"),
    "gap": @f.field(Numeric(0, 1), 0, "灰缝（米）"),
    "brickHeight": brick.fields["height"],
    "color": brick.fields["color"],
  }
  @f.register(book, {
    id: "studio/wall@1",
    purpose: "按排数或限高砌墙，返回实际顶面",
    tags: ["砖墙", "支撑"],
    contract: "底面中心，连接点 top，依赖 forge/brick@1.0.0 和 forge/wall@1.0.0",
    fields,
    algorithm: Component("project/housing.mbt#wall", wall),
  })
  @f.register(book, {
    id: "studio/house@1",
    purpose: "双墙支撑平顶房屋",
    tags: ["房屋", "砖墙", "平顶"],
    contract: "底面中心，连接点 eave、top。依赖 studio/wall@1 和 forge/brick@1.0.0",
    fields,
    algorithm: Component("project/housing.mbt#house", house),
  })
}
