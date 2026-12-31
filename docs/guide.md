# 进阶命令与案例索引

先按[首页](../README.md#第一次运行)准备工具链。以下在仓库根目录运行。示例的输出目录应未被使用，特别是 focus 工作集。独立执行某一节时先初始化命令。使用外部项目时先记下工具的绝对路径，再切到目标项目根目录。

```sh
moon build --target native --debug
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
mkdir -p out
```

正文的 `forge` 表示上述可执行文件，代码块用 `"$forge"` 调用。跳到 [画风图册](looks/README.md) · [写实场景](../studies/real/README.md) · [咖啡馆](#先看一间店再看一个区) · [单件精修](#只取一件模型) · [分区建造](#按区建造与精修) · [查找与冻结](#找到并复用已有能力) · [MoonBit 库](#从-moonbit-调用)。

## 用种子改变形状

本节使用 0.1.1 起提供的三个生成器版本。配方文件随源码和库包提供。单独安装 CLI 时也可从空目录生成最小配方。用 `"$forge" show ID --brief` 查字段和范围，`--example` 输出可运行的最小配方。

| 精确 ID | 新字段 | 变化与保留项 |
| --- | --- | --- |
| `forge/brick@1.2.0` | `chipProbability` 取 0–1，默认 1 | 每块单独抽样，命中就削去一个上角。0 沿用 1.1.0 整砖，1 必切。仍占整砖尺寸，`variation` 仅管明暗 |
| `forge/tile@1.1.0` | `archVariation` 取 0–1，默认 0.8 | 瓦肩变宽或收拢，保留两边、拱顶和竖向厚度。偏离原曲线不超过拱高的 1/4 乘以该强度。`curve:0` 的平瓦无变化 |
| `forge/tree@1.1.0` | `crownJitter` 取 0–0.1，默认 0.08 | 冠缘各点上下位移最多为树高乘以该值。保留树干、树尖、半径和收冠比例 |

**单件与排列**　瓦和树的新字段设为 0 可还原 1.0.0 形状。实例种子由根种子、分支和路径派生。想控制造型同时保留位置，就改上述字段或单件 `edits`。改变散布规则种子还会重选位置。草沿用 `forge/grass@1.0.0` 的叶高与倾斜变化。

```sh
"$forge" show forge/brick@1.2.0 --example > out/chip.json
"$forge" build out/chip.json out/chip
"$forge" build examples/versions/seeded.json out/seeded
"$forge" find examples/versions/seeded.json --id wall/r0c0
```

[混合配方](../examples/versions/seeded.json) 在同一文件中用旧砖色错缝砌墙、青砖铺地、筒瓦搭接和树草散布。想单独修复一块缺角砖，可在副本根级加 `"edits":[{"id":"wall/r0c0","asset":"old","params":{"chipProbability":0}}]`，再构建到新目录。概率 0.5 不保证每墙恰好一半缺角。

**两处树一起升级，另一处留在原版**　对照[原稿](../examples/versions/trees.json)与[升级稿](../examples/versions/trees-upgraded.json)，唯一改动是 shared 的 source。west、east 共用新版算法，east 的橙色例外继续生效，control 锁定 1.0.0。两版都能冻结后独立重放。

```sh
for name in trees trees-upgraded; do
  "$forge" build "examples/versions/$name.json" "out/$name"
  "$forge" freeze "examples/versions/$name.json" > "out/$name.frozen.json"
  "$forge" build "out/$name.frozen.json" "out/$name-replay"
  cmp "out/$name/scene.obj" "out/$name-replay/scene.obj"
  cmp "out/$name/layout.json" "out/$name-replay/layout.json"
done
```

冻结保留版本、种子和例外。重放需要仍含该版本实现的工具。按完整 source 绑定的外部材质要显式配给新版本，沿用资产 ID 的绑定可保留。缺版本会报错，不能写 `@latest`。[三组 OBJ 实物与复验命令](verification.md#生成器实物对照)

## 按任务展开

**做曲面、换造型、控制远景成本**　从 `forge surface --example` 开始，`style` 在同一份配方上按区或单件生成造型和材质副本，`detail` 读取副本，按远近两档出包。见[四条命令串起三项能力、复用与实测](creator-upgrades.md)。

完整 `guide [FILE]` 查看项目和输入详情。现有项目的来源选择和重建见[结构与改稿入口](architecture.md)。

**第一次接手项目**　先用 [search](search.md) 查项目、规则和作者收录的版本。运行 `moon run cmd/forge --target native -- search 沿路`，按返回的 `next` 取可运行配方。搜 `search 海蓝坐垫` 可以找到上一位作者调过的餐椅。用 `place` 放入新场景，用 `borrow` 改当前选择，用 [adopt](adopt.md) 让整条规则今后也用这一版。多层资产要一起移动，在后续摆位写 [follow](layers.md) 共用前一条规则的位置。详见[跨场景使用](handoff.md)。

[大地图分层读取](atlas.md)用 `python3 scripts/atlas.py index PLAN NEW`，再用 overview NEW 或 query NEW --near X Z R，唯一命中可用 `edit NEW DRAFT --id ID --params @PATCH` 局部试改，`diff NEW DRAFT --local` 查同链净变化，`verify DRAFT FULL` 正式采用。改路或共享规则时用 impact 预判，`update NEW PLAN NEXT` 全局规划并复用未变分区，diff 可独立复核。用 `python3 scripts/atlas.py pack INDEX NEW [--reuse OLD]` 生成独立区包，草稿仍须 verify。

用 `mount` 看[沿曲线装配](mount.md)和单件改色短例，挂一批可用 `"stations":{"count":12}` 替换 at。用 `method-save FILE NAME@VERSION --about '{"tags":["沿线部件"]}'` 收录[可重算配方与区域方法](methods.md)，仅区域计划可用 `--freeze` 固定采样点。复制 methods 中对应文件到空项目，用 search 找到后 `method-use NAME@VERSION NEW [@PATCH]`。

**先搭地形和道路**　运行 `moon run cmd/forge --target native -- land --example` 取[整图规划输入](land.md)。起伏地面能自动采样，给道路两个端点可绕开禁区和保护对象。也能单独接管高度表、折线或跨区避让，[先查可用地和预检](intent.md)用 `land PLAN --space @FILE` 和 `land PLAN --preflight`。用 land.intent 指定必留和允许的退让，再用 `world-plan` 输出各区。

**按区域布置**　运行 `moon run cmd/forge --target native -- search 野外`，跟随 `next` 取[同一份树在山坡、河岸、街道的三种用法](regions.md)。只给矩形和资产可自动散布。要接管其中一批，用 `forge slots FILE BATCH` 把这一批展开成可编辑点位，其他批次保留规则。

**自己算位置**　运行 `forge slots --example`。用[带键点位](slots.md)传入任意算法的坐标和朝向，继续用项目资产、混排、跟随和局部编辑。

**跨区连续排布**　用 `forge world-plan --grid-example` 取自动分区示例，用 `forge locate WORLD --near X Z R` 只查附近。用 `forge world-plan --example` 取带 zones 的全路配方，`forge world-plan PLAN.json NEW` 输出[可独立构建的分区](world-plan.md)。

**续接精修**　普通配方或全局计划用 `try-edit PICK @PATCH WORK --brief DETAIL`，核对后 [accept WORK ORIGINAL_PACK NEW](accept.md)。用 `guide NEW` 查新选择和记录，脚本下次重建用 `rebuild NEW/record.json NEXT_INPUT OUT`。已有世界副本看 [world-preserve](preserve.md)。

**精修一个部件**　用 [扫掠与放样](sweep.md) 做可分材质的曲线截面。用 [keep](handoff.md#只带走一个-sdk-子件) 收录可独立重放的子件，拷贝该版本到另一项目的 shelf 后用 place。可选[装配与近远景检查](inspection.md)用实包查接触、像素与材质变化。

**改稿前后核验**　用 [world-diff PLAN NEXT_PLAN](land.md#两版计划有哪些物件换了位置) 查两份计划的物件进出与位移。运行 [world-audit](drift.md) 检查普通编辑是否移位、失效或换了对象。用 [observe 或 sightline](observation.md#判断是否漏载了可能挡住目标的区) 看分区时传 `--brief --world WORLD.json`，确认潜在遮挡区已加载。

![同一间咖啡馆。左图用白盒确定桌椅、吧台和过道，右图替换成实物并单独改变窗边坐垫的颜色](cafe-pair.png)

[咖啡馆](../examples/cafe.json) 只有 9 个顶层摆位。四组桌椅共用一种排法，靠窗一组加花瓶，左侧坐垫单独改黄。[电车街](../worlds/district/world.json) 把相同桌椅搬到街边，24 区只精修其中两区。每个场景用一份配方导出前后对照，上图由实际 OBJ 重建。详见[独立验收](independent-review.md)。

从[最小配方](agent-reference.md#从白盒到精修)上手。另见[检索与登记](discovery.md)、[白盒、精修和实时检查](refinement.md)、[写自己的生成器](authoring.md)及[分区流程](world.md)。旧版[星盘、灯具和路段](workflow.md)仍可使用。[旅行箱](../examples/luggage.json) 展示共享造型和单件材质。[双岸街区验收](game-review.md)记录了更大规模的布局和检查器实测。

## 从海边小镇到雪山观测站

[莓铃湾四稿](../studies/tide/README.md)从海岸线、街道到灯塔与露台。打开[离线回顾页](../scripts/journey/README.md)能沿街看、按住对照上一稿、点中模型留下建议。没有手记也能继续。入口的一棵树只修矮后，走近反而更挡视线。见[八个机位的失败与修正](../studies/tide/lesson.md)。

[冬至岭](../studies/transfer/README.md)从空地起步，单独取走海湾的桥和风车叶轮，把星盘用作穹顶转台、太阳仪底座与钟面。它可以先于小镇独立生成。[创作流程](creation.md)说明工具与作者分别负责什么。[复用与耗时实测](creation-review.md)区分旧资产引用、同场共享和首次创作。

## 从本地参考试几种摆法

[市集街区](options.md)取两张参考图局部的颜色，用灰度规划图控制摊位。`focus-options` 从原场景一次生成多套可继续编辑的候选。程序读 index.json，人可以看同机位的 OBJ 对照图。无图时直接提交参数、规则或替换请求。项目可继续用自己的代码决定布局和选稿。

![市集的两个颜色参考、一张规划图和原稿与三种候选](market-options.png)

## 从玩家视角查遮挡

用[观察器](observation.md)读取一个或多个分区的实时包，按像素找出实例，或从看不清的地标反查遮挡物。市集样例自动试调棚高。入口招牌可见像素从 65 增至 896，黄柜台和其他实例保持原样。再从台阶看却有退步。用 `sightline.py` 按机位检查，保留不确定的结果。只取数字可省去出图。

## 先看一间店，再看一个区

```sh
moon build --target native --debug
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
mkdir -p out
"$forge" list 桌椅
"$forge" show cafe:window@1 --brief
"$forge" build examples/cafe.json out/cafe-base --draft
"$forge" build examples/cafe.json out/cafe
"$forge" find examples/cafe.json --id tables/r1c0/left/seat
"$forge" overview worlds/district/world.json
"$forge" world-build worlds/district/world.json out/street east0
```

`--draft` 保留原摆位，省去 `refine` 指定的替换。去掉这个开关即可应用精修。精确查找返回生效的 `params` 和只含显式覆盖的 `edit.params`。想看两版实时场景，按[检查页步骤](refinement.md#打开本地检查页)生成四个离线 HTML。

要只精修一片区域，给一类摆位指定中心和半径。[按范围精修](refinement.md#按范围精修)用一条规则从 64 个摆位中选出 4 个，逐个指定的例外优先。

## 只取一件模型

接上一步运行。第二只箱子有独立的红漆和锁扣颜色。把箱身改蓝，增加倒角和锁扣的细分，检查后生成保留两只箱子的配方副本。

```sh
"$forge" focus examples/luggage.json pair/r0c1 out/one-case &&
printf '%s\n' '{"body":{"color":[28,100,140],"segments":3},"boss":{"sides":24}}' > out/one-case/edit.json &&
"$forge" focus-preview out/one-case boss &&
"$forge" focus-apply out/one-case &&
"$forge" build out/one-case/result.json out/one-case/full
```

![同一只箱子，左为原件，右为局部调整颜色和细分后的模型](focus-pair.png)

`base/` 和 `preview/` 都只含选中模型。可以反复改 `edit.json` 并预览。工作集用新目录，应用时拒绝覆盖已有文件。世界中改一件用 `world-focus WORLD ZONE ID WORK`。见[四视角检查、单杯示例和保存规则](focus.md)。改动会牵动旁边的部件时，用 [`focus-scope WORK`](focus.md#修改前检查联动) 先查哪些部件变了，再决定是否扩大检查范围。

## 试换一件再决定复用

已精修好一件时，用 [take 和 reuse](reuse.md) 提取本轮修改、已有覆盖或整件外观，一次试给多个目标，保留冲突和原件。

[仪表面板改稿](review.md)从精确查询追到原摆位，只替换中间的旋钮。用 `focus-review` 查看单件和整场成本，保留参考意图与相机，再从选中的轮次生成副本。外部脚本重新生成普通配方后可用 `reapply` 检查并迁移稳定 ID 的显式覆盖。

![同机位重建的两版仪表面板，右图中间换用了带刻线的旋钮](dial-pair.png)

只需要点位、稳定配色或避让时，参考[装运线与成团堆场](variation.md)。同一批矩形资产可等距排布或成团散布，保留局部精修。

## 按区建造与精修

```sh
moon build --target native --debug
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
"$forge" world worlds/avenue.json out/avenue
"$forge" world-find worlds/avenue.json b02 lights/mark1/shaft
"$forge" world-pack worlds/avenue.json out/rt b00
"$forge" list 倒角
"$forge" show atelier:trunk@1
"$forge" pack examples/luggage.json out/rt-case worlds/lacquer.json
```

全图布局在 out/avenue/index.json。单区实时包在 out/rt/pack-b00.json。行李样例在 out/rt-case/pack.json。需要宿主读取清单和 meshes 目录。外部模型由宿主按键加载，当前仓库未捆绑游戏引擎。

统一修改前可用 [`world-impact WORLD ID FIELD JSON`](world.md#先试一项共享参数) 试算。区分资产表变化、真正改动的实例和保留下来的字段例外。

## 找到并复用已有能力

不知道区键时先用 `"$forge" locate worlds/district/world.json 招牌 --limit 2` 跨区分页。用 `"$forge" locate worlds/district/world.json 招牌 --zone east0` 看现场的四块招牌及其编辑状态。按人类名称逐级查找、翻页或精查，见[定位实例](discovery.md#先查现场)。从一个中文地点名定位、试改、采用和核对带样式的包，见[四步改色](discovery.md#四步改色)。

以下命令接着上一步运行。先看组合和预设，再查看生成器或规则。查询结果与实际校验共用参数定义。

```sh
moon run cmd/forge --target native -- list pair
moon run cmd/forge --target native -- show paths:panel@1
moon run cmd/forge --target native -- build examples/promenade.json out/promenade
moon run cmd/forge --target native -- find examples/orrery.json /planet
moon run cmd/forge --target native -- freeze examples/orrery-edited.json > out/locked.json
moon run cmd/forge --target native -- build out/locked.json out/clock
moon run cmd/forge --target native -- list 砌墙
moon run cmd/forge --target native -- show forge/pave@1.0.0
moon run cmd/forge --target native -- check examples/courtyard.json
moon run cmd/forge --target native -- layout examples/vegetation-external.json out/trees
moon run cmd/forge --target native -- yard 7.2 > out/wider.json
moon run cmd/forge --target native -- check out/wider.json
```

`check` 在内存中生成并检查网格，打印包围盒和数量。`layout` 跳过网格，可直接使用外部资源。示例植被分支有 3 棵树、155 丛草。`yard` 把根据院宽派生的新配方打印到标准输出，7.2 米的示例有 1,970 个节点。

| 想验证的行为 | 从这里开始 |
| --- | --- |
| 24 × 12 × 6 厘米单砖，按整块铺地 | [单砖](../examples/paving.json) 和 [同尺寸外部模型](../examples/external.json) |
| 两块砖拼成方块，交替旋转 | [双砖编织纹](../examples/weave.json) |
| 只改变上沿色，保留旧配方 | [显式改用砖 1.1.0](../examples/upgrade.json) 与 [原版 1.0.0](../examples/paving.json) |
| 共享青砖、局部红砖、单独改树冠 | [完整小院](../examples/courtyard.json) 和 [地基派生计算](../courtyard/yard.mbt) |
| 同一组位置换成游戏里的树 | [内置植被](../examples/vegetation.json) 和 [外部树](../examples/vegetation-external.json) |

## 复跑首版联合验收

在仓库根目录运行 `python3 scripts/delivery_test.py --keep out/joint --repeat 5`，选择已存在的父目录和未使用的输出名。在[观察器环境](observation.md)可追加 `--observe`，对原稿、换形、再改色的实包用同一机位复查。

查看输出中的 `cost.json` 核对短回包字节、声明长度、接手命令、读区和打包次数及耗时中位数。逐件与批量的 OBJ 在 `single/` 和 `many/`。从 `approved/plan.json` 继续改三区计划，从 `recipient/retouched/result.json` 继续改新项目。全量与复用实包分别见 `full0/`、`incremental0/`。复用仍核验整份快照，详见[大图复跑和边界](atlas.md)。

## 从 MoonBit 调用

根包提供几何、随机、登记和部件类型。项目开发使用 [project.catalog()](../project/catalog.mbt) 注册新部件和规则，与 CLI 共用入口。以下是仅需基础库的用法。`library` 登记生成器和规则，`recipe` 负责校验、布局和导出，`courtyard` 是示例项目。在引用此模块的包中导入 `vivaciel/moon_asset_forge/library` 和 `vivaciel/moon_asset_forge/recipe`。以下函数接收已解析的独立配方。跨配方 ref 先用 Project.expand 展开，见[项目索引](../recipe/project.mbt)。

```moonbit
fn layout(data : Json) -> Json raise {
  let scene = @recipe.build(data, @library.catalog())
  scene.layout()
}
```

需要网格时调用 `scene.mesh()`，再交给 `@recipe.export_obj`。在其他模块中执行 `moon add vivaciel/moon_asset_forge@0.2.2` 引入 [0.2.2](https://mooncakes.io/docs/vivaciel/moon_asset_forge@0.2.2)。在调用包的 moon.pkg 导入上述两个包，另加 `vivaciel/moon_asset_forge/courtyard` 即可传入 `@courtyard.recipe(7.2)`。项目索引相对当前工作目录查找。SDK 的 wasm-gc 使用范围见[后端与文件系统](verification.md#后端与文件系统)。另见[扩展测试](../tests/extension_test.mbt)、[使用指南](../SKILL.md)、[设计说明](design.md)和[验收表](release-plan.md)。
