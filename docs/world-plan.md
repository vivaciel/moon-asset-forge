# 先按全路排布，再按区交付

准备一个普通配方，在顶层另加 `zones`。可选下面的自动划区对象，或用数组明确每一区。数组中每区写 `id`、`width`、`depth`，可选 `position`、`yaw`、`scale`。这份源计划不写区模板路径。命令会生成新的[普通世界与模板](world.md)。最小例子只引用已编译的资产和规则。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
d=$(mktemp -d)
"$forge" world-plan --example > "$d/input.json"
"$forge" world-plan "$d/input.json" "$d/v1"
"$forge" world "$d/v1/world.json" "$d/layout"
"$forge" world-find "$d/v1/world.json" east --id lights/mark2
"$forge" world-build "$d/v1/world.json" "$d/one" east
"$forge" world-pack "$d/v1/world.json" "$d/pack" east
```

例子沿 12 米中心线从 1.5 米开始，每 3 米取一个槽，两层共 8 件。东区第一个主件仍叫 lights/mark2。若从项目选资产，先用 `search 沿路`、`search 路灯` 查规则和组合。在任意新目录执行时，需要提供所用项目引用及其依赖。

## 地形与跨区避让

顶层另加 `land` 时，先在统一坐标系内[采样地面、选路并检查跨批次占地](land.md)，再自动划区。通过的摆位保留原键，跟随层一起处理。每区多一件地表，`land.json` 单列保留的主件数量和跳过原因。不写 `land` 时沿用原有布局。

## 先定摆位，后定加载区

`forge world-plan --grid-example` 使用同一条道路，顶层写 `"zones":{"width":12,"depth":4,"columns":3,"rows":1}`。宽深是总范围，`position` 是可选的起点坐标，默认为 [0,0,0]。列沿 +X，行沿 +Z。区键从 `r0c0` 起按行编号。若需要旋转、缩放、空洞或固定区界，直接用原有数组。

先计算所有主件和跟随件的实际槽位及预留占地，再沿 Z 划行，逐行沿 X 划列。切线可在均分点两侧半格内移到空隙，距离相同时选较小坐标。切不开会尝试先列后行。该例若硬切在 4 米和 8 米会穿过灯具预留，自动切线落在 3.5 米和 8.5 米。物件原位保留，只采样一次。区界可能随布局变动。两种切法都失败时报告占用范围和物件，减少行列、拆长件或给定区界后重试。

[不同风景区](regions.md)用独立批次，共用资产。想让脚本接管一批，`forge slots PLAN BATCH` 会保留顶层 zones 和其他批次。改完用新目录生成。需要带走已采用的单件精修时用 [accept 与 rebuild](accept.md)，这两步仍校验完整计划。

`forge locate WORLD --near X Z R` 只读与圆相交的区，再按世界坐标中锚点的水平距离筛选。R 为非负米数。结果的 `scale` 和 `rotation` 是合成后的等比缩放和 XYZW 四元数。可结合 `--batch`、关键词或 `--id`，先过滤再分页。`scannedZones` 是查过的区数，`matchedZones` 是有结果的区数。普通配方、指定 `--zone` 的世界也能过滤。SDK 查询字段为 `"near":[x,z,r]`。不检查几何相交、遮挡或可达性。复用保存的选择时重查原搜索范围，远处未读模板的错误不会在本次查询暴露。

## 原稿与生成物

要同时保存邻区、道路接触与各批次的规则和资产依赖，使用 [world-plan PLAN NEW --snapshot](atlas.md#无-python-读取规划结果)。普通 world-plan 跳过这份索引。

- `plan.json` 保存输入的 JSON 内容。要修改道路、分区、种子或让精修随全局键一起重新分区，改这份输入的副本，再对新目录运行 world-plan。全局 edits 填完整路径和资产，例子在 lights/mark2 上改色。
- `slots.json` 的 slots 按主层及跟随层记录每个根的区键、完整 id、batch、key、实际资产、派生种子、世界姿态和 rule 或 follow。按 batch 在原稿 scene 查空间和参数。命令的 positions 只计主槽，roots 包含跟随层，instances 再计子件。stdout 只显示前三条规划警告。
- `world.json` 保存区变换、实际模板路径和按区分配的普通 edits。`zones/区键.json` 将主层规则的结果保存成[局部 slots](slots.md)，保留原有 mix、follow、override、资产与项目 ref。用原有 world、world-pack、locate、world-focus 操作。单区导出只需本区模板及相关依赖。要跨项目独立重放，仍需冻结所用模板和保留实现版本。
- 生成的新世界可继续局部改稿。后续在分区副本上的编辑不会自动回写原计划，采用时可用 [world-preserve](preserve.md) 留下可重放记录，在重新分区后的计划上按全局键和世界姿态回验。输出只写到新目录。输入和回验失败时不会生成候选目录，磁盘中断可能留下不完整文件，以最后写入的 world.json 为入口。

## 坐标与稳定性

- 米制、右手系、+Y 向上。位置在世界中定义。顶层支持普通规则、显式 slots 和同级前序 [follow](layers.md)。单件可用只有一个槽的数组。计划不直接接受 refine 或区内另写 edits，生成后可用原有分区精修功能。组合内部可照常嵌套。
- studio/along@1 按三维折线弧长 `start + i × spacing` 取 mark0、mark1 等，局部 −Z 沿切线，折角用出段，side 沿局部 +X。includeEnd 仅控制恰好落在终点的槽。间距和偏移在源局部坐标中，整体缩放也会缩放这些距离。先确定源槽位置，再一次合成跟随层偏移。
- 归属以主槽锚点落入唯一的区为准，跟随层及其后代同区。沿用矩形区、90° 整数倍 yaw、正统一缩放和现有边界检查。锚点落在空洞、恰好落在两区共享边、预留或实体跨界时拒绝。检查的是采样结果与占地，未放物件的路段不要求连续覆盖。不会裁切、自动挪动或替作者避让。外部模型的实际轮廓仍须宿主检查。
- 模板的 `seedScope:"shared"` 表示保持模板种子，跳过按区派生的步骤。默认旧模板仍使用区种子。生成后的模板种子来自计划 seed，单独改输出清单 seed 不会重抽这些槽。改区界、换区顺序或换区键不改变路径与随机分支。跨区时调用 world-find 等仍需新属区。改变起点、路径或步距可能让同一路径键移动。改批次 ID、槽键或种子可能改变随机结果。换选型或删槽可能使 edits 失效。
- MoonBit 用 `project.world_plan(input, book)`。WorldPlan.world 是清单，recipes 按相对文件名取，slots 是世界根记录。自写规则仍注册在 Catalog。只执行一次顶层布局，分配时不生成子树。每区分别从世界姿态和局部姿态重建，核对实际层级、身份、种子、参数、占地和世界变换，全程不请求网格。两次构建都要求算法可重复。

## 预算与复测

单次布局调用或一批外部 slots 最多 20,000 个位置。过长可分多条调用或降低密度。世界计划在内存保留槽表与分区输出，所有顶层根含跟随层共限 200,000，超过需分计划。每区独立执行 20,000 节点和原有调用预算，超限要减密或拆区。区数上限 4,096。手写区界时归属检查逐槽遍历区，自动划区时通过切线查归属，清单仍校验区间是否重叠。OBJ 和实时网格另按原导出预算检查。

`python3 scripts/world_plan_test.py --keep 新目录` 包含 888 米道路实验。重启 24 次的旧法得到 144 组，23 个间隔为 7 米。全路法得到 148 组，147 个间隔全为 6 米。把 407 米区界移到 414 米，灯杆仍在 428.5 米，独立沿侧向偏移 0.85 米的双砖仍与灯共用槽。另测四区合计 21,600 个节点成功，集中到单区时拒绝。SDK 验证见 [world_test.mbt](../tests/world_test.mbt)。


`python3 scripts/grid_test.py` 实测 128 区、512 个混选商铺、67,458 个节点。近距离搜索只读 1 区，扩大半径命中两区的 4 个商铺。移除远区模板，近查仍成功，移到缺失区查询会报错。另测单灯改色、保留其余 7 件和 3 区改 2 区后重放。自写规则及旋转区测试见 [grid_test.mbt](../tests/grid_test.mbt)。
