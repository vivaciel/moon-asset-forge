///|
/// A face-mounted insert. X goes right, Y towards the viewer, Z down.
/// The open version has no filler behind the glass. The enclosed version
/// reserves a real cavity between the back and the front gasket.
fn glazing(c : @forge.Call, p : @forge.Params) -> @forge.Part raise {
  let w = @forge.num(p, "width")
  let h = @forge.num(p, "height")
  let d = @forge.num(p, "depth")
  let rim = @forge.num(p, "frame")
  let head = @forge.num(p, "head")
  let sill = @forge.num(p, "sill")
  let n = @forge.num(p, "columns").to_int()
  let transom = @forge.num(p, "transom")
  let shelves = @forge.num(p, "shelves").to_int()
  let closed = p["back"] == true
  let seal = (rim * 0.3).min(0.014)
  let bar = (rim * 0.65).min(0.044)
  let clear = w - 2 * (rim + seal)
  let rise = h - head - sill - 2 * (rim + seal)
  let pitch = (clear + bar) / n.to_double()
  let z = (head - sill) / 2
  if pitch - bar < 0.07 ||
    rise < 0.1 ||
    (transom > 0 && rise * transom.min(1 - transom) < 0.05 + bar / 2) {
    raise @forge.Invalid(
      c.path + ": frame, head, sill or dividers leave too little glass",
    )
  }
  if (closed && d < 0.16) ||
    (shelves > 0 && (!closed || rise / (shelves + 1).to_double() < 0.12)) {
    raise @forge.Invalid(
      c.path +
      ": back needs depth >= 0.16, shelves need a back and 0.12 m per level",
    )
  }
  let parts = []
  // Lock the mating dimensions, not the colour or rounding of each rail.
  fn piece(
    key : String,
    slot : String,
    tint : Json,
    x : Double,
    y : Double,
    v : Double,
    width : Double,
    depth : Double,
    height : Double,
    rounded : Bool,
  ) -> Unit raise {
    let size = @forge.vec(width, depth, height)
    let part = if rounded {
      c.make(key, "forge/rounded-box@1", args={
        "width": width,
        "height": depth,
        "depth": height,
        "bevel": 0.003.min(width.min(depth).min(height) * 0.19),
        "segments": 1,
        "smooth": true,
        "color": tint,
      })
    } else {
      c.make(key, "forge/block@1", args={
        "size": size.to_json(),
        "color": tint,
      })
    }
    guard part.bounds.size == Some(size) else {
      raise @forge.Invalid(
        part.path + ": resize the glazing parent to keep joints closed",
      )
    }
    parts.push(part.with_slot(slot).place(@forge.at(x, y, v)))
  }
  let face = p["color"]
  let rubber : Json = [30, 37, 41]
  let inside = p["lining"]
  let rear = if closed { d - 0.05 } else { 0.0 }
  let lip = d - 0.012
  let seat = lip - 0.009
  let inner = w - 2 * rim
  let mid = rise + 2 * seal
  let top = rim + head
  let bottom = rim + sill
  piece("head", "frame", face, 0, rear, (top - h) / 2, w, d - rear, top, true)
  piece(
    "sill",
    "frame",
    face,
    0,
    rear,
    (h - bottom) / 2,
    w,
    d - rear,
    bottom,
    true,
  )
  for (side, sign) in [("left", -1.0), ("right", 1.0)] {
    piece(
      side,
      "frame",
      face,
      sign * (w - rim) / 2,
      rear,
      z,
      rim,
      d - rear,
      mid,
      true,
    )
    piece(
      side + "Seal",
      "seal",
      rubber,
      sign * (clear + seal) / 2,
      seat,
      z,
      seal,
      0.015,
      rise,
      true,
    )
  }
  for (side, sign) in [("top", -1.0), ("bottom", 1.0)] {
    piece(
      side + "Seal",
      "seal",
      rubber,
      0,
      seat,
      z + sign * (rise + seal) / 2,
      inner,
      0.015,
      seal,
      true,
    )
  }
  piece("pane", "pane", p["tint"], 0, seat, z, clear, lip - seat, rise, false)
  for i in 1..<n {
    piece(
      "post" + i.to_string(),
      "bar",
      p["barColor"],
      (i.to_double() - n.to_double() / 2) * pitch,
      lip,
      z,
      bar,
      d - lip,
      rise,
      true,
    )
  }
  if transom > 0 {
    for i in 0..<n {
      piece(
        "rail" + i.to_string(),
        "bar",
        p["barColor"],
        (i.to_double() - (n - 1).to_double() / 2) * pitch,
        lip,
        z + (transom - 0.5) * rise,
        pitch - bar,
        d - lip,
        bar,
        true,
      )
    }
  }
  let deck = z + mid / 2
  let sockets = { "front": @forge.at(0, d, z), "glass": @forge.at(0, lip, z) }
  if closed {
    let skin = 0.012
    let run = rear - skin
    piece("back", "lining", inside, 0, 0, 0, w, skin, h, false)
    for (side, sign) in [("left", -1.0), ("right", 1.0)] {
      piece(
        side + "Wall",
        "lining",
        inside,
        sign * (w - rim) / 2,
        skin,
        0,
        rim,
        run,
        h,
        false,
      )
    }
    piece(
      "ceiling",
      "lining",
      inside,
      0,
      skin,
      (top - h) / 2,
      inner,
      run,
      top,
      false,
    )
    piece(
      "floor",
      "lining",
      inside,
      0,
      skin,
      (h - bottom) / 2,
      inner,
      run,
      bottom,
      false,
    )
    // The shelf normal is local -Z. Keep a bottom-centred exhibit
    // upright when the insert is fastened to a vertical surface.
    fn support(board : @forge.Part) -> @forge.Transform raise {
      let actual = board.bounds.box_size()
      let origin = board.pose.position
      @forge.transform(
        @forge.vec(0, origin.y + actual.y / 2, origin.z - actual.z / 2),
        pitch=-90,
      )
    }
    sockets["deck"] = support(parts[parts.length() - 1])
    if p["light"] == true {
      piece(
        "strip",
        "strip",
        p["lightColor"],
        0,
        skin + 0.60 * run,
        z - mid / 2 + 0.005,
        inner * 0.86,
        run.min(0.1) * 0.47,
        0.01,
        false,
      )
    }
    for i in 1..<(shelves + 1) {
      let level = deck - mid * i.to_double() / (shelves + 1).to_double()
      let shelf = "shelf" + i.to_string()
      piece(
        shelf,
        "lining",
        inside,
        0,
        skin,
        level,
        inner,
        run * 0.86,
        0.018,
        true,
      )
      sockets[shelf] = support(parts[parts.length() - 1])
    }
  }
  c.part(@forge.footprint(size=@forge.vec(w, d, h)), children=parts, sockets~)
}

///|
fn register_glazing(book : @forge.Catalog) -> Unit raise {
  @forge.register(book, {
    id: "forge/glazing@1",
    purpose: "门窗与内灯。examples/glazing.json 搭配 worlds/glazing.json",
    tags: [
      "玻璃", "门窗", "车门", "门框", "窗框", "透光玻璃", "橱窗",
      "展柜", "建筑窗", "内灯", "窗户", "橱窗灯", "glazing",
    ],
    contract: "贴面坐标，背面中心，+Y 朝外，+Z 向下。front、glass。有背板时用 deck、shelf1 等摆放展品。不切宿主。见 docs/glazing.md",
    fields: {
      "width": @forge.field(Numeric(0.16, 20), 1.5, "外宽（米）"),
      "height": @forge.field(Numeric(0.2, 12), 1.3, "外高（米）"),
      "depth": @forge.field(
        Numeric(0.026, 8),
        0.45,
        "总进深（米），有背板至少 0.16",
      ),
      "frame": @forge.field(Numeric(0.012, 1), 0.048, "四周框宽（米）"),
      "head": @forge.field(Numeric(0, 10), 0, "上框加高（米）"),
      "sill": @forge.field(
        Numeric(0, 10),
        0,
        "下框加高（米），用于门板",
      ),
      "columns": @forge.field(Count(1, 16), 1, "分格列数"),
      "transom": @forge.field(
        Numeric(0, 0.95),
        0,
        "横档离玻璃上沿的比例，0 不分",
      ),
      "back": @forge.field(
        Flag,
        true,
        "附带柜体。装到真实开口时关掉",
      ),
      "shelves": @forge.field(Count(0, 12), 0, "柜内搁架数，需背板"),
      "light": @forge.field(Flag, true, "在有背板的柜内安装顶灯"),
      "color": @forge.field(RGB, [96, 108, 116], "外框色", appearance=true),
      "barColor": @forge.field(RGB, [72, 80, 86], "分格色", appearance=true),
      "lining": @forge.field(RGB, [154, 135, 111], "内衬色", appearance=true),
      "tint": @forge.field(RGB, [135, 169, 181], "玻璃色", appearance=true),
      "lightColor": @forge.field(
        RGB,
        [255, 219, 170],
        "内灯色",
        appearance=true,
      ),
    },
    algorithm: Component("library/glazing.mbt#glazing", glazing),
  })
}
