///|
/// A patch is one placeable asset. Zero spread is a single tuft for scatter.
/// Two-sided blades keep the same root, reach and seed as detail changes.
fn grass_reach(p : @forge.Params) -> Double {
  @forge.num(p, "spread") +
  @forge.num(p, "length") * @forge.num(p, "lean").max(0.12)
}

///|
fn meadow(p : @forge.Params, seed : Int32) -> @forge.Mesh {
  let length = @forge.num(p, "length")
  let spread = @forge.num(p, "spread")
  let lean = @forge.num(p, "lean")
  let color = @forge.color(p, "color")
  let detail = @forge.num(p, "detail")
  // Low detail uses a small stable bank of silhouettes. A large field can
  // reuse the same pack prototypes, with free per-instance pose and scale.
  let seed = if detail < 0.35 { seed & 15 } else { seed }
  let m = @forge.Mesh::new()
  let rows = if detail < 0.25 { 1 } else if detail < 0.7 { 2 } else { 3 }
  let blades = 4 + (detail * 4.0).to_int()
  let extent = (spread / length).min(4.0)
  let density = 3.0 + 9 * detail + 10 * saturate((detail - 0.35) * 4)
  let count = 1 + (density * extent * extent).min(64.0).to_int()
  let phase = TAU * @forge.sample(seed, "wind")
  let golden = 2.3999632297
  for i in 0..<count {
    let s = @forge.derive_seed(seed, "tuft/\{i}")
    let a = phase + golden * i.to_double() + 0.32 * @forge.sample(s, "angle")
    let t = (i.to_double() / count.to_double()).sqrt()
    let d = spread * t * (0.87 + 0.13 * @forge.sample(s, "offset"))
    let x = d * @math.cos(a)
    let z = d * @math.sin(a)
    let high = length *
      (1 - 0.34 * t * t * t) *
      (0.55 + 0.45 * @forge.sample(s, "height"))
    let tone = @forge.sample(s, "paint")
    for j in 0..<blades {
      let b = golden * j.to_double() + a
      let dx = @math.cos(b)
      let dz = @math.sin(b)
      let h = high * (0.63 + 0.37 * @forge.sample(s, "tip/\{j}"))
      let wind = h * lean * (0.45 + 0.54 * @forge.sample(s, "lean/\{j}"))
      let w = length *
        (0.031 + 0.015 * (1 - detail)) *
        (0.65 + 0.35 * @forge.sample(s, "edge/\{j}"))
      let v = 0.74 + 0.26 * tone + 0.16 * @forge.sample(s, "light/\{j}")
      for k in 0..<=rows {
        let f = k.to_double() / rows.to_double()
        let bend = f * f
        let r = length * 0.058 * (1 - bend)
        let cx = x +
          dx * r +
          (0.78 * dx + 0.22 * @math.cos(phase)) * wind * bend
        let cz = z +
          dz * r +
          (0.78 * dz + 0.22 * @math.sin(phase)) * wind * bend
        let y = h * f * (1 - 0.09 * bend)
        let c = toned(
          color,
          v * (0.57 + 0.68 * f),
          v * (0.72 + 0.4 * f),
          v * (0.72 + 0.24 * f),
        )
        let q = m.vertices.length()
        if k == rows {
          m.vertex(@forge.vec(cx, y, cz), c)
          m.faces.push((q - 2, q - 1, q))
          m.faces.push((q, q - 1, q - 2))
        } else {
          let margin = w * (1 - 0.64 * f * f)
          m.vertex(@forge.vec(cx - dz * margin, y, cz + dx * margin), c)
          m.vertex(@forge.vec(cx + dz * margin, y, cz - dx * margin), c)
          if k > 0 {
            m.quad(q - 2, q - 1, q + 1, q)
            m.quad(q, q + 1, q - 1, q - 2)
          }
        }
      }
    }
  }
  m
}

///|
fn register_meadow(book : @forge.Catalog, blade : @forge.Entry) -> Unit raise {
  let fields = blade.fields.copy()
  fields["color"] = @forge.field(
    RGB,
    [146, 189, 82],
    "整丛底色，根部和叶尖自动分层",
    appearance=true,
  )
  fields["lean"] = @forge.field(
    Numeric(0, 2),
    0.82,
    "水平弯曲幅度与高度之比",
  )
  fields["spread"] = @forge.field(
    Numeric(0, 3),
    0.29,
    "草根散开的半径，0 只长一丛。铺满全局计划用 land.grass。",
  )
  fields["detail"] = natural_detail()
  fields["shapeSeed"] = shape_seed_field()
  @forge.register(book, {
    ..blade,
    id: "forge/grass@1.1.0",
    purpose: "草地。单丛用 spread=0。全局计划用 land.grass=true 铺满，或用 255/0 网格选区。",
    tags: ["草", "草地", "草丛", "grass", "草叶", "草甸"],
    fields,
    algorithm: Generator(p => @forge.footprint(radius=grass_reach(p)), (p, s) => {
      meadow(p, shape_seed(p, s))
    }),
  })
}
