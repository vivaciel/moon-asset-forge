///|
/// Rigid dimensions come from the edited counter. Give the fabric its own
/// colour and derive all four supports and the serving ledge from that part.
fn stall(c : @f.Call, p : @f.Params) -> @f.Part raise {
  let counter = c.make("counter", "forge/rounded-box@1", args={
    "width": 1.52,
    "depth": 0.84,
    "height": 0.78,
    "bevel": 0.035,
    "segments": 1,
    "color": [85, 112, 102],
  })
  let size = counter.bounds.box_size()
  if size.x < 0.2 || size.z < 0.2 {
    raise @f.Invalid(counter.path + ": need at least 0.2 m for corner supports")
  }
  let top = counter.socket("top")
  let w = size.x + 0.28
  let depth = size.z + 0.64
  let clearance = @f.num(p, "clearance")
  let edge = top.position.y + clearance
  let rise = @f.num(p, "rise")
  let count = @f.num(p, "stripes").to_int()
  let dye = @f.color(p, "color")
  let cream = @f.vec(255, 231, 182)
  let wood = @f.vec(114, 63, 39)
  c.part(
    @f.footprint(size=@f.vec(w, edge + rise + 0.04, depth)),
    children=[counter],
    sockets={ "serve": top },
    draw=() => {
      let mesh = @f.Mesh::new()
      fn box(s : @f.Vec, t : @f.Vec, color : @f.Vec) -> Unit raise {
        mesh.append(@library.box(s, color), pose=@f.at(t.x, t.y, t.z))
      }
      box(@f.vec(size.x + 0.12, 0.07, size.z + 0.14), top.position, cream)
      for side in [-1.0, 1.0] {
        for direction in [-1.0, 1.0] {
          box(
            @f.vec(0.056, clearance, 0.056),
            @f.vec(
              side * (size.x / 2 - 0.05),
              top.position.y,
              direction * (size.z / 2 - 0.05),
            ),
            wood,
          )
        }
      }
      let stripe = w / count.to_double()
      for i in 0..<count {
        let x = -w / 2 + (i.to_double() + 0.5) * stripe
        let color = if i % 2 == 0 { dye } else { cream }
        for side in [-1.0, 1.0] {
          let roof = @library.box(@f.vec(stripe, 0.04, depth / 2), color)
          // The two halves meet along the ridge. The eaves sit at edge.
          let sloped = roof.map_vertices((point, rgb) => {
            let z = point.z + side * depth / 4
            (
              @f.vec(
                point.x + x,
                point.y + edge + rise * (1 - z.abs() * 2 / depth),
                z,
              ),
              rgb,
            )
          })
          mesh.append(sloped)
          box(
            @f.vec(stripe, 0.18, 0.04),
            @f.vec(x, edge - 0.18, side * (depth / 2 - 0.02)),
            color,
          )
        }
      }
      // Front and rear lintels support the canvas.
      for side in [-1.0, 1.0] {
        box(
          @f.vec(size.x, 0.09, depth / 2),
          @f.vec(0, edge - 0.09, side * depth / 4),
          wood,
        )
      }
      mesh
    },
  )
}

///|
fn register_stall(book : @f.Catalog) -> Unit raise {
  @f.register(book, {
    id: "studio/stall@1",
    purpose: "条纹市集摊位，柜台可独立改色，遮棚高度跟随台面",
    tags: ["摊位", "市集", "街区", "条纹"],
    contract: "底面中心，矩形范围，serve 连接点在柜台顶面。依赖 forge/rounded-box@1",
    fields: {
      "color": @f.field(RGB, [108, 143, 93], "条纹染色"),
      "clearance": @f.field(
        Numeric(0.7, 2),
        1.16,
        "台面至檐口高度（米）",
      ),
      "rise": @f.field(Numeric(0, 1), 0.32, "屋脊高出檐口（米）"),
      "stripes": @f.field(Count(1, 25), 7, "条纹数"),
    },
    algorithm: Component("project/stall.mbt#stall", stall),
  })
}
