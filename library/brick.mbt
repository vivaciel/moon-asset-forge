///|
fn dimensions(p : @forge.Params) -> @forge.Vec {
  @forge.vec(
    @forge.num(p, "width"),
    @forge.num(p, "height"),
    @forge.num(p, "depth"),
  )
}

///|
fn append_box(
  mesh : @forge.Mesh,
  size : @forge.Vec,
  color : @forge.Vec,
) -> Unit {
  let i = mesh.vertices.length()
  let x = size.x / 2
  let z = size.z / 2
  for y in [0.0, size.y] {
    for
      v in [
        @forge.vec(-x, y, -z),
        @forge.vec(x, y, -z),
        @forge.vec(x, y, z),
        @forge.vec(-x, y, z),
      ] {
      mesh.vertex(v, color)
    }
  }
  mesh.quad(i, i + 1, i + 2, i + 3)
  mesh.quad(i + 7, i + 6, i + 5, i + 4)
  for j in 0..<4 {
    let k = i + (j + 1) % 4
    mesh.quad(i + j, i + j + 4, k + 4, k)
  }
}

///|
fn brick(p : @forge.Params, seed : Int32) -> @forge.Mesh {
  let m = @forge.Mesh::new()
  let color = @forge.color(p, "color")
  let diff = (@forge.sample(seed, "shade") * 2 - 1) * @forge.num(p, "variation")
  fn shade(n : Double) -> Double {
    (n + diff).clamp(min=0, max=255).round()
  }
  append_box(
    m,
    dimensions(p),
    @forge.vec(shade(color.x), shade(color.y), shade(color.z)),
  )
  m
}

///|
fn highlighted_brick(p : @forge.Params, seed : Int32) -> @forge.Mesh {
  let mesh = brick(p, seed)
  let lift = @forge.num(p, "highlight")
  for i, v in mesh.vertices {
    if v.y > 0 {
      let c = mesh.colors[i]
      mesh.colors[i] = @forge.vec(
        (c.x + lift).min(255),
        (c.y + lift).min(255),
        (c.z + lift).min(255),
      )
    }
  }
  mesh
}

///|
/// 在 append_box 的上环中选角，用同一平面截断相邻三棱。切点严格在棱内，
/// 三个相邻面各变成凸五边形，并和新切面共用顶点。底面及矩形占地不动。
fn chip_corner(m : @forge.Mesh, seed : Int32) -> Unit {
  let corner = (@forge.sample(seed, "chip.corner") * 4).to_int()
  let next = (corner + 1) % 4
  let opposite = (corner + 2) % 4
  let prev = (corner + 3) % 4
  let top = corner + 4
  fn lerp(a : @forge.Vec, b : @forge.Vec, t : Double) -> @forge.Vec {
    a.plus(b.plus(a.times(-1)).times(t))
  }
  // 8、9 在顶边。原顶点沿竖棱下移，颜色沿用原亮度梯度。
  for (neighbor, key) in [(next, "chip.next"), (prev, "chip.prev")] {
    let t = 0.2 + 0.15 * @forge.sample(seed, key)
    m.vertex(lerp(m.vertices[top], m.vertices[neighbor + 4], t), m.colors[top])
  }
  let drop = 0.35 + 0.3 * @forge.sample(seed, "chip.drop")
  m.vertices[top] = lerp(m.vertices[top], m.vertices[corner], drop)
  m.colors[top] = lerp(m.colors[top], m.colors[corner], drop)
  m.faces.clear()
  m.quad(0, 1, 2, 3)
  m.quad(next, next + 4, opposite + 4, opposite)
  m.quad(opposite, opposite + 4, prev + 4, prev)
  fn pentagon(a : Int32, b : Int32, c : Int32, d : Int32, e : Int32) -> Unit {
    m.quad(a, b, c, d)
    m.faces.push((a, d, e))
  }
  pentagon(next, corner, top, 8, next + 4)
  pentagon(prev, prev + 4, 9, top, corner)
  pentagon(opposite + 4, next + 4, 8, 9, prev + 4)
  m.faces.push((top, 9, 8))
}

///|
pub fn catalog() -> @forge.Catalog raise {
  let book : @forge.Catalog = Map([])
  @forge.register(book, {
    id: "forge/brick@1.0.0",
    purpose: "长方体砖，按实例改变明暗",
    tags: ["brick", "砖", "砌墙", "铺地"],
    contract: "底面中心，矩形可堆叠",
    fields: {
      "width": @forge.field(Numeric(0.001, 100), 0.24, "X 宽度（米）"),
      "height": @forge.field(Numeric(0.001, 100), 0.06, "Y 高度（米）"),
      "depth": @forge.field(Numeric(0.001, 100), 0.12, "Z 深度（米）"),
      "color": @forge.field(RGB, [97, 116, 126], "砖色", appearance=true),
      "variation": @forge.field(
        Numeric(0, 100),
        0,
        "RGB 明暗偏差",
        appearance=true,
      ),
    },
    algorithm: Generator(p => @forge.footprint(size=dimensions(p)), (p, seed) => {
      brick(p, seed)
    }),
  })
  let original = @forge.lookup(book, "forge/brick@1.0.0", "library")
  let fields = original.fields.copy()
  fields["highlight"] = @forge.field(
    Numeric(0, 50),
    8,
    "上沿提亮量",
    appearance=true,
  )
  @forge.register(book, {
    ..original,
    id: "forge/brick@1.1.0",
    fields,
    purpose: "长方体砖，可单独提亮上沿",
    algorithm: Generator(p => @forge.footprint(size=dimensions(p)), (p, seed) => {
      highlighted_brick(p, seed)
    }),
  })
  let chipped = fields.copy()
  chipped["chipProbability"] = @forge.field(
    Numeric(0, 1),
    1,
    "每块砖随机削去一个上角的概率。0 保留整砖，1 必缺角，种子决定角与切面。",
    appearance=true,
  )
  @forge.register(book, {
    ..original,
    id: "forge/brick@1.2.0",
    fields: chipped,
    purpose: "可提亮上沿，按概率随机缺角，仍按整砖排列",
    tags: [..original.tags, "缺角", "随机", "chip"],
    algorithm: Generator(p => @forge.footprint(size=dimensions(p)), (p, seed) => {
      let mesh = highlighted_brick(p, seed)
      if @forge.sample(seed, "chip.hit") < @forge.num(p, "chipProbability") {
        chip_corner(mesh, seed)
      }
      mesh
    }),
  })
  @forge.register(book, {
    id: "forge/pave@1.0.0",
    purpose: "矩形整块铺地，余量留在正方向",
    tags: ["pave", "铺地", "编织"],
    contract: "矩形占地，交替旋转要求正方形",
    fields: {
      "gap": @forge.field(Numeric(0, 10), 0, "单元缝宽（米）"),
      "alternate": @forge.field(Flag, false, "相邻方块交替旋转 90 度"),
    },
    algorithm: Rule(pave),
  })
  register_block(book)
  register_bevel(book)
  register_glazing(book)
  register_sweep(book)
  register_surface(book)
  register_rules(book)
  @land.register(book)
  register_models(book)
  register_radial(book)
  book
}

///|
pub fn box(size : @forge.Vec, color : @forge.Vec) -> @forge.Mesh raise {
  if !size.finite() ||
    !color.finite() ||
    size.x <= 0 ||
    size.y <= 0 ||
    size.z <= 0 {
    raise @forge.Invalid(
      "box: expected positive finite dimensions and finite color",
    )
  }
  let m = @forge.Mesh::new()
  append_box(m, size, color)
  m
}
