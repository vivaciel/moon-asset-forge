# 从一个新物体到多人复用

先按 [SKILL.md](../SKILL.md) 在仓库根目录编译并设置 `forge` 变量。只需要改颜色、尺寸或调用现有规则时，使用 JSON 即可。需要自己的建模算法、装配关系或排列方法时，写普通 MoonBit 函数。

## 1. 新增一种物体

最短的完整示例在 [project/trail.mbt](../project/trail.mbt)。从 `marker` 和 `register_trail` 中的第一条登记开始。项目包的 [moon.pkg](../project/moon.pkg) 已将根包别名设为 `@f`。给新物体单开一个 `project/*.mbt` 文件即可。

1. 写 `fn marker(c : @f.Call, p : @f.Params) -> @f.Part raise`，换成自己的函数名。用 `@f.num`、`@f.color` 读取登记并校验过的参数。先从 `p` 算出尺寸，再把同一组值用于占地、连接点和绘制。涉及随机尺寸时先用 `@f.sample(c.seed, "长度")` 决定一次。
2. 用 `c.part` 返回结果。矩形体用 `@f.footprint(size=@f.vec(宽, 高, 深))`，圆形占地用 `@f.footprint(radius=r)`。尺寸以米计，默认锚点为底面中心。需要斜放时可用 `@f.footprint(radius=r, cylinder_height=h)` 声明整个造型都在从锚点沿局部 +Y 延伸 h 米的圆柱内。排布仍用半径，分区用完整圆柱检查越界。旧代码若直接写 Footprint 结构体字面量，需补 `cylinder_height: None` 或改用构造函数。连接点由作者命名，包含局部位置和方向。
3. 将三角网格计算放到 `draw=() => ...` 内。可调用 `@library.box`、`@library.revolve`、`@library.rounded_box`，也可自己写顶点和面。用 `Mesh::append` 合并变换后的网格，`map_vertices` 处理顶点及 RGB。需要保留独立编辑路径时，改用下文的子部件。布局阶段可能多次测量，避免写文件或修改全局状态。
4. 在本文件定义登记函数。调用 `@f.register(book, ...)`，在 `fields` 一次声明约束、默认值和帮助。新条目选独立完整版本 ID，例如 `studio/marker@1`，填写用途、标签、占地、连接点、依赖和 `Component("project/trail.mbt#marker", marker)` 形式的入口。在 [project/catalog.mbt](../project/catalog.mbt) 的 `catalog()` 中调用自己的登记函数。

重新编译后，用实际 ID 验证。下列命令查看现有样本。

```sh
moon build --target native --debug
"$forge" show studio/marker@1
"$forge" show studio/along@1
"$forge" build examples/quay.json out/v2-quay
```

SDK 走相同入口。宿主导入项目包和 `recipe` 包，创建 `let book = @project.catalog()`。独立配方交给 `@recipe.build(data, book)`。跨文件引用先通过 `@recipe.Project::new()`、`add`、`expand` 展开，见 [CLI 目录装载](../cmd/forge/project.mbt)。返回的场景可用 `layout()`、`mesh()` 或 `pack(style=样式对象)`。只想检查单个部件时，可用 `@f.Runtime::new(book).run("sample", "studio/marker@1", {}, 42)` 读取其 `bounds` 和 `socket("tip")`。

## 2. 保留结构，改一件时让相邻部件随动

[灯具](../project/lamp.mbt) 只将父参数 `stemHeight` 转给灯柱。子件调用返回时已应用自己的实例例外。灯柱的 `top` 取自最终 `leaf.config`，套环与灯罩都从这个连接点放置。

```moonbit
let top = shaft.socket("top")
let socket = turned(c, "socket", {
  "radius": 0.164,
  "height": 0.075,
  "bore": 0.25,
  "color": gold,
}).place(top.compose(@f.at(0, -0.04, 0)))
```

用 `c.make(局部名, 完整算法ID, args=参数)` 创建子件。连接点与父件使用相同参考系时，子件原点对准目标用 `place(target)`，自身有偏移的接口用 `attach("hook", target, offset=偏移变换)`。把每个子件恰好一次放入 `c.part(..., children=...)`。父件要自行检查固定装配尺寸或根据子件实际结果重算范围。缺少连接点会报错。

```sh
"$forge" find examples/lamp-row.json r0c1
```

[三灯配方](../examples/lamp-row.json) 只将中柱改成 0.32 米。柱底、套环底、罩底应为 0.14、0.42、0.48 米。删除对应编辑即恢复共享值。添加同一路径的第二条编辑会报错。

## 3. 让新的排列规则也能服务旧物体

[沿线规则](../project/trail.mbt) 接收 `Space`、`Footprint`、参数和种子，返回 `Plan`。检查空间类型和最小间距，给每个槽位指定唯一稳定的 `key` 与 `pose`。键不能含斜线。登记 `Spatial(源码入口, 可运行示例, 规则函数)`。在 [码头配方](../examples/quay.json) 中，两次调用同一条规则，通过 `space` 读取同一条折线。改变侧偏与间距可以分别布置航标和树。弯道交叉和不同层之间的避让需由作者处理。

MoonBit 组合内用 `c.bind(算法ID, args=参数)` 保存调用，用 `measure()` 读共享占地，用 `arrange(局部名, 规则ID, 空间)` 在该绑定上排布。见 [墙体](../project/housing.mbt)。`Batch.top()` 计算实际放下的矩形体最高点，`last` 是末个摆放坐标系。空批次两者都没有值。屋顶应取支撑墙实际顶面，并检查各墙共面。单砖不得挤出严格槽位。

显式 `reserve` 决定槽位间距，长方体填三维尺寸，圆形填半径。候选和最终实例都要放得下，锚点仍需一致。[房屋配方](../examples/houses.json) 给每栋预留 5 米宽，改中间一栋到 4 米可原地完成，6 米报错。

## 4. 将近景造型和材质留给下一位作者

- [圆角盒](../library/bevel.mbt) 的 `bevel` 为米制半径，须大于零且小于最短边的一半。`segments` 为 1–8，控制边带细分。`smooth` 在实时包中选择连续法线或分面法线。自定义生成器可给 `c.part` 传 `normal` 回调，从模型局部点求法线。OBJ 只保留几何与顶点色。
- [旅行箱](../project/case.mbt) 的 `panel` 用 `with_slot` 标出漆面、皮带、金属件。沿用 [材质表](../worlds/lacquer.json) 的 `slots` 即可给另一组部件套用相同表面。单个锁扣在 `paths` 中指定独立材质。实际查看步骤见 [实时宿主接口](pack.md)。
- 改 [atelier:trunk@1](../project/atelier.json) 的 `segments`、`bevel` 或 `color` 后重建。[旅行箱配方](../examples/luggage.json) 中两只箱子的边缘会一起变，右箱红漆和锁扣特例仍保留。若要保留旧做法，登记新算法版本，给预设另开一个精确版本，再主动切换指定配方的 `ref`。保留路径与资产身份，改名或换源后逐条复核编辑。冻结只展开项目定义，工具链、代码版本和独立样式表还需另存。
