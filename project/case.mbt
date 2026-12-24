///|
/// Named pieces double as the material boundaries of a lacquer travel case.
/// All dimensions are local, measured from the bottom centre.
fn travel_case(c : @f.Call, p : @f.Params) -> @f.Part raise {
  let w = @f.num(p, "width")
  let paint = p["color"]
  let brass = p["trim"]
  let leather : Json = [67, 43, 47]
  let dark : Json = [29, 38, 50]
  let parts = []
  fn panel(
    name : String,
    slot : String,
    color : Json,
    size : @f.Vec,
    at : @f.Transform,
  ) -> @f.Part raise {
    let r = @f.num(p, "bevel").min(size.x.min(size.y).min(size.z) * 0.38)
    let part = c
      .make(name, "forge/rounded-box@1", args={
        "width": size.x,
        "height": size.y,
        "depth": size.z,
        "color": color,
        "bevel": r,
        "segments": p["segments"],
        "smooth": p["smooth"],
      })
      .with_slot(slot)
      .place(at)
    part.bounds.check_slot(@f.footprint(size~), part.path)
    parts.push(part)
    part
  }
  fn cap(
    name : String,
    x : Double,
    y : Double,
    z : Double,
    r : Double,
  ) -> Unit raise {
    let t = @f.transform(@f.vec(x, y, z), pitch=90)
    let rivet = c.make(name, "forge/lathe@1.0.0", args={
      "radius": r,
      "height": r * 0.55,
      "sides": 12,
      "color": brass,
      "profile": [[0, 1, 0], [0.5, 0.92, 0], [1, 0.5, 0]],
    })
    if rivet.bounds.radius != Some(r) ||
      @f.num(rivet.config, "height") != r * 0.55 {
      raise @f.Invalid(name + ": stud outside mounting")
    }
    parts.push(rivet.with_slot("trim").place(t))
  }
  let foot = panel(
    "sole",
    "leather",
    leather,
    @f.vec(w, 0.055, 0.64),
    @f.at(0, 0, 0),
  )
  let body = panel(
    "body",
    "lacquer",
    paint,
    @f.vec(w, 0.405, 0.64),
    foot.socket("top"),
  )
  let seam = panel(
    "seam",
    "leather",
    dark,
    @f.vec(w - 0.018, 0.015, 0.625),
    body.socket("top"),
  )
  let lid = panel(
    "lid",
    "lacquer",
    paint,
    @f.vec(w, 0.155, 0.64),
    seam.socket("top"),
  )
  let top = lid.socket("top")
  for sign in [-1.0, 1.0] {
    let side = if sign < 0 { "left" } else { "right" }
    let x = sign * (w / 2 - 0.135)
    ignore(
      panel(
        side + "Strap",
        "leather",
        leather,
        @f.vec(0.095, 0.625, 0.661),
        @f.at(x, 0.018, 0),
      ),
    )
    for i, y in [0.055, 0.4, 0.505] {
      let key = side + "Buckle" + i.to_string()
      ignore(
        panel(key, "trim", brass, @f.vec(0.116, 0.079, 0.676), @f.at(x, y, 0)),
      )
      cap(key + "Stud", x, y + 0.0395, 0.338, 0.018)
    }
    for i, y in [0.034, 0.542] {
      let key = side + "Guard" + i.to_string()
      ignore(
        panel(
          key,
          "trim",
          brass,
          @f.vec(0.086, 0.07, 0.655),
          @f.at(sign * (w / 2 - 0.03), y, 0),
        ),
      )
      cap(key + "Stud", sign * (w / 2 - 0.03), y + 0.035, 0.3275, 0.012)
    }
    ignore(
      panel(
        side + "Post",
        "trim",
        brass,
        @f.vec(0.05, 0.095, 0.066),
        top.compose(@f.at(sign * 0.14, 0, 0)),
      ),
    )
  }
  ignore(
    panel(
      "grip",
      "leather",
      leather,
      @f.vec(0.345, 0.055, 0.083),
      top.compose(@f.at(0, 0.076, 0)),
    ),
  )
  ignore(
    panel(
      "lock",
      "trim",
      brass,
      @f.vec(0.177, 0.196, 0.044),
      @f.at(0, 0.361, 0.334),
    ),
  )
  ignore(
    panel(
      "inset",
      "leather",
      dark,
      @f.vec(0.125, 0.137, 0.022),
      @f.at(0, 0.39, 0.358),
    ),
  )
  cap("boss", 0, 0.462, 0.369, 0.044)
  c.part(
    @f.footprint(size=@f.vec(w + 0.026, top.position.y + 0.131, 0.8)),
    children=parts,
    sockets={ "handle": top.compose(@f.at(0, 0.131, 0)) },
  )
}

///|
fn register_case(book : @f.Catalog) -> Unit raise {
  let fields = @f.lookup(book, "forge/rounded-box@1", "case").fields
  @f.register(book, {
    id: "studio/case@1",
    purpose: "圆角漆面旅行箱，带扣件、铆钉和提手",
    tags: ["箱子", "漆面", "倒角", "材质"],
    contract: "底面中心，连接点 handle，槽 lacquer、leather、trim。依赖 forge/rounded-box@1 和 forge/lathe@1.0.0",
    fields: {
      "width": @f.field(Numeric(0.85, 2), 1.12, "箱身宽度（米）"),
      "color": @f.field(RGB, [24, 116, 122], "漆色"),
      "trim": @f.field(RGB, [233, 163, 67], "包角和锁扣色"),
      "bevel": @f.field(
        Numeric(0.001, 0.08),
        0.042,
        "最大倒角（米），薄件按最短边收窄",
      ),
      "segments": fields["segments"],
      "smooth": fields["smooth"],
    },
    algorithm: Component("project/case.mbt#travel_case", travel_case),
  })
}
