///|
/// A detachable grip. The indicator follows the edited cap and the
/// envelope includes the indicator's corners at any reading angle.
fn dial(c : @f.Call, p : @f.Params) -> @f.Part raise {
  let grip = turned(c, "grip", {
    "radius": p["radius"],
    "height": 0.052,
    "cut": 0.085,
    "ribs": 18,
    "sides": 72,
    "color": p["color"],
    "accent": [231, 169, 79],
    "profile": [
      [0, 0.95, 1],
      [0.09, 1, 1],
      [0.16, 1, 0],
      [0.88, 0.98, 0],
      [1, 0.91, 0],
    ],
  })
  let r = grip.bounds.radius.unwrap()
  let cap = turned(c, "cap", {
    "radius": r * 0.81,
    "height": 0.006,
    "sides": 48,
    "color": [238, 216, 170],
    "accent": p["color"],
    "profile": [[0, 1, 0], [0.45, 1, 0], [0.95, 0.91, 0], [1, 0.89, 1]],
  }).place(grip.socket("top"))
  let tip = cap.socket("top")
  let radius = cap.bounds.radius.unwrap()
  let line = c.make("index", "forge/block@1", args={
    "size": [radius * 0.12, 0.002, radius * 0.61],
    "color": [235, 88, 49],
  })
  let size = line.bounds.box_size()
  let offset = radius * 0.51
  let z = offset + size.z / 2
  if size.x * size.x / 4 + z * z > radius * radius {
    raise @f.Invalid(line.path + ": index exceeds cap")
  }
  let mount = @f.transform(tip.position, yaw=@f.num(p, "angle"))
  let mark = line.place(mount.compose(@f.at(0, 0, -offset)))
  let h = tip.position.y + size.y
  c.part(
    @f.footprint(radius=r.max(radius), cylinder_height=h),
    children=[grip, cap, mark],
    sockets={ "top": @f.at(0, h, 0) },
  )
}

///|
fn register_dial(book : @f.Catalog) -> Unit raise {
  @f.register(book, {
    id: "studio/dial@1",
    purpose: "带滚花握圈、镶边和刻线的仪表旋钮",
    tags: ["旋钮", "仪表", "滚花", "角度"],
    contract: "底面中心，圆柱包围，刻线跟随帽顶。依赖 forge/lathe@1.0.0 和 forge/block@1",
    fields: {
      "radius": @f.field(Numeric(0.02, 1), 0.052, "握圈半径（米）"),
      "angle": @f.field(
        Numeric(-180, 180),
        -35,
        "刻线自局部 -Z 绕 Y 旋转的角度",
      ),
      "color": @f.field(RGB, [31, 76, 84], "握圈及帽面颜色"),
    },
    algorithm: Component("project/dial.mbt#dial", dial),
  })
}
