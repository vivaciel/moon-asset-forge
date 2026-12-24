///|
/// Turned pieces have a radius-only placement contract. Read the resolved
/// height from the actual child, including edits, before publishing its top.
fn turned(c : @f.Call, name : String, args : @f.Params) -> @f.Part raise {
  let leaf = c.make(name, "forge/lathe@1.0.0", args~)
  leaf.with_socket("top", @f.at(0, @f.num(leaf.config, "height"), 0))
}

///|
fn lamp(c : @f.Call, p : @f.Params) -> @f.Part raise {
  let gold : Json = [233, 165, 71]
  let base = turned(c, "base", {
    "radius": 0.36,
    "height": 0.14,
    "profile": [[0, 1, 0], [0.6, 1, 0], [0.72, 0.9, 1], [1, 0.8, 1]],
  })
  let shaft = turned(c, "shaft", {
    "radius": 0.24,
    "height": p["stemHeight"],
    "twist": 85,
    "ribs": 8,
    "cut": 0.1,
    "color": [46, 90, 86],
    "profile": [
      [0, 1, 1],
      [0.15, 0.6, 0],
      [0.5, 0.29, 0],
      [0.9, 0.48, 0],
      [1, 0.49, 1],
    ],
  }).place(base.socket("top"))
  let top = shaft.socket("top")
  let socket = turned(c, "socket", {
    "radius": 0.164,
    "height": 0.075,
    "bore": 0.25,
    "color": gold,
  }).place(top.compose(@f.at(0, -0.04, 0)))
  let glass = turned(c, "glass", {
    "radius": 0.48,
    "height": 0.95,
    "color": p["color"],
    "profile": [
      [0, 0.18, 0],
      [0.1, 0.6, 0],
      [0.3, 0.92, 0],
      [0.5, 1, 1],
      [0.54, 1, 0],
      [0.8, 0.8, 0],
      [1, 0.1, 0],
    ],
  }).place(top.compose(@f.at(0, 0.02, 0)))
  let children = [base, shaft, socket, glass]
  let mut r = 0.0
  let mut h = 0.0
  for child in children {
    r = r.max(child.bounds.radius.unwrap())
    h = h.max(child.socket("top").position.y)
  }
  c.part(@f.footprint(size=@f.vec(2 * r, h, 2 * r)), children~, sockets={
    "top": glass.socket("top"),
    "mount": top,
  })
}

///|
fn register_lamp(book : @f.Catalog) -> Unit raise {
  @f.register(book, {
    id: "studio/lamp@1",
    purpose: "灯柱带动套环和灯罩的组合灯具",
    contract: "底面中心，矩形范围，连接点 mount 柱顶和 top 灯罩顶。依赖 forge/lathe@1.0.0",
    tags: ["灯具", "联动", "装配"],
    fields: {
      "stemHeight": @f.field(Numeric(0.1, 5), 0.72, "灯柱高度（米）"),
      "color": @f.field(RGB, [241, 107, 62], "灯罩颜色"),
    },
    algorithm: Component("project/lamp.mbt#lamp", lamp),
  })
}
