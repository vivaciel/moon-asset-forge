///|
/// Eight closed strips across a parabolic tile. Each ring uses the
/// order bottom-back, bottom-front, top-front, top-back.
fn tile(p : @forge.Params, shoulder~ : Double = 0.0) -> @forge.Mesh {
  let m = @forge.Mesh::new()
  let c = @forge.color(p, "color")
  let half = @forge.num(p, "depth") / 2
  for i in 0..<9 {
    let u = i.to_double() / 4 - 1
    let x = u * @forge.num(p, "width") / 2
    // For |shoulder| <= 1 the profile stays monotone on each half.
    // Fix both edges and the crest, then offset both skins together.
    let y = (1.0 - u * u) * @forge.num(p, "curve") * (1.0 + shoulder * u * u)
    let top = y + @forge.num(p, "thickness")
    for
      v in [
        @forge.vec(x, y, -half),
        @forge.vec(x, y, half),
        @forge.vec(x, top, half),
        @forge.vec(x, top, -half),
      ] {
      m.vertex(v, c)
    }
    if i > 0 {
      for j in 0..<4 {
        let a = (i - 1) * 4 + j
        let b = (i - 1) * 4 + (j + 1) % 4
        m.quad(a, a + 4, b + 4, b)
      }
    }
  }
  m.quad(0, 1, 2, 3)
  m.quad(35, 34, 33, 32)
  m
}

///|
fn grass(p : @forge.Params, seed : Int32) -> @forge.Mesh {
  let m = @forge.Mesh::new()
  let c = @forge.color(p, "color")
  let h = @forge.num(p, "length")
  for j in 0..<5 {
    let a = j.to_double() * 2.4
    let x = @math.cos(a)
    let z = @math.sin(a)
    let lean = @forge.num(p, "lean") *
      (0.4 + @forge.sample(seed, "blade\{j}") * 0.6)
    let base = h * 0.08
    let i = m.vertices.length()
    m.vertex(@forge.vec((x - z) * base, 0, (z + x) * base), c.times(0.55))
    m.vertex(@forge.vec((x + z) * base, 0, (z - x) * base), c.times(0.55))
    m.vertex(
      @forge.vec(
        x * h * lean,
        h * (0.7 + @forge.sample(seed, "h\{j}") * 0.3),
        z * h * lean,
      ),
      c,
    )
    m.faces.push((i, i + 1, i + 2))
    m.faces.push((i + 2, i + 1, i))
  }
  m
}

///|
fn tree(p : @forge.Params, seed : Int32, jitter~ : Double = 0.0) -> @forge.Mesh {
  let m = @forge.Mesh::new()
  let h = @forge.num(p, "height")
  let r = @forge.num(p, "radius")
  let c = @forge.color(p, "crownColor")
  let trunk = (h * 0.07).min(r * 0.45)
  append_box(
    m,
    @forge.vec(trunk, h * 0.6, trunk),
    @forge.color(p, "trunkColor"),
  )
  let start = m.vertices.length()
  m.vertex(@forge.vec(0, h * 0.32, 0), c.times(0.55))
  let taper = @forge.num(p, "taper")
  for row in 0..<2 {
    let y = h * (0.46 + row.to_double() * 0.29)
    let radius = if row == 0 { r } else { r * (1.0 - taper) }
    for j in 0..<8 {
      let a = j.to_double() * 3.141592653589793 / 4
      // Disjoint height bands at the largest jitter (0.10). Keep the
      // trunk, root, apex, radial envelope and all colour slots fixed.
      let level = if jitter == 0 {
        y
      } else {
        y + h * jitter * (@forge.sample(seed, "crown/\{row}/\{j}") * 2 - 1)
      }
      m.vertex(
        @forge.vec(radius * @math.cos(a), level, radius * @math.sin(a)),
        c.times(if row == 0 { 0.77 } else { 0.93 }),
      )
    }
  }
  m.vertex(@forge.vec(0, h, 0), c)
  for j in 0..<8 {
    let a = start + 1 + j
    let b = start + 1 + (j + 1) % 8
    m.faces.push((start, a, b))
    m.quad(a, a + 8, b + 8, b)
    m.faces.push((start + 17, b + 8, a + 8))
  }
  m
}

///|
fn tile_bounds(p : @forge.Params) -> @forge.Footprint {
  @forge.footprint(
    size=@forge.vec(
      @forge.num(p, "width"),
      @forge.num(p, "curve") + @forge.num(p, "thickness"),
      @forge.num(p, "depth"),
    ),
  )
}

///|
fn tree_bounds(p : @forge.Params) -> @forge.Footprint {
  @forge.footprint(
    radius=@forge.num(p, "radius"),
    cylinder_height=@forge.num(p, "height"),
  )
}

///|
fn register_models(book : @forge.Catalog) -> Unit raise {
  @forge.register(book, {
    id: "forge/tile@1.0.0",
    purpose: "有厚度的弧形筒瓦",
    tags: ["瓦", "tile"],
    contract: "底面中心，矩形包围尺寸，高度为弧高加厚度",
    fields: {
      "width": @forge.field(Numeric(0.01, 5), 0.18, "瓦宽（米）"),
      "depth": @forge.field(Numeric(0.01, 5), 0.32, "瓦长（米）"),
      "thickness": @forge.field(Numeric(0.001, 0.2), 0.014, "厚度（米）"),
      "curve": @forge.field(Numeric(0, 0.3), 0.034, "拱起高度（米）"),
      "color": @forge.field(RGB, [171, 77, 48], "釉色", appearance=true),
    },
    algorithm: Generator(p => tile_bounds(p), (p, _) => tile(p)),
  })
  let old_tile = @forge.lookup(book, "forge/tile@1.0.0", "library")
  let tile_fields = old_tile.fields.copy()
  tile_fields["archVariation"] = @forge.field(
    Numeric(0, 1),
    0.8,
    "按种子改变瓦肩弧线，0 保持抛物线，1 时肩部高差最多为拱高的 1/4，平瓦不变",
    appearance=true,
  )
  @forge.register(book, {
    ..old_tile,
    id: "forge/tile@1.1.0",
    fields: tile_fields,
    purpose: "筒瓦按种子改变瓦肩曲线，保持两边、拱顶和竖向厚度",
    tags: ["瓦", "tile", "弧度", "种子", "随机"],
    algorithm: Generator(p => tile_bounds(p), (p, seed) => {
      let bias = @forge.sample(seed, "shoulder") * 2 - 1
      tile(p, shoulder=bias * @forge.num(p, "archVariation"))
    }),
  })
  let blade : @forge.Entry = {
    id: "forge/grass@1.0.0",
    purpose: "五片双面草叶",
    tags: ["草", "grass", "草地"],
    contract: "根部中心，圆形占地覆盖叶尖",
    fields: {
      "length": @forge.field(
        Numeric(0.01, 3),
        0.18,
        "草叶最大高度（米）",
      ),
      "lean": @forge.field(Numeric(0, 2), 0.38, "水平偏移与高度之比"),
      "color": @forge.field(RGB, [138, 174, 77], "叶尖色", appearance=true),
    },
    algorithm: Generator(
      p => {
        @forge.footprint(
          radius=@forge.num(p, "length") * @forge.num(p, "lean").max(0.12),
        )
      },
      (p, s) => grass(p, s),
    ),
  }
  // 短搜索按同族登记顺序推荐。旧配方仍精确解析原始 ID。
  register_meadow(book, blade)
  register_rock(book)
  @forge.register(book, blade)
  let old_tree : @forge.Entry = {
    id: "forge/tree@1.0.0",
    purpose: "低多边形树，可调收冠比例",
    tags: ["树", "tree"],
    contract: "树根中心，圆形占地取冠半径",
    fields: {
      "height": @forge.field(Numeric(0.1, 50), 2.1, "树高（米）"),
      "radius": @forge.field(
        Numeric(0.05, 10),
        0.52,
        "最大冠半径（米）",
      ),
      "taper": @forge.field(Numeric(0, 0.95), 0.32, "上层树冠收窄比例"),
      "crownColor": @forge.field(
        RGB,
        [77, 140, 80],
        "树冠色",
        appearance=true,
      ),
      "trunkColor": @forge.field(
        RGB,
        [104, 69, 40],
        "树干色",
        appearance=true,
      ),
    },
    algorithm: Generator(p => tree_bounds(p), (p, seed) => tree(p, seed)),
  }
  let tree_fields = old_tree.fields.copy()
  tree_fields["crownJitter"] = @forge.field(
    Numeric(0, 0.1),
    0.08,
    "两层冠缘各点按种子上下起伏，最大位移占树高的比例，0 保持水平",
    appearance=true,
  )
  register_canopy(book, old_tree, tree_fields)
  @forge.register(book, old_tree)
  @forge.register(book, {
    ..old_tree,
    id: "forge/tree@1.1.0",
    fields: tree_fields,
    purpose: "树冠按种子起伏，保持树高、收冠比例和占地半径",
    tags: ["树", "tree", "树冠", "种子", "随机"],
    algorithm: Generator(p => tree_bounds(p), (p, seed) => {
      tree(p, seed, jitter=@forge.num(p, "crownJitter"))
    }),
  })
}
