# 组合接口实验记录

[返回核心设计](core-v2.md) · 本页保存早期隔离实验，复跑使用下述旧提交。接口与数字只用于复盘，当前用法见 [SKILL.md](../SKILL.md)。

在提交 `e66ead0` 的公共 API 上搭了一个独立 MoonBit 包。只取该提交，不依赖暂停时尚未提交的四个文件。灯具四个预设取自当时 `freeze examples/lamps.json` 的参数，附在页尾。两个实验都复用原来的网格生成器和排布规则。实验用普通函数和一份实例覆盖表构造部件树。

![同样将中间灯柱缩短至 0.32 米，左图为固定坐标，右图为按柱顶定位](core-v2-lamp.png)

## 实测与限制

- **连接**　原配方中灯柱底为 0.14 米，原高 0.72 米。套环底和灯罩底分别比柱顶低 4 厘米和高 2 厘米。本次两组都把中间柱高改为 0.32 米。旧组沿用固定坐标，新组保留原装配偏移，套环底从 0.82 降到 0.42，灯罩底从 0.88 降到 0.48 米。新组没有推断接触、求解碰撞或擅自吸附。
- **独立对照**　两份 OBJ 各 4,698 顶点、9,360 三角形。与旧版短柱结果逐顶点比较，706 个顶点沿 Y 移动 −0.40 米，其余顶点未动。所有顶点的 X、Z 和 RGB 未变。与未缩柱的原始 OBJ 比较，左右灯顶点完全一致。图由原有预览脚本生成。下面的命令重建右侧 OBJ 并跑四项测试，不重建旧图。
- **四项自动测试**　① 同一签名从砖到墙、房、村，第二栋房由 10 排增至 12 排，三栋屋顶底面高度为 0.60、0.72、0.60 米，单面墙砖数为 95、114、95。② 只改中间子件时按新端点依次装配。③ 外层的灯柱高度只传给柱子，直接指定的子件覆盖优先。④ 只加高一面墙，平屋顶作者明确拒绝不等高支撑并报告房屋路径。
- **实验边界**　房屋仅用四堵墙和一块平板验证传播，不验证墙角收口。实验只用平移原点作连接，通用旋转锚点、可变占地、路径、检索和导出元数据要单独验证。组合的参数仍用 Map，输入为已知样本。未实现完整的登记、编辑校验、循环与预算防护。直接调用函数的实验不能代替独立 Agent 的使用验证。

### 四个测试遗漏了什么

在本页的 `wall` 里仅把传给 `brick` 的参数加上 `"height": 0.08`，四个测试仍通过。墙函数另存了一份 0.06 米的砖高。十排砖每排重叠 0.02 米，最后一排的顶面在 0.62 米，屋顶底面仍在 0.60 米。单独将第十排一块砖加高到 0.18 米也能穿过屋顶。实验还会静默丢弃失效的实例路径。保留原样以复现问题。正式实现应使用同一组实参测量和造型，校验子件修改后的占地，并从实际排布取支撑点。详见[迁移验收](core-v2.md#6-迁移与验收)。

## 在临时目录复跑

需要可读取上述提交的 Git 仓库、MoonBit 和 C 编译器。实测 Moon 0.1.20261218、Moonc v1.0.0-rc3、macOS arm64。在仓库根目录运行以下整段。它把本页的三个 MoonBit 代码块抽到临时包里，不会改动应用。

```sh
(
  set -eu
  export PATH="$HOME/.moon/bin:$PATH"
  lab=$(mktemp -d)
  git archive e66ead0 geometry.mbt registry.mbt moon.pkg library recipe | tar -xf - -C "$lab"
  mkdir "$lab/trial"
  printf '%s\n' 'name = "vivaciel/moon_asset_forge"' > "$lab/moon.mod"
  cat > "$lab/trial/moon.pkg" <<'PKG'
import {
  "vivaciel/moon_asset_forge" @f,
  "vivaciel/moon_asset_forge/library" @lib,
  "vivaciel/moon_asset_forge/recipe" @output,
}
pkgtype(kind: "executable")
PKG
  awk '/^```moonbit$/ {take=1; next} /^```$/ {take=0} take {print}' docs/core-v2-lab.md > "$lab/trial/main.mbt"
  cd "$lab"
  moon check trial --target native --deny-warn
  moon test trial --target native
  moon run trial --target native > fixed.obj
  echo "$lab/fixed.obj"
)
```

## 1. 统一调用、灯与一排灯

```moonbit
///|
struct Part {
  path : String
  pose : @f.Transform
  sockets : Map[String, @f.Transform]
  children : Array[Part]
  draw : (() -> @f.Mesh raise)?
}

///|
struct Call {
  path : String
  book : @f.Catalog
  edits : Map[String, @f.Params]
  seed : Int32
}

///|
type Maker = (Call, @f.Params) -> Part raise

///|
fn Call::make(
  self : Call,
  key : String,
  make_part : Maker,
  args : @f.Params,
) -> Part raise {
  let path = self.path + "/" + key
  let p = args.copy()
  if self.edits.get(path) is Some(patch) {
    for k, v in patch {
      p[k] = v
    }
  }
  make_part({ ..self, path, }, p)
}

///|
fn at(y : Double) -> @f.Transform {
  @f.transform(@f.vec(0, y, 0))
}

///|
fn Part::socket(self : Part, key : String) -> @f.Transform raise {
  guard self.sockets.get(key) is Some(t) else {
    raise @f.Invalid(self.path + ": " + key)
  }
  self.pose.compose(t)
}

///|
fn Part::place(self : Part, pose : @f.Transform) -> Part {
  { ..self, pose, }
}

///|
fn Call::group(self : Call, children : Array[Part]) -> Part {
  { path: self.path, pose: at(0), children, sockets: Map([]), draw: None, }
}

///|
fn turned(c : Call, args : @f.Params) -> Part raise {
  let e = @f.lookup(c.book, "forge/lathe@1.0.0", c.path)
  guard e.algorithm is Generator(measure, generate) else {
    raise @f.Invalid(c.path)
  }
  let p = e.resolve(args, c.path)
  ignore(measure(p))
  let seed = @f.derive_seed(c.seed, c.path)
  {
    ..c.group([]),
    sockets: { "top": at(@f.num(p, "height")) },
    draw: Some(() => generate(p, seed)),
  }
}

///|
fn lamp(c : Call, p : @f.Params) -> Part raise {
  let base = c.make("base", turned, foot())
  let shaft_args = stem()
  if p.get("stemHeight") is Some(h) {
    shaft_args["height"] = h
  }
  let shaft = c.make("shaft", turned, shaft_args).place(base.socket("top"))
  let top = shaft.socket("top")
  let mount = c.make("socket", turned, collar()).place(top.compose(at(-0.04)))
  let glass = c.make("glass", turned, shade()).place(top.compose(at(0.02)))
  c.group([base, shaft, mount, glass])
}

///|
fn row(c : Call, p : @f.Params) -> Part raise {
  let e = @f.lookup(c.book, "forge/pave@1.0.0", c.path)
  guard e.algorithm is Rule(run) else { raise @f.Invalid(c.path) }
  let plan = run(
    { width: 4.0, depth: 1.12, },
    @f.footprint(size=@f.vec(1.12, 2.55, 1.12)),
    e.resolve({ "gap": 0.32 }, c.path),
    c.seed,
  )
  let children = []
  for slot in plan.placements {
    children.push(c.make(slot.key, lamp, p).place(slot.pose))
  }
  c.group(children)
}

///|
fn emit(part : Part, parent : @f.Transform, out : @f.Mesh) -> Unit raise {
  let world = parent.compose(part.pose)
  if part.draw is Some(draw) {
    let m = draw()
    let start = out.vertices.length()
    for i, v in m.vertices {
      out.vertex(world.apply(v), m.colors[i])
    }
    for face in m.faces {
      let (a, b, c) = face
      out.faces.push((start + a, start + b, start + c))
    }
  }
  for child in part.children {
    emit(child, world, out)
  }
}

///|
fn main {
  let root : Call = {
    path: "row",
    book: @lib.catalog(),
    seed: 987,
    edits: { "row/r0c1/shaft": { "height": 0.32 } },
  }
  let result = row(root, Map([]))
  let mesh = @f.Mesh::new()
  emit(result, at(0), mesh)
  println(@output.export_obj(mesh))
}
```

## 2. 砖、墙、房、村和四个测试

```moonbit
///|
fn brick(c : Call, p : @f.Params) -> Part raise {
  let entry = @f.lookup(c.book, "forge/brick@1.0.0", c.path)
  guard entry.algorithm is Generator(_, generate) else {
    raise @f.Invalid(c.path)
  }
  let config = entry.resolve(p, c.path)
  let seed = @f.derive_seed(c.seed, c.path)
  { ..c.group([]), draw: Some(() => generate(config, seed)), }
}

///|
fn wall(c : Call, p : @f.Params) -> Part raise {
  let rows = @f.number(p["rows"], c.path, 1, 60)
  guard rows == rows.floor() else { raise @f.Invalid(c.path) }
  let height = rows * 0.06
  let e = @f.lookup(c.book, "forge/wall@1.0.0", c.path)
  guard e.algorithm is Rule(run) else { raise @f.Invalid(c.path) }
  let plan = run(
    { width: 2.4, depth: height, },
    @f.footprint(size=@f.vec(0.24, 0.06, 0.12)),
    e.resolve(Map([]), c.path),
    c.seed,
  )
  let children = []
  for slot in plan.placements {
    children.push(c.make(slot.key, brick, { "variation": 8 }).place(slot.pose))
  }
  { ..c.group(children), sockets: { "top": at(height) }, }
}

///|
fn house(c : Call, p : @f.Params) -> Part raise {
  let walls = []
  let front = c.make("front", wall, p)
  walls.push(front)
  for i in 1..<4 {
    let origin = [
        @f.vec(2.46, 0, -0.06),
        @f.vec(2.4, 0, -2.52),
        @f.vec(-0.06, 0, -2.46),
      ][i - 1]
    let side = c.make("side" + i.to_string(), wall, p)
    guard side.socket("top") == front.socket("top") else {
      raise @f.Invalid(c.path + ": uneven walls")
    }
    walls.push(side.place(@f.transform(origin, yaw=i.to_double() * 90)))
  }
  let roof = c.make("roof", brick, {
    "width": 2.8,
    "height": 0.12,
    "depth": 2.8,
    "color": [119, 64, 49],
  })
  walls.push(
    roof.place(front.socket("top").compose(@f.transform(@f.vec(1.2, 0, -1.26)))),
  )
  c.group(walls)
}

///|
fn village(c : Call, p : @f.Params) -> Part raise {
  let units = []
  for i in 0..<3 {
    let unit = c.make(i.to_string(), house, p)
    units.push(unit.place(@f.transform(@f.vec(4 * i.to_double(), 0, 0))))
  }
  c.group(units)
}

///|
test "village uses the same call protocol for house, wall and brick" {
  let c : Call = {
    path: "village",
    book: @lib.catalog(),
    edits: { "village/1": { "rows": 12 } },
    seed: 5,
  }
  let v = village(c, { "rows": 10 })
  let mesh = @f.Mesh::new()
  emit(v, at(0), mesh)
  for i, h in [0.60, 0.72, 0.60] {
    let home = v.children[i]
    assert_true((home.children[4].pose.position.y - h).abs() < 0.000001)
    assert_eq(home.children[0].children.length(), if i == 1 { 114 } else { 95 })
  }
  assert_eq(mesh.vertices.length(), (4 * (95 + 114 + 95) + 3) * 8)
}

///|
test "local edits precede attachments and preserve adjacent posts" {
  let c : Call = {
    path: "row",
    book: @lib.catalog(),
    edits: { "row/r0c1/shaft": { "height": 0.32 } },
    seed: 987,
  }
  let posts = row(c, Map([]))
  for i, h in [0.86, 0.46, 0.86] {
    let parts = posts.children[i].children
    assert_true((parts[1].socket("top").position.y - h).abs() < 0.000001)
    assert_true((parts[2].pose.position.y - (h - 0.04)).abs() < 0.000001)
    assert_true((parts[3].pose.position.y - (h + 0.02)).abs() < 0.000001)
  }
}

///|
test "parent exposes stemHeight, explicit child override wins" {
  let c : Call = {
    path: "row",
    book: @lib.catalog(),
    edits: { "row/r0c1/shaft": { "height": 0.32 } },
    seed: 987,
  }
  let posts = row(c, { "stemHeight": 0.52 })
  for i, h in [0.66, 0.46, 0.66] {
    let parts = posts.children[i].children
    assert_true((parts[0].socket("top").position.y - 0.14).abs() < 0.000001)
    assert_true((parts[1].socket("top").position.y - h).abs() < 0.000001)
    assert_true(
      (parts[3].socket("top").position.y - (h + 0.02 + 0.95)).abs() < 0.000001,
    )
  }
}

///|
test "a flat roof refuses mismatched support heights" {
  let c : Call = {
    path: "village",
    book: @lib.catalog(),
    edits: { "village/1/front": { "rows": 12 } },
    seed: 5,
  }
  let error = try {
    ignore(village(c, { "rows": 10 }))
    ""
  } catch {
    @f.Invalid(msg) => msg
    err => raise err
  }
  assert_eq(error, "village/1: uneven walls")
}
```

## 3. 原灯具的输入样本

```moonbit
///|
fn foot() -> @f.Params {
  {
    "radius": 0.36,
    "height": 0.14,
    "color": [23, 46, 69],
    "sides": 40,
    "accent": [233, 165, 71],
    "profile": [
      [0, 0.92, 0.2],
      [0.09, 0.97, 1],
      [0.17, 0.97, 1],
      [0.23, 0.95, 0],
      [0.29, 0.955, 0.12],
      [0.68, 0.955, 0.12],
      [0.75, 0.99, 1],
      [0.82, 1, 0.4],
      [0.93, 1, 0.3],
      [0.97, 0.995, 1],
      [1, 0.98, 0],
    ],
  }
}

///|
fn stem() -> @f.Params {
  {
    "radius": 0.24,
    "height": 0.72,
    "color": [46, 90, 86],
    "accent": [233, 165, 71],
    "sides": 32,
    "twist": 85,
    "ribs": 8,
    "cut": 0.1,
    "profile": [
      [0, 1, 1],
      [0.07, 1, 1],
      [0.1, 0.94, 0],
      [0.17, 0.94, 0],
      [0.22, 0.67, 1],
      [0.27, 0.65, 1],
      [0.31, 0.48, 0],
      [0.52, 0.29, 0.15],
      [0.74, 0.36, 0.05],
      [0.79, 0.52, 1],
      [0.88, 0.66, 0.4],
      [0.91, 0.66, 1],
      [1, 0.49, 1],
    ],
  }
}

///|
fn shade() -> @f.Params {
  {
    "radius": 0.48,
    "height": 0.95,
    "color": [241, 107, 62],
    "accent": [255, 211, 129],
    "sides": 40,
    "profile": [
      [0, 0.025, 0],
      [0.04, 0.39, 0],
      [0.15, 0.714, 0.05],
      [0.3, 0.916, 0.12],
      [0.46, 1, 0.1],
      [0.475, 1, 1],
      [0.525, 1, 1],
      [0.54, 1, 0.1],
      [0.7, 0.916, 0.1],
      [0.85, 0.714, 0.22],
      [0.96, 0.39, 0.4],
      [1, 0.025, 0.65],
    ],
    "ribs": 20,
    "cut": 0.052,
  }
}

///|
fn collar() -> @f.Params {
  {
    "radius": 0.164,
    "height": 0.075,
    "color": [233, 165, 71],
    "bore": 0.25,
    "sides": 56,
  }
}
```
