///|
fn fit(span : Double, length : Double, gap : Double) -> Int32 {
  ((span + gap) / (length + gap) + 1.0e-9).floor().to_int()
}

///|
fn pave(
  area : @forge.Area,
  unit : @forge.Footprint,
  p : @forge.Params,
  _seed : Int32,
) -> @forge.Plan raise {
  guard unit.size is Some(s) else {
    raise @forge.Invalid("requires rectangular footprint")
  }
  let gap = @forge.num(p, "gap")
  let rotate = p.get("alternate") is Some(True)
  if rotate && (s.x - s.z).abs() > 1.0e-9 {
    raise @forge.Invalid("params.alternate requires square footprint")
  }
  let nx = fit(area.width, s.x, gap)
  let nz = fit(area.depth, s.z, gap)
  if nx.to_double() * nz.to_double() > 20000 {
    raise @forge.Invalid("placement budget exceeded")
  }
  let placements : Array[@forge.Placement] = []
  if nx > 0 {
    for z in 0..<nz {
      for x in 0..<nx {
        let pos = @forge.vec(
          s.x / 2 + x.to_double() * (s.x + gap),
          0,
          s.z / 2 + z.to_double() * (s.z + gap),
        )
        let yaw = if rotate && (x + z) % 2 == 1 { 90.0 } else { 0.0 }
        placements.push({
          key: "r\{z}c\{x}",
          pose: @forge.transform(pos, yaw~),
        })
      }
    }
  }
  { placements, warnings: [], }
}

///|
fn wall(
  area : @forge.Area,
  unit : @forge.Footprint,
  p : @forge.Params,
  _seed : Int32,
) -> @forge.Plan raise {
  guard unit.size is Some(s) else {
    raise @forge.Invalid("requires stackable dimensions (width, height, depth)")
  }
  let gap = @forge.num(p, "gap")
  let rows = fit(area.depth, s.y, gap)
  let cols = fit(area.width, s.x, gap)
  if rows.to_double() * cols.to_double() > 20000 {
    raise @forge.Invalid("wall budget exceeded")
  }
  let placements : Array[@forge.Placement] = []
  if cols > 0 {
    for r in 0..<rows {
      let shift = (r % 2).to_double() * (s.x + gap) / 2
      for c in 0..<fit(area.width - shift, s.x, gap) {
        let v = @forge.vec(
          shift + c.to_double() * (s.x + gap) + s.x / 2,
          r.to_double() * (s.y + gap),
          0,
        )
        placements.push({ key: "r\{r}c\{c}", pose: @forge.transform(v), })
      }
    }
  }
  { placements, warnings: [], }
}

///|
fn roof(
  area : @forge.Area,
  unit : @forge.Footprint,
  p : @forge.Params,
  _seed : Int32,
) -> @forge.Plan raise {
  guard unit.size is Some(s) else {
    raise @forge.Invalid("requires rectangular tile dimensions")
  }
  let step = s.z - @forge.num(p, "overlap")
  if step < 0.001 {
    raise @forge.Invalid("params.overlap: remaining step must be >= 0.001 m")
  }
  let cols = fit(area.width, s.x, 0)
  let rows = if area.depth < s.z {
    0
  } else {
    1 + fit(area.depth - s.z, step, 0)
  }
  if rows.to_double() * cols.to_double() > 20000 {
    raise @forge.Invalid("roof budget exceeded")
  }
  let placements : Array[@forge.Placement] = []
  let pitch = -@math.atan(s.y / step) * 180 / 3.141592653589793
  if cols > 0 {
    for r in 0..<rows {
      for c in 0..<cols {
        let v = @forge.vec(
          (c.to_double() + 0.5) * s.x,
          0,
          r.to_double() * step + s.z / 2,
        )
        placements.push({
          key: "r\{r}c\{c}",
          pose: @forge.transform(v, pitch~),
        })
      }
    }
  }
  { placements, warnings: [], }
}

///|
fn scatter(
  area : @forge.Area,
  unit : @forge.Footprint,
  p : @forge.Params,
  seed : Int32,
) -> @forge.Plan raise {
  guard unit.radius is Some(r) else {
    raise @forge.Invalid("requires ground radius")
  }
  let count = @forge.num(p, "count").to_int()
  let distance = 2.0 * r + @forge.num(p, "gap")
  let placements : Array[@forge.Placement] = []
  let warnings = []
  if area.width >= 2.0 * r && area.depth >= 2.0 * r {
    for i in 0..<(count * 12) {
      if placements.length() == count {
        break
      }
      let key = "p\{i}"
      let x = r + @forge.sample(seed, key + "x") * (area.width - 2.0 * r)
      let z = r + @forge.sample(seed, key + "z") * (area.depth - 2.0 * r)
      let mut free = true
      for other in placements {
        let dx = other.pose.position.x - x
        let dz = other.pose.position.z - z
        if dx * dx + dz * dz < distance * distance {
          free = false
          break
        }
      }
      if free {
        let yaw = @forge.sample(seed, key + "yaw") * 360
        placements.push({
          key,
          pose: @forge.transform(@forge.vec(x, 0, z), yaw~),
        })
      }
    }
  }
  if placements.length() < count {
    warnings.push("placed \{placements.length()} of \{count}")
  }
  { placements, warnings, }
}

///|
fn register_rules(book : @forge.Catalog) -> Unit raise {
  register_cluster(book)
  register_mask(book)
  register_field(book)
  @forge.register(book, {
    id: "forge/wall@1.0.0",
    purpose: "错缝砌墙，奇数行偏移半个节距",
    tags: ["wall", "砌墙"],
    contract: "可堆叠尺寸，width 沿 X，depth 表示墙高，整块收边",
    fields: { "gap": @forge.field(Numeric(0, 1), 0, "灰缝宽度（米）") },
    algorithm: Rule(wall),
  })
  @forge.register(book, {
    id: "forge/roof@1.0.0",
    purpose: "单坡搭接铺瓦，场景 pitch 控制下坡角",
    tags: ["roof", "屋顶"],
    contract: "矩形尺寸，沿 +Z 下坡，瓦深减搭接量至少 0.001 米",
    fields: {
      "overlap": @forge.field(
        Numeric(0.001, 10),
        0.07,
        "相邻两排搭接长度（米）",
      ),
    },
    algorithm: Rule(roof),
  })
  @forge.register(book, {
    id: "forge/scatter@1.0.0",
    purpose: "区域植被散布，限制尝试次数",
    tags: ["scatter", "草", "树", "散布", "草地", "随机"],
    contract: "圆形占地，底部落地，按候选点编号",
    fields: {
      "count": @forge.field(
        Count(0, 1000),
        8,
        "目标数量，最多尝试 12 倍",
      ),
      "gap": @forge.field(
        Numeric(0, 10),
        0.02,
        "占地之间最小净距（米）",
      ),
    },
    algorithm: Rule(scatter),
  })
}
