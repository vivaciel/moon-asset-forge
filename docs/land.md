# 地形、道路和跨区避让

先确定整张地图的范围，再在同一个坐标系内铺地、选路、筛选摆位，最后才划加载区。相邻风景区可以共用一条路。只在全局计划中加 `land` 才启用这些步骤，以前的配方仍按原方式运行。

| 要做什么 | 选现成做法 | 交给自己的算法 |
| --- | --- | --- |
| 地形 | `terrain` 选 `flat` 平地或 `hills` 起伏 | 用二维顶点高度数组替换 `terrain`，可从自动结果开始修 |
| 草地 | 在 `land` 写 `"grass":true` 铺满可用地面，自动让开道路、禁区、贴地水面和地基 | [画几格](#只画草地范围)指定哪块留空，也能继续手摆树、花和草丛 |
| 道路 | 给两个端点，按整条路宽绕开禁区、保护对象和超限坡面 | 传 `mode: "line"` 和自己的折线，工具检查并铺到地表 |
| 跨区避让 | `skip` 保留优先项，跳过冲突项。要逐个解决可选 `error` | 读 `--candidates` 的实际占地，用 `omit` 指定舍弃的键。需要自己完全决定间距时显式选 `off` |
| 物件摆位 | [随机林地或规则格心](regions.md)，自动贴地 | [slots](slots.md) 可只接管一批，`absolute` 指定哪些批次已经给出了世界高度 |

建模前可[问空地、预检冲突并指定退让顺序](intent.md)。`land PLAN --status blocked` 直接找阻断项。

## 跑通一次

在仓库根目录运行。示例只有一份树资产。两批野外树与一个指定树池共用起伏地面，路中间有禁区。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
d=$(mktemp -d)
"$forge" land --example > "$d/source.json"
"$forge" overview "$d/source.json"
"$forge" land "$d/source.json" --candidates > "$d/candidates.json"
"$forge" world-plan "$d/source.json" "$d/v1"
"$forge" world-build "$d/v1/world.json" "$d/mesh" r0c0
"$forge" locate "$d/v1/world.json" --batch avenue --near 16 14 0.1
```

`overview` 只显示保留数、跳过数和前三处冲突。完整结果在 `v1/land.json`。每个 `skipped` 条目给出主件 ID 和首个阻挡原因，包括道路、禁区、其他主件或作者明确写的 `omit`。同一主件的跟随层一起移动或跳过。每个加载区额外生成一件 `terrain/区键`，所以 `world-plan` 的位置计数含地面，`land.json` 的保留数只计物件主槽。地形切片随区界改变。地形的长期修改保存在源高度表或生成脚本中。

只要平地和自动避让时，在已有的[网格分区计划](world-plan.md)顶层写 `"land":{}`。也可以从下面的完整空地开始，逐步加 `assets` 和 `scene`。

```json
{
  "format":1, "seed":7, "assets":[], "scene":[],
  "zones":{"width":80,"depth":40,"columns":4,"rows":2},
  "land":{"terrain":"hills","roads":[{"id":"main","points":[[1,21],[79,21]]}]}
}
```

## 只画草地范围

从空白开始可用 `forge search 铺满草地 --out 草坪.json --preview`。改完单区计划，跑 `forge build 草坪.json 二稿 --preview` 就能再看。多区计划仍用 `world-plan` 选区导出。

已有全局计划，只需写 `"land":{"grass":true}`。已摆好的水面、台基和桥墩无需再画遮罩。挪动它们后，重跑 `world-plan` 会按新位置铺草。想额外留一块土，将 `true` 换成灰度格。下面用 8 格画一片起伏的草地，空出右上和左下靠中的两格。和上面一样用 `world-plan`，再用 `world-pack` 或 `world-build` 导出。

```json
{
  "format":1, "seed":811, "assets":[], "scene":[],
  "zones":{"width":14,"depth":10,"rows":1,"columns":1,"position":[-7,0,-5]},
  "land":{"terrain":"hills","step":0.5,"relief":0.95,
          "grass":[[255,255,255,0],[255,0,255,255]],
          "roads":[{"id":"path","points":[[-6,-4],[1,-1],[6,3]]}]}
}
```

- 遮罩铺在整张地图上，列沿 +X，行沿 +Z。`255` 铺草，`0` 留土，中间值按灰度 / 255 决定每个地格是否长草。按地格中心取样，每边最多 128 格且不能超过地形分辨率。想画小块可减小 `step`。`land FILE --point X Z` 会返回该点是否允许铺草（`grass`）。省略或设为 `false` 保持原地面。
- 铺草在选路、物件避让和分区之后，复用 `forge/grass@1.1.0`，保留 `groundGrass` 作为资产名和批次名。道路、`blocks` 总是留空。树冠下、架空平台下和水面以上的干岸可以长草。草块沿地形埋根，坡上改用更紧凑的草丛，贴近边界时缩小。极窄地块可能只有地面色。
- 按已放置的实体和草叶可达高度避让，组合逐件算，跳过的物件不占地。支持直立砖块、白盒、圆角盒、等截面实心直柱和沿竖直方向挤出的水平轮廓。水面用有厚度的实体，底部延伸到水底即可。悬得比草高的薄片视作架空。预览时才指定的水材质、外部网格和任意曲面没有可用的实体边界，这些区域仍可用灰度格留空。仍可手摆水草或墙缝草。
- 草丛会进入 OBJ、网格包和分区模板，可按 ID 精修。它们不参加主件冲突计算，计入每区节点及导出预算。整图不超过 256 平方米时，平缓地面每平方米约 10 块，陡坡约 40 丛。更大的地图复用单段草叶，分别约 6 块和 23 丛。大地图建议先划分加载区，若整图超过采样或总量预算，再拆成多张计划。

## 只查一件或一个地点

```sh
"$forge" land "$d/source.json" --id avenue/gate
"$forge" land "$d/source.json" --near 16 7 10 --batch west --skipped --limit 2
"$forge" land "$d/source.json" --point 16 14
```

- `--id` 用主槽完整键，已过滤对象仍能查。查世界 XZ 锚点半径用 `--near X Z R`，可叠加主批次 `--batch` 和仅查跳过的 `--skipped`。按避让优先级列出 `candidates`，看 `total`、`remaining` 和 `nextOffset`，下一页加 `--offset N`。默认 5 项，`--limit` 可取 1–100。
- `world` 含贴地，`bounds` 是主件和跟随层的合并占地。即使锚点所在格没有路，计入 `gap` 后也可能碰路。看首个 `blockedBy` 和 `blockingBounds`，后者是阻挡物占地或发生冲突的一个地格。手动 omit 没有阻挡范围。
- 单独用 `--point X Z` 查世界地面高度、落点三角面坡度 `grade`、两面最大坡度 `maxCellGrade` 与地格覆盖 `obstacle`。坡度为升高量与水平距离之比。格界取正方向一侧，最外缘取末格，对角线取格内 X 比例不小于 Z 比例的一面。道路交叉时显示最后铺的路。
- MoonBit 用 `project.query_land(input, {"near":[16,7,10],"batch":"west","skipped":true,"limit":2}, book)`，单查用 `{"id":"avenue/gate"}` 或 `{"point":[16,14]}`。仍全局采样与选路，查候选还会计算全局避让。只为当页构造候选 JSON，未跑分区或精修回放。128 区实测完整候选 7,411,634 字节，查一个被路阻挡的主槽 720 字节。

## 在已有物件旁找空位

要在第一栋房旁边隔两米再放一栋，用 `land PLAN --space '{"beside":"homes/a","gap":2}'`。把 `homes/a` 换成已落位的主槽键。工具从主件、预留和跟随层的实际占地取尺寸，包含旋转、缩放、移动和成功的退让。在前面的树池示例里也能这样查。

```sh
"$forge" land "$d/source.json" --space '{"beside":"avenue/gate"}'
"$forge" land "$d/source.json" --space '{"beside":"avenue/gate","size":[0.5,0.5],"gap":0.5}'
```

第一条按相同占地向世界 `-X`、`+X`、`-Z`、`+Z` 各试一次。示例中只有 `+Z` 可用。看 `fits` 和 `blockedBy` 选一侧。间距 `gap` 从占地边缘量起，对其他障碍也生效，默认沿用 `land.gap`，不能小于它。

- 省略 `size` 时，`positionKind` 是 `anchor`。沿用同款主件、预留与跟随关系，保留 `referencePose` 的旋转、缩放及原批次的 `absolute` 设置。可用项的 `slotPosition` 是贴地前的世界锚点，可写入没有额外变换的槽位。示例为 `[16,0,15.29]`。使用额外变换的批次时，先转换到它的局部坐标。
- 给出 `size:[宽,深]` 时，`positionKind` 是 `center`。试放的是新矩形，单位为米，锚点在底面中心。两种情况下 `point` 都是矩形中心的 XZ，`position` 是预期世界落点。贴地锚点越出地形时 Y 为 `null`。

`beside` 只和 `size`、`gap` 搭配。四个候选独立检查，不会修改源计划。采用后仍需跑 `world-plan` 核对分区、先后次序、已有编辑和新槽位的实际占地。

## 只接管想改的部分

以下命令接着用前面的临时目录。让工具先算一版，把一个地形顶点抬高半米，给道路换一条折线，再让脚本额外留出一个空位。也可只复制展开结果中的 `terrain` 或某一条路到源计划，保持其他步骤自动求值。

```sh
"$forge" land "$d/source.json" --expand > "$d/editable.json"
python3 - "$d" <<'PY'
from pathlib import Path
import json, sys
d = Path(sys.argv[1])
source = json.loads((d / "editable.json").read_text())
land = source["land"]
land["terrain"][1][2] += 0.5
land["roads"][0]["points"] = [[1,7],[9,7],[9,3],[23,3],[23,7],[31,7]]
land["omit"] = ["west/r0c0"]
(d / "edited.json").write_text(json.dumps(source))
PY
"$forge" world-plan "$d/edited.json" "$d/v2"
"$forge" world-pack "$d/v2/world.json" "$d/pack" r0c0
```

`--expand` 得到完整源计划的副本，里面的高度和路线都已显式化，植物分布规则仍可改。多格路径输出经过的格心。若想让道路随新地形重新选择，保留原始两端点和自动模式。完整数组可能很大，建议重定向到新文件让脚本处理。

`--candidates` 返回按优先级排列的主件，每项含 `id`、`asset`、世界姿态 `world`、含预留与跟随层的水平范围 `bounds` 和 `blockedBy`。可以自己排序、检测圆形或多边形碰撞，输出要舍弃的主件完整 ID 到 `land.omit`。只想额外禁种时保留默认避让。选择 `avoid: "off"` 后，物件与道路、禁区、其他物件之间的避让全归调用者，预留、ID、失效编辑、分区边界和预算检查仍生效。候选查询在分区及完整实例回放之前结束，最终以 `world-plan` 成功为准。

MoonBit 调用同一组 API。用 `project.expand_land(input, book)` 取可改的源，用 `project.land_candidates(input, book)` 查候选，最终交给 `project.world_plan(input, book)`。需要独立取样时可用 [Surface](../library/land/surface.mbt) 的 `height(x,z)`。可编译示例见 [land_test.mbt](../tests/land_test.mbt)。

## 参数和边界

- `zones` 采用矩形网格对象，`position` 为世界起点，单位米。地形和道路合用固定分辨率，加载区行列数独立。开启 `land` 时为地面保留 `terrain` 这个资产名和摆位名。每区只携带自己的高度样本，跨界三角形按实际区界裁切。
- `step` 默认 2 米，按宽和深分别向上取整格数。`hills` 的 `relief` 默认 3 米。自带高度表时去掉这两个字段，列沿 +X，行沿 +Z，数值相对起点 Y，单位米，范围 −4000 到 4000。一个格子由四个相邻顶点决定。每轴最多 2048 格，全局最多 262,144 格。还需满足[每区节点及导出预算](world-plan.md)。
- 物件保持竖直，主锚点沿 Y 贴到同一三角面，原 Y 作为额外高度偏移。`absolute` 是使用绝对世界 Y 的主批次 ID 列表。跟随层保留与主件的相对姿态。大建筑不会自动削平山坡，桥、洞穴、悬挑和多层道路需另建部件。
- 道路 `points` 为世界 `[x,z]` 数组。两个端点默认 `auto`，多个控制点默认 `line`。路径对齐地格，自动模式先尝试直连，受阻后找上下左右连通的最少格数路径。多条路允许交叉。`width` 单位米，默认一格，向上覆盖到足够宽的奇数格。斜路会有阶梯，减小 `step` 可细化。路面与地形共用三角面，可用 `color` 和 `roadColor` 改顶点色。没有生成导航网格。
- `maxGrade` 可选，按每格两个三角面中较大的坡度筛选。0.2 表示每水平 1 米最多升高 0.2 米。起终点放不下整条路宽、没有可行路线或自写折线穿越禁区都会报错。
- `blocks` 是世界坐标矩形列表，每项为 `[最小X,最小Z,最大X,最大Z]`，覆盖相交的地格。`protect` 中的主批次优先，自动选路也避开它们。保护对象相互冲突时拒绝。其他物件按源顺序判断，`gap` 为非负净距，默认 0 米。按声明的占地或预留在 XZ 平面取轴对齐包围框，旋转物件和圆形物件可能被保守地多留空间。不同高度仍会相互阻挡。
- 修改道路、地面或优先级后，已编辑目标被剔除会触发失效检查。换加载区但保留同一棵树时，按 [accept 与 rebuild](accept.md) 继续。仅地面升降可显式选择 [rebuild --follow-ground](accept.md#地面升降后继续编辑)。已保存的精修不会自动转给附近另一棵树。

## 回归

`python3 scripts/land_test.py` 从 4 份区内 OBJ 还原世界三角面，核对 512 平方米地面、72 平方米路面、区界顶点高度和物件落点。另测脚本改选另一侧的物件、严格冲突、无路可走和 4 区改 2 区后的单件精修。128 区压力测试复用原散布输入，24,648 个候选跳过 681 个，保留的 23,967 件逐项核对 XZ、朝向、缩放、资产和种子。此处测的是离线工具。

## 把已收录的单件放进地形

`forge place small@1 src.json NEW '{"id":"added","position":[2,0,13]}'` 把当前项目 shelf 的版本放到主槽 `added/one`。输入是全局计划，结果用 `world-plan NEW/result.json NEXT` 继续。已有样式时传 `--style FILE`。按世界 XZ 采样，Y 默认是额外高度。若要固定世界高度，在放置参数加 `"absolute":true`，工具会将新批次列入 `land.absolute`。高度不会绕过水平避让。

按完整键核对已有摆位、世界姿态、种子、资产与所属区，并检查目标区实际包的旧实例和网格。插入会被过滤或令自动区界移动时拒绝，保留输入。换到空地或远离区界，确需重划请先在新计划调整分区后再放置。该操作沿用 [place](handoff.md) 的复用范围，不会继承旧采用目录的历史。可用已有记录对新计划运行 [rebuild](accept.md)。

## 只修正一个主槽

全局计划不需要先展开 slots。下面是两个独立操作，沿用原输入和完整主槽键。

- 在计划顶层添加 `"moves":[{"id":"test2/r67c4","offset":[0,0,-0.5]}]`，把该主槽沿世界 Z 负向平移半米。也可将 offset 换成 `"position":[530,0,270]` 指定精确位置。手动和规则生成的主槽都适用，计划没有 land 也能用。
- 把完整键加进 `land.protect`，例如 `"protect":["test2/r67c4"]`。与整批保护同优先级，自动道路避开主件、跟随层和间距，手画路线冲突仍报错。保护可能改变整条路线。用 `land PLAN --id BATCH/KEY` 看保护、修正和冲突，用 `world-plan PLAN NEW` 核对跳过数与旧编辑。

先正常生成全部槽和选型，再按世界坐标修正。position 替换生成的锚点，offset 相加，跟随层一起平移，键、朝向、缩放、资产与种子不重抽。随后计算联合预留、选路、贴地、避让和分区。两个向量的 Y 都用于贴地前，非 absolute 主槽最终高度为修正后的 Y 加新 XZ 的地面高度。保留 moves 再导出整批 slots 时，修正仍只应用一次。用 trace 查成功放入的主件或跟随层，回包会给出对应的 move。

撤回时删除相应数组项。可以只复制这些项给同键的下一版计划。若规则换了键、改了键的含义，务必重查。缺失或重复键、跟随键、同时传 position 和 offset、越界、修正件会被跳过时拒绝生成。规则变密时 offset 跟着新位置计算，position 继续锁在指定点。使用 `avoid: "off"` 时仍由作者负责物件碰撞。没有 land 的计划只执行原有布局、预留与边界校验。

实测 128 区，`test2/r67c4` 原先被公路过滤。平移后恢复，原有 23,967 条物件摆位记录逐项相同。另一分支只保护它，改道后旧位置退出 114 个、新增 97 个，交集逐项相同。若新路线筛掉已精修的目标，会报告失效键与阻挡者。随修正移动的已有编辑会出现在警告中。复验运行 `python3 scripts/land_test.py`。

## 两版计划有哪些物件换了位置

`forge world-diff BEFORE_PLAN AFTER_PLAN` 的输入是两份全局计划（可直接传生成目录中的 plan.json）。MoonBit 用 `project.diff_plans(before, after, book)`。两份都用当前项目依赖重新规划、校验分区和回放。输入失效会报错。此命令不读缓存的 slots.json，也不生成网格。另用 [world-audit](drift.md) 查已生成的两份世界中的精修。

- 按完整键比较顶层摆位，每个跟随层独立计数，`followers` 给出前后数量。排除自动地面切片，数量见 `terrainExcluded`。
- `added` 和 `removed` 表示新增和退出。`addedReasons` 看旧版为何被挡，`removedReasons` 看新版。各列前三种首个阻挡原因及其数量，`otherReasons` 是未列出的原因种数，无避让记录记为 unknown。每类附前两个键，可用 land --id 或 trace 继续查。
- 两版共有的键分成三类。世界姿态、资产名或直接来源、种子或跟随源有变化的计入 `changed`，细分为 `moved`、`assetChanged`、`seedChanged`、`layerChanged`，可重叠。其余只换区计入 `zoneOnly`，同区计入 `samePlacement`。这只核对摆位，不判断后代、参数、网格、材质和最终可见性。

## 地形接缝与精度

世界原点较大，或分区边界恰好压在地格边或三角形对角线上时，裁剪会按浮点舍入范围对齐交点。不会用统一的平方米阈值删面。自动切片在需要时携带角点误差范围 `cornerTolerance`。旧切片仍能读取，只有从原计划重新执行 `world-plan` 才能补全世界原点参与的边界判断。修正后受影响区的局部参数、网格及原型键可能改变，建议重新生成实包。若旧目录与新规划模板不符，请保留旧版，使用采用记录在新计划重建。

`python3 scripts/tile_test.py` 按实际 OBJ 与 pack 复算投影面积，覆盖负坐标、大原点、毫米级分区、对角线交点和真实微小裁切。用双精度核验，宿主转成单精度后仍需选择合适的局部原点。
