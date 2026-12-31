///|
fn surface_axis(axis : Array[Double], path : String) -> Unit raise {
  guard axis.length() >= 2 &&
    axis.length() <= 129 &&
    axis[0] == 0 &&
    axis[axis.length() - 1] == 1 else {
    raise @forge.Invalid(path + ": expected 2..129 knots, from 0 to 1")
  }
  for i in 1..<axis.length() {
    if !axis[i].is_finite() || axis[i] <= axis[i - 1] {
      raise @forge.Invalid("\{path}[\{i}]: expected strictly increasing knots")
    }
  }
}

///|
/// Sample one open patch. With positive thickness the patch must be a
/// height field. Connect its boundary to a translated copy, reusing the
/// exact same positions, with separate colours and shading at the rim.
pub fn surface_mesh(
  surface : @forge.Surface,
  u : Array[Double],
  v : Array[Double],
  color~ : @forge.Vec = @forge.vec(255, 255, 255),
  thickness~ : Double = 0,
  edge_color? : @forge.Vec,
  path~ : String = "surface",
) -> @forge.Mesh raise {
  surface_axis(u, path + ".u")
  surface_axis(v, path + ".v")
  let edge = edge_color.unwrap_or(color)
  guard color.finite() &&
    edge.finite() &&
    thickness.is_finite() &&
    thickness >= 0 &&
    thickness <= 10000 else {
    raise @forge.Invalid(path + ": invalid surface color or thickness")
  }
  let m = @forge.Mesh::new()
  let w = u.length()
  let h = v.length()
  let k = w * h
  for y in v {
    for x in u {
      let sample = surface.sample(x, y, path~)
      if thickness > 0 && sample.normal.y <= 0 {
        raise @forge.Invalid(
          "\{path} [\{x},\{y}]: thickness requires an upward height field",
        )
      }
      m.vertex(sample.frame.position, color)
    }
  }
  let p = m.vertices
  if thickness > 0 {
    let offset = @forge.vec(0, -thickness, 0)
    for i in 0..<k {
      m.vertex(p[i].plus(offset), color)
    }
  }
  for j in 0..<(h - 1) {
    for i in 0..<(w - 1) {
      let a = j * w + i
      let b = a + 1
      let c = a + w
      let d = c + 1
      let to = p[d].plus(p[a].times(-1))
      let n1 = sweep_cross(p[c].plus(p[a].times(-1)), to)
      let n2 = sweep_cross(to, p[b].plus(p[a].times(-1)))
      for n in [n1, n2] {
        if !n.finite() ||
          sweep_dot(n, n) < 1.0e-30 ||
          (thickness > 0 && n.y <= 0) {
          raise @forge.Invalid(
            "\{path} cell [\{i},\{j}]: degenerate or inverted surface triangle",
          )
        }
      }
      m.quad(a, c, d, b)
      if thickness > 0 {
        m.quad(a + k, b + k, d + k, c + k)
      }
    }
  }
  if thickness > 0 {
    fn rim(a : Int32, b : Int32) -> Unit {
      let start = p.length()
      for i in [b, a, a + k, b + k] {
        m.vertex(p[i], edge)
      }
      m.quad(start, start + 1, start + 2, start + 3)
    }
    for i in 0..<(w - 1) {
      rim(i + 1, i)
      rim(k - w + i, k - w + i + 1)
    }
    for j in 0..<(h - 1) {
      rim(j * w, (j + 1) * w)
      rim((j + 2) * w - 1, (j + 1) * w - 1)
    }
  }
  m
}

///|
fn surface_knots(steps : Int32) -> Array[Double] {
  Array::makei(steps + 1, i => i.to_double() / steps.to_double())
}

///|
/// A graph over a tapered plan. Longitudinal heights are convex and
/// nonnegative, so the exact envelope does not depend on tessellation.
fn curved_panel(c : @forge.Call, p : @forge.Params) -> @forge.Part raise {
  let span = @forge.num(p, "span")
  let depth = @forge.num(p, "depth")
  let rise = @forge.num(p, "rise")
  let lift = @forge.num(p, "lift")
  let back = @forge.num(p, "backLift")
  let taper = @forge.num(p, "taper")
  let thickness = @forge.num(p, "thickness")
  let cloth = drape(p, span, depth)
  let height = match cloth {
    None => lift.max(back + rise)
    Some(d) => d.envelope(rise, back, lift)
  }
  let size = @forge.vec(span, thickness + height, depth)
  fn width(v : Double) -> Double {
    span * (1 - taper * (2 * v - 1) * (2 * v - 1))
  }
  fn bend(v : Double) -> Double {
    back * (1 - v) + lift * v
  }
  fn point(u : Double, v : Double) -> @forge.Vec {
    let x = 2.0 * u - 1
    @forge.vec(
      (u - 0.5) * width(v),
      thickness + rise * (1 - v) * (1 - v) + x * x * bend(v),
      (v - 0.5) * depth,
    )
  }
  let steps_u = @forge.num(p, "stepsU").to_int()
  let steps_v = @forge.num(p, "stepsV").to_int()
  let (surface, nu, nv) = match cloth {
    None => {
      let surface = @forge.Surface::new((u, v) => point(u, v), tangents=(u, v) => {
        let x = 2.0 * u - 1
        (
          @forge.vec(width(v), 4 * x * bend(v), 0),
          @forge.vec(
            -2 * x * span * taper * (2 * v - 1),
            -2 * rise * (1 - v) + x * x * (lift - back),
            depth,
          ),
        )
      })
      (surface, steps_u, steps_v)
    }
    Some(d) => {
      let surface = d.surface(point, width)
      let nu = steps_u.max(10 * d.folds)
      let nv = steps_v.max(8)
      (surface, nu, nv)
    }
  }
  let sockets = Map([])
  for
    (name, u, v) in [
      ("center", 0.5, 0.5),
      ("u0v0", 0.0, 0.0),
      ("u0v1", 0.0, 1.0),
      ("u1v0", 1.0, 0.0),
      ("u1v1", 1.0, 1.0),
    ] {
    sockets[name] = surface.sample(u, v, path=c.path).frame
  }
  fn draw() -> @forge.Mesh raise {
    surface_mesh(
      surface,
      surface_knots(nu),
      surface_knots(nv),
      color=@forge.color(p, "color"),
      thickness~,
      edge_color=@forge.color(p, "edgeColor"),
      path=c.path,
    )
  }
  let bounds = @forge.footprint(size~)
  if cloth is Some(_) {
    let (render, normal) = cloth_shading(draw, surface, nu, nv, thickness)
    c.part(bounds, surface~, sockets~, normal~, draw=render)
  } else {
    c.part(bounds, surface~, sockets~, draw~)
  }
}

///|
fn register_surface(book : @forge.Catalog) -> Unit raise {
  @forge.register(book, {
    id: "forge/surface@1",
    purpose: "双向参数曲面，按同一函数生成带厚度的面板、收边与挂点",
    tags: ["曲面", "贴面", "双向弯曲", "收边", "surface"],
    contract: "底面中心，+U 跨度、+V 进深。上表面按 [u,v] 取样，插口 center、u0v0、u0v1、u1v0、u1v1",
    fields: {
      "span": @forge.field(Numeric(0.01, 1000), 4, "最大跨度（米）"),
      "depth": @forge.field(Numeric(0.01, 1000), 2, "进深（米）"),
      "lift": @forge.field(
        Numeric(0, 100),
        0.5,
        "V=1 时两侧相对中线的抬升（米）",
      ),
      "backLift": @forge.field(
        Numeric(0, 100),
        0,
        "V=0 时两侧相对中线的抬升（米）",
      ),
      "rise": @forge.field(
        Numeric(0, 100),
        0.8,
        "V=0 时中线相对另一端的抬升（米）",
      ),
      "taper": @forge.field(
        Numeric(0, 0.95),
        0,
        "沿 V 朝两端收窄的比例",
      ),
      "thickness": @forge.field(
        Numeric(0.001, 100),
        0.08,
        "沿 Y 的厚度（米）",
      ),
      "stepsU": @forge.field(Count(2, 128), 32, "U 方向等参数分段数"),
      "stepsV": @forge.field(Count(2, 128), 16, "V 方向等参数分段数"),
      "folds": @forge.field(
        Count(0, 12),
        null,
        "挂布大褶数量，填 5 起稿，0 关闭褶皱与垂坠，省略全部挂布字段保留原曲面",
      ),
      "foldDepth": @forge.field(
        Numeric(0, 100),
        null,
        "褶皱的最大起伏（米），默认随褶宽和布长调整",
      ),
      "sag": @forge.field(
        Numeric(0, 400),
        null,
        "下摆中央比两角低多少米，默认布长的 5%，最多 40%，保持顶边和最大布长",
      ),
      "color": @forge.field(
        RGB,
        [46, 75, 86],
        "上下面颜色",
        appearance=true,
      ),
      "edgeColor": @forge.field(
        RGB,
        [211, 151, 57],
        "四边收口颜色",
        appearance=true,
      ),
    },
    algorithm: Component("library/surface.mbt", curved_panel),
  })
}
