///|
fn check_round(size : @forge.Vec, r : Double, segments : Int32) -> Unit raise {
  if !size.finite() ||
    !r.is_finite() ||
    r <= 0 ||
    2.0 * r >= size.x.min(size.y).min(size.z) ||
    segments < 1 ||
    segments > 8 {
    raise @forge.Invalid(
      "bevel: expected 0 < radius < half the shortest edge and 1..8 segments",
    )
  }
}

///|
fn inner(p : @forge.Vec, half : @forge.Vec, r : Double) -> @forge.Vec {
  @forge.vec(
    p.x.clamp(min=r - half.x, max=half.x - r),
    p.y.clamp(min=r - half.y, max=half.y - r),
    p.z.clamp(min=r - half.z, max=half.z - r),
  )
}

///|
/// Analytical normal of a bottom-centred rounded box, in model coordinates.
pub fn rounded_normal(
  p : @forge.Vec,
  size : @forge.Vec,
  bevel : Double,
) -> @forge.Vec raise {
  check_round(size, bevel, 1)
  let v = p.plus(@forge.vec(0, -size.y / 2, 0))
  v.plus(inner(v, size.times(0.5), bevel).times(-1)).unit()
}

///|
/// Project a six-face grid onto the offset surface of the inset box.
/// Split only edge bands. Keep the centre planar even for long planks.
pub fn rounded_box(
  size : @forge.Vec,
  color : @forge.Vec,
  bevel~ : Double,
  segments~ : Int32 = 2,
) -> @forge.Mesh raise {
  check_round(size, bevel, segments)
  if !color.finite() {
    raise @forge.Invalid("invalid box color")
  }
  let m = @forge.Mesh::new()
  let half = size.times(0.5)
  let ext = [half.x, half.y, half.z]
  let count = 2 * segments + 2
  fn station(h : Double, i : Int32) -> Double {
    if i <= segments {
      -h + bevel * i.to_double() / segments.to_double()
    } else {
      h - bevel * (count - 1 - i).to_double() / segments.to_double()
    }
  }
  for axis in 0..<3 {
    let u = (axis + 1) % 3
    let v = (axis + 2) % 3
    for sign in [-1.0, 1.0] {
      let coords = [0.0, 0.0, 0.0]
      coords[axis] = sign * ext[axis]
      for j in 0..<count {
        coords[v] = station(ext[v], j)
        for i in 0..<count {
          coords[u] = station(ext[u], i)
          let p = @forge.vec(coords[0], coords[1], coords[2])
          let q = inner(p, half, bevel)
          let point = q.plus(p.plus(q.times(-1)).unit().times(bevel))
          let ix = m.vertices.length()
          m.vertex(point.plus(@forge.vec(0, half.y, 0)), color)
          if i > 0 && j > 0 {
            if sign > 0 {
              m.quad(ix - count - 1, ix - count, ix, ix - 1)
            } else {
              m.quad(ix - count - 1, ix - 1, ix, ix - count)
            }
          }
        }
      }
    }
  }
  m
}

///|
fn beveled(c : @forge.Call, p : @forge.Params) -> @forge.Part raise {
  let size = dimensions(p)
  let bevel = @forge.num(p, "bevel")
  let segments = @forge.num(p, "segments").to_int()
  check_round(size, bevel, segments)
  let normal = if p.get("smooth") is Some(True) {
    Some((point : @forge.Vec) => rounded_normal(point, size, bevel))
  } else {
    None
  }
  let color = @forge.color(p, "color")
  c.part(
    @forge.footprint(size~),
    normal?,
    sockets={ "top": @forge.at(0, size.y, 0) },
    draw=() => rounded_box(size, color, bevel~, segments~),
  )
}

///|
fn register_bevel(book : @forge.Catalog) -> Unit raise {
  let fields = @forge.lookup(book, "forge/brick@1.0.0", "rounded-box").fields.copy()
  fields.remove("variation")
  fields["bevel"] = @forge.field(
    Numeric(0.00001, 10),
    0.008,
    "倒角半径（米），小于最短边的一半",
  )
  fields["segments"] = @forge.field(Count(1, 8), 2, "每条边带的细分数")
  fields["smooth"] = @forge.field(
    Flag,
    true,
    "实时包使用连续圆角法线，关闭后使用分面",
  )
  @forge.register(book, {
    id: "forge/rounded-box@1",
    purpose: "带可调圆角与曲面法线的盒体",
    tags: ["圆角", "倒角", "分面", "木板", "砖"],
    fields,
    contract: "底面中心，保留矩形占地，连接点 top",
    algorithm: Component("library/bevel.mbt#beveled", beveled),
  })
}
