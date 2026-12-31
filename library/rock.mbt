///|
/// Project a bevelled box onto an eroded block. Face duplicates sample the
/// same coordinates at seams. Fractures change the relief, not just paint.
fn rock(p : @forge.Params, seed : Int32) -> @forge.Mesh raise {
  let detail = @forge.num(p, "detail")
  let moss = @forge.num(p, "moss")
  let base = @forge.color(p, "color")
  let green = @forge.color(p, "mossColor")
  let size = dimensions(p)
  let mesh = rounded_box(
    @forge.vec(2, 2, 2),
    base,
    bevel=0.93,
    segments=2 + (6.0 * detail).to_int(),
  )
  let a = TAU * @forge.sample(seed, "direction")
  let dx = @math.cos(a)
  let dz = @math.sin(a)
  let phase = TAU * @forge.sample(seed, "fault")
  let mut top = 0.0
  let mut reach = 0.0
  for i, v in mesh.vertices {
    let q = v.plus(@forge.vec(0, -1, 0))
    let n = q.unit()
    let x = n.x * dx + n.z * dz
    let z = n.z * dx - n.x * dz
    let y = n.y
    // Offset planes leave one exposed shoulder and one broken edge.
    let plane = (n.x.abs() + 0.08 * z)
      .max(n.z.abs() - 0.11 * x)
      .max(y.abs() + 0.18 * x - 0.12 * z)
      .max(0.86 * x + 0.71 * z + 0.16 * y)
      .max(0.74 * x - 0.76 * z + 0.2 * y)
      .max(-0.8 * x - 0.75 * z - 0.08 * y)
      .max(0.51 * z + 0.94 * y)
      .max(-0.69 * z + 0.87 * y - 0.31 * x)
      .max(0.79 * x + 0.94 * y + 0.30 * z)
      .max(-0.91 * x + 0.58 * y - 0.27 * z)
      .max(0.79 * z - 0.86 * x + 0.27 * y)
    let grain = @math.sin(7.0 * x + phase + 3.0 * z) *
      @math.cos(8.0 * z + 4.0 * y - phase)
    let bed = 9.5 * y + 1.9 * x + phase + grain * 0.55
    let cut = saturate(1.0 - 2.9 * (@math.sin(bed) + 0.21).abs()) *
      saturate(1.45 - y.abs() * 1.9)
    let split = saturate(1.0 - (x + 0.16 * grain + 0.12 * z + 0.17).abs() * 13)
    let f = 1.0 / (0.28 + 0.72 * plane) +
      0.041 * grain -
      0.129 * cut -
      0.11 * split
    let point = @forge.vec(n.x * f + 0.14 * y, (y * f + 0.85).max(0), n.z * f)
    mesh.vertices[i] = point
    top = top.max(point.y)
    reach = reach.max(point.x.abs()).max(point.z.abs())
    let lichen = if moss == 0 {
      0.0
    } else {
      saturate(
        (
          y * 0.86 +
          0.22 * grain +
          0.13 * @math.sin(16.0 * x + phase) +
          1.66 * moss -
          1.32
        ) *
        8.0,
      )
    }
    let shade = (0.81 + 0.27 * y + 0.09 * grain + 0.035 * @math.sin(bed)) *
      (1 - 0.25 * cut - 0.28 * split)
    let tint = toned(
      base,
      shade * (0.96 + 0.11 * y),
      shade,
      shade * (1.04 - 0.1 * y),
    )
    let turf = toned(
      green,
      0.92 + grain * 0.32,
      0.98 + grain * 0.20,
      0.87 + grain * 0.11,
    )
    mesh.colors[i] = mix_point(tint, turf, lichen)
  }
  for i, v in mesh.vertices {
    mesh.vertices[i] = @forge.vec(
      v.x * size.x / (2 * reach),
      v.y * size.y / top,
      v.z * size.z / (2 * reach),
    )
  }
  mesh
}

///|
fn register_rock(book : @forge.Catalog) -> Unit raise {
  @forge.register(book, {
    id: "forge/rock@1",
    purpose: "岩石，按种子削面、剥层。moss 控制苔面，0 为裸岩。",
    tags: [
      "岩石", "山石", "石头", "石块", "苔石", "岩块", "rock", "boulder",
    ],
    contract: "底面中心，宽高深限定外包盒。形状随种子变化。",
    fields: {
      "width": @forge.field(Numeric(0.01, 100), 1.8, "宽（米）"),
      "height": @forge.field(Numeric(0.01, 100), 0.9, "高（米）"),
      "depth": @forge.field(Numeric(0.01, 100), 1.32, "深（米）"),
      "color": @forge.field(RGB, [159, 155, 149], "石色", appearance=true),
      "mossColor": @forge.field(RGB, [104, 149, 74], "苔色", appearance=true),
      "moss": @forge.field(
        Numeric(0, 1),
        0.5,
        "向上岩面覆苔量，0 留裸岩",
        appearance=true,
      ),
      "detail": natural_detail(),
      "shapeSeed": shape_seed_field(),
    },
    algorithm: Generator(p => @forge.footprint(size=dimensions(p)), (p, s) => {
      rock(p, shape_seed(p, s))
    }),
  })
}
