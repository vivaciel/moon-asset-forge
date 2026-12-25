# 以一片街区为单位建造

[长街清单](../worlds/avenue.json) 沿 X 轴拼接 12 段[街道](../worlds/block.json)和 4 段[公园](../worlds/park.json)。这是布局、独立重建和外部资源回归。近看材质与造型请看[单件精修与实时包](pack.md)。

在仓库根目录执行。输出目录可复用，建议给不同世界不同目录。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
"$forge" world worlds/avenue.json out/avenue
"$forge" world-find worlds/avenue.json b02 lights/mark1/shaft
"$forge" world worlds/avenue.json out/avenue b02
"$forge" world-build worlds/avenue.json out/avenue b00
"$forge" world-pack worlds/avenue.json out/rt b03
```

1. 全图生成 `index.json` 和每区的 `区键/layout.json`。区内节点用局部坐标。索引有每区的变换、种子、来源、节点数和文件路径。宿主先应用节点变换和祖先变换，最后应用区变换。OBJ 也是区内坐标。米制，四元数 XYZW，局部先缩放再旋转再平移。
2. 单区命令只读一个模板及其所需的项目目录，仍校验全图分区描述。写 `index-区键.json`，不更新旧全图索引。额外需要合并模型时用 world-build。含外部资产的区用 world 或 world-pack。输出不清理旧文件，按这次索引读取，写入中断要重建。
3. 查询命令返回带世界坐标的结果。b02 旋转 180°，目标坐标为 [90,0.14,9.2]。把 instance.edit 放到对应区的 edits 数组里，只填写需要的参数。实例键在区内有效，跨区身份由区键和路径组成。同一目标不能同时在区与模板中重复编辑。b00 的局部灯柱已有示范。
4. SDK 见 [公开测试](../tests/world_test.mbt)。用 `@recipe.World::new(data)` 解析清单，遍历 zones 或以 `world.zone(id)` 选择。宿主按清单相对路径加载 zone.file，若有 ref 则先用项目索引 expand。调用 `zone.build(doc, @project.catalog())`，按需取 scene.layout()、scene.pack(zone~) 或 scene.mesh()，再用 zone.record(scene) 生成索引项。每区消费完即可释放。CLI 同一次调用缓存展开的模板。

## 创作约定

- 每区局部地面是 [0,width] × [0,depth]。区键用 1–80 个小写英文字母、数字、下划线或短横线，不能重复。允许正统一缩放、平移和 90° 整数倍的 yaw。最多 4,096 区，矩形可接边，不可重叠。
- 分区逐件检查包围盒或圆柱在地面的投影，包含实例修改、祖先旋转和缩放。`forge/lathe@1.0.0` 使用最终半径与高度，允许把扣钉等车削件横放。柱体两端任一越界都报错。仅给半径的圆盘仍须直立。外部模型的真实几何需由宿主核对。
- 长街把同一条中心线交给路面、灯、房屋、树四条规则。作者选择侧偏、步距和起点，路板中心从 0.5 米起，步距 1 米。这个旧例逐区接线。需要跨区连续采样可用 [world-plan](world-plan.md)。折线沿局部 −Z 定向，拐角取出段方向，终点只在步距命中且 includeEnd 开启时保留。
- 在根场景或组合内给规则写 mix 与 reserve，省略 asset。例子见 block.json 的 homes。reserve 用 [宽,高,深] 或圆形半径。候选数组每项有 asset，可加 weight（默认 1，正数）。先检查所有候选，再排一次槽位。每槽按分支种子和槽位键独立抽选，实例的 asset 记录结果。调整权重、顺序、候选集或种子可能改变抽选。旧编辑若命中不同资产会报错。程序组合可用 [Call.mix](../tests/mix_test.mbt)，还支持 pick 回调。
- 默认基础种子由世界种子、区键、区 seed 和模板 seed 派生。移动区或调整清单顺序不改变区内种子。显式 seedScope 为 shared 的模板只使用模板种子。每区上限 20,000 节点，原有调用、层级和几何预算继续生效。规则只负责约定范围，未自动求解跨层碰撞、弯道挤压或任意边界裁切。

## 本地样本

macOS arm64，native debug，已有编译和依赖缓存。使用 /usr/bin/time -l 测得一次全图布局 0.26 秒，最大常驻内存 18,251,776 字节，索引与布局共 9,470,554 字节。b00 单区 build 0.05 秒，最大常驻内存 27,049,984 字节，OBJ 2,789,361 字节。实际耗时随硬件、缓存和输出介质变化。

16 区共 27,652 个节点，含组合和内部砖件。顶层有 16 块地面、512 段路面、58 栋红砖与 38 栋青灰建筑、96 盏灯、64 根航标、141 棵松树、102 棵枫树和 49 个外部橡树引用。验收脚本逐段还原了 512 米路面，核对分区倒序、单区改动、外部资产和未选模板缺失时的结果。未测游戏帧率、流加载或 GPU 内存。

## 先试一项共享参数

从当前项目根运行。给出世界、预设完整 ID、字段和一个 JSON 值，整次操作只读。要改一件时用[单件联动预演](focus.md#修改前检查联动)。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
"$forge" world-impact worlds/district/world.json harbor:shopSign@1 color '[140,34,92]'
"$forge" world-impact worlds/district/world.json harbor:shopSign@1 segments 2 --all
"$forge" world-impact worlds/district/world.json harbor:paver@1 color '[140,34,92]' --layout
```

查结果时先确认退出码和 `complete`，再读以下字段。数量按原版计算。跨区身份同时取 `zone` 和区内 `id`。

- `file` 指向定义文件，`before`、`after` 为该预设解析过的字段值。`zones` 是读取的区数，`templates` 是清单中的模板路径数。`referenced` 统计存在引用或定义的区，`assetsChanged` 统计布局资产表变化的区，`populated` 只计实际调用该预设的区。
- `instances` 只计实际配方调用。按字段区分生效 `effective`、已被覆盖 `overridden` 和原值相同 `unchanged`。覆盖来源 `by` 可为实例编辑、摆位参数或较近的别名。即使旧颜色恰好相同，也按显式覆盖计。默认每类最多返回两个例子，`omitted` 给出余数。加 `--all` 返回全部命中、逐区 `details` 和实际变化的 `changedIds`。
- `changed` 按稳定 ID 对照所有布局实例记录，包含跟随变化和增删。`affected` 汇总实例记录或实测 OBJ 变化的区。`objAffected` 和详情中的 `geometryChanged` 只比较本地 OBJ 字节。仅资产表变化的区如要刷新整份布局，仍需更新。该命令不验证样式、外部模型或实时包的法线，不能用来保证哪些包可跳过重建。

同一份 24 区、2,448 个节点的街区实测如下。区内的招牌总共 8 块，`east0/shops/r0c1/front/shopSign` 已独立指定颜色 [31,88,80]。调整段数时这项颜色覆盖仍然保留。

| 试改内容 | 引用区数 | 资产表变化区数 | 生效 / 被覆盖 | OBJ 变化区 |
| --- | ---: | ---: | ---: | --- |
| 招牌底色 [255,227,170] → [140,34,92] | 24 | 24 | 7 / 1 | east0、west0 |
| 招牌 segments 1 → 2 | 24 | 24 | 8 / 0 | east0、west0 |
| 招牌 smooth 改为 false | 24 | 24 | 8 / 0 | 无，另验 east0 有 4 个实时包网格键变化 |
| 地砖 color 改为 [140,34,92] | 24 | 0 | 0 / 400 | 无，两个本地别名都指定了颜色 |

**计算范围**　命令读取项目索引，按模板路径缓存两版展开结果，逐区构建原案与候选，使用原有布局、预留和区界检查。默认在内存中为每区两版生成 OBJ。加 `--layout` 跳过几何计算，`complete` 为 false，`objAffected` 为 null。独立验证招牌改色时，逐区导出两版需要 48 次 world-build，布局与 OBJ 共 46,828,458 字节。一次 world-impact 默认输出 769 字节，无导出文件。减少的是调用与读写，逐区检查仍然执行。

**限制**　只支持一份明确世界内、一个已登记生成器或组件预设的单字段试改。跟踪实际展开的 ref、别名链和定义文件自己的摆位，冻结的同名本地定义不会当成活引用。不会扫描其他世界或推断自定义代码内部对某个预设的依赖。索引失效、缺模板、引用冲突、候选非法、直接目标数量或身份变化时退出非零，不返回部分成功。若某区无法导出 OBJ，可用 `--layout` 单独核对布局。

SDK 用 `project.world_impact(world, key, field, value, book, load)`。回调接收模板相对路径和登记的定义来源，返回未经展开的模板以及它是否为同一来源文件。CLI 按文件身份判断。可用 `geometry=false` 或 `all=true`，见 [SDK 反例](../tests/project_test.mbt)。

运行 `python3 scripts/shared_test.py` 可在隔离副本改实际定义，逐区导出布局和 OBJ 交叉验证。追加 `--keep 新目录` 保留原件副本、候选和详细报告。脚本还验证相同值、冻结后同名、非法段数、缺末区模板等情况。
