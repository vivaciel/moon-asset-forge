# 接手速查

[首次安装](../README.md#第一次运行) · [设置 forge 路径](../SKILL.md#先拿下一步) · [按需查用法](agent-reference.md)

文中的 `forge` 指[短入口](../SKILL.md#先拿下一步)设置的 `"$forge"`。在自己的项目目录工作，每次用新输出名。已有草稿、配方、OBJ 或输出目录，先用 `forge guide --short 路径`。

## 从几笔轮廓到局部细化

`forge search 自由起形 --out 灯.json` 保存下面这份草稿。也可以直接写。灯杆末点决定灯罩的位置。

```json
{"parts":{
  "灯杆":{"path":[[0,0],[0,1],[0.55,1.3],[0.7,1]],"smooth":true,"width":0.05,"color":[71,88,113]},
  "灯罩":{"at":"灯杆.end","pin":"top","profile":[[0,1],[1,0.35]],"radius":0.26,"height":0.22,"color":[255,211,127]}
}}
```

1. **看粗稿**　`"$forge" build 灯.json 初稿 --preview`。看 `初稿/preview.png`，检查轮廓、空隙和色块。
2. **改一处**　复制为 `二稿.json`，把灯杆末点从 `[0.7,1]` 改到 `[0.85,0.95]`。灯罩跟着走。只想画线也可以删掉灯罩。
3. **看差别**　`"$forge" build 二稿.json 复看 --compare 初稿`。`复看/preview.png` 左旧右新。继续改 JSON，模型和图片都能重出。

**想先看画风**　已有初稿就能用 `"$forge" build 初稿 试色 --compare 初稿 --art mini@1` 看彩绘微缩。更多方向搜 `search 画风`。

**只想先试光**　`"$forge" build 初稿 试光 --compare 初稿 --render relief@1`。两处都填 `初稿`，沿用同一模型和机位。喜欢右图，下次改稿用 `--compare 试光`。在同一父目录保留初稿和试光目录。[画风与渲染](look.md#出图和复用机位)

**只想补一笔**　去掉 `smooth` 画折线，把 `width` 换成 `[0.01,0.05,0.01]` 让两端收细。填实搜 `剪影`，只改侧色用 `rim`。搜 `亮边` 或 `暗缝` 取一笔，搜 `包边` 让多层色块和挂件跟着同一条线走。[点与摆位](agent-reference.md#用点起形和局部改稿)

**画了却看不见**　用配方出图时，`occlusion` 提示当前机位完全被挡住的部件，`behind` 给出挡住采样点的物件。自然遮挡可以保留。[局部近看](look.md#出图和复用机位)用 `locate 灯.json --id 灯罩 --local --out 近看`。贴斜面搜 `贴合`，嵌入或留缝搜 `叠放`，贴瓶身搜 `曲面贴附`。线条偏离原坐标，在完整配方的 `scene` 摆位里加 `"align":"drawing"`。

## 预览环境

只要布局和 OBJ，去掉 `--preview` 即可。独立 CLI 已内置预览脚本和三种渲染。静帧另需 NumPy、Pillow 和 trimesh。已有环境可把 `FORGE_PYTHON` 设为该环境的 Python 可执行文件绝对路径。没有环境时可用 Python 3.12 在本地创建一个。

```sh
python3 -m venv out/viewer
out/viewer/bin/python -m pip install trimesh==4.12.2 numpy==2.0.2 pillow==11.3.0
export FORGE_PYTHON="$PWD/out/viewer/bin/python"
```

补装依赖后，用 `forge build 灯.json 重看 --preview` 重新出图。只有 OBJ 时也可用 `forge build 初稿/scene.obj 重看 --preview`，但缺少部件 ID，无法提示遮挡。

## 把自己的物件加进现有场景

- **反复摆同一盏灯**　从 `forge search 环排 --with @灯.json` 开始。加 `--out 灯阵.json` 保存。灯杆和灯罩一起摆。改 `parts` 调原型，改 [`repeat.params.count`](slots.md#同一朵花摆两片) 调数量，改单件用 `locate`。只想排灯罩可指定 `--asset 灯罩`。
- **把树铺进旧场景**　[用一棵树排出林地](reuse.md#把自己的物件加进现有场景)。项目资产和画风按当前目录查找。想用仓库的松树、蓝砖或咖啡馆示例，先回工具仓库根目录。

## 先占位再换成选好的物件

在项目根执行 `forge search 旅行箱 占位`。将首项的 `next` 输出保存到新文件。

```sh
forge show atelier:trunk@1 --draft > suitcase.json
forge guide --short suitcase.json
forge build suitcase.json rough --draft
forge build suitcase.json fine
forge locate suitcase.json 锁扣中心
```

普通配方只命中一件时，`locate` 的 `edits` 给出带已有覆盖的模板。可用 `--params` 直接写副本，也可手动在副本中按 ID 更新或追加，保留其他条目。有多个颜色字段时，`colorHelp` 提示各自用途。例如这颗锁扣的 profile 中辅色权重全是零，只改 color 即可。用 `guide --short fine` 可取预览命令，改形仍用配方。正交预览的 `--eye 0.15 0.45 2` 指从物件朝向相机的方向，Y 向上，三个数只取比例。

改 `scene` 中的 `position`（米）和 `yaw`（绕 Y 轴的角度）。两稿同源，`refine` 是占位与实物的替换表。要做街角可用 `forge show cafe:table@1 cafe:table@1 harbor:boulevard@1 --draft`，两组桌椅共用一套定义。起始沿 X 轴依次放置，相邻留 0.25 米。改过摆位请自行检查物件间距。

占位尺寸取生成配方当下的实物占地。之后若把实物调大，请同步调整预留，重跑会检查换件。底面中心锚点、具有尺寸的物件或有高度的圆形占地可尝试自动占位。若子件越界或信息不足，仍可用 `show ID --example` 直接摆实物。SDK 调用 `project.draft_example(ids, book)`。项目的 forge.labels.json 可用生成器 ID 为子件命名，具体引用和人工名称优先。

## 同一份稿的四个选择

- **借画风**　`forge search --in 画风` 看项目的视觉方向。`--art` 在预览里试配色和画法，构图和造型由作者决定。
- **借场景**　`forge search --in 资产 咖啡馆`。想自己画时，直接从[草稿](#从几笔轮廓到局部细化)开始。
- **试光**　`forge search --in 渲染 描边`。用 `--render` 选光影，已有 OBJ 可直接看图。
- **挑一处细化**　源码版给路径和轮廓加[接头和收边](accents.md)，给[挂布](drape.md)加褶皱。已有占位和换件表时可用 [refine](refinement.md)。只调表面用[单件材质](real.md)。

[同机位预览与转动查看](look.md#出图和复用机位) · [独立脚本与取景](verification.md#独立读取与预览)

## 接手哪份稿

- **现成配方或地图**　在空项目可将 `forge mount --example` 或 `forge land --example` 的标准输出存为 JSON，交给短入口。普通配方默认查三项，纯体块直接出当前造型，有换件表时提示占位，已有单件修改时可按首条 ID 核对。`firstEdit` 只摘录第一条的 ID 和显式三通道 `params.color`（若有），不代表全部修改或作者指定的保护项。手工世界先查首区三项，全局计划推荐 `land PLAN --preflight`。预检在执行下一步时才发生。
- **试改目录**　先改 edit.json 和复看预览。带预览的参数试稿按提示给原包并采用。手工世界或换件走副本与核包。
- **风格和精度**　带 `format` 的[风格卡和精度策略](creator-upgrades.md)可直接交给短入口。换风格后的目录会同时指向原稿副本与当前结果，`restyle` 用原稿另试一张卡，出包时自动带上邻近的材质表。世界目录先选区，区内单独出包使用局部坐标。保留世界变换用 `world-pack`。
- **采用目录或记录**　`currentInput` 指记录中仍能打开的当前路径。普通配方用 result.json，计划用 plan.json。仅有记录、输入路径已失效时返回 null，可给 `rebuild` 新输入。路径相同不保证内容相同。只在 `ok`、`complete` 同为 true 且有 `record` 时续接。
- **Atlas 目录**　索引走 overview，草稿走 verify。目录里的 world.json 和 plan.json 沿用同一提示。当前计划是快照，草稿还需全量复核。找不到工具脚本时将 ATLAS_PY 换成工具仓库内 scripts/atlas.py 的路径。

短入口只读指定 JSON 和必要的关联文件。场景卡读取目标配方，包只读清单，OBJ 只认路径。采用记录核对摘要、轮次和相邻采用报告，Atlas 只读 root 和 overview 并核对概览摘要。它不会发现整个项目、重演规划、布局或绘制，也无法推断外部脚本。缺依赖、同名路径内容变化或分区损坏仍可能在下一步报错。常规短路径测试每条上限 1,024 UTF-8 字节，长路径完整返回。

## 按需详查

在目标项目目录运行 `forge guide [FILE]`。检查 `cwd`、已发现的 `sources`、项目资产数 `assets`、收录数 `kept` 和编译登记数 `compiled`。换工作目录会换库。下列命令中的大写词换成实际值，输出用新路径。Python 脚本路径相对于工具仓库。

[大地图分层读取](atlas.md)用 `python3 scripts/atlas.py index PLAN NEW`，再用 overview NEW 或 query NEW --near X Z R，从 pick 进入单件。改前用 impact，改后用 diff。

1. **发现**　`forge search 关键词`，按 `next` 取样例或版本。查已有实例用 `forge locate FILE 关键词`。已有自算点位看 `forge slots --example`。
2. **建造**　[地形、道路和避让](land.md)从 `land --example` 开始，用 `land FILE --expand` 展开高度和路线，`land FILE --id BATCH/KEY` 查单件占地与冲突，`--near X Z R --skipped` 查附近被筛掉的主件，`--point X Z` 查地面。[按区域摆放](regions.md)看 `guide` 的 `placement`，选现成规则、交给自己的脚本，或 `slots FILE BATCH` 只接管一批。全局计划只挪[一个主槽](land.md#只修正一个主槽)用 `moves`，让道路绕开它用 `land.protect`。按 `guide` 的 `kind` 选入口。普通配方 `recipe` 用 `overview FILE`、`pack FILE DIR`。全局计划 `plan` 先 `world-plan PLAN NEW`，再用 `NEW/world.json`。世界清单 `world` 用 `overview WORLD ZONE`、`world-pack WORLD DIR ZONE`。记住生成计划的脚本和输入。
3. **观察定位**　[观察器](observation.md) 用 `--brief`。按坐标 `locate WORLD --near X Z R`，跨区 `locate WORLD 关键词` 或 `locate WORLD --id ID`，路径不含区键。只找一批根用 `--batch 摆位ID`。区内来源查 `world-find WORLD ZONE --id ID`，全局规则查 `trace PLAN ID`。
4. **试改**　重名时加 `--zone ZONE`。检查试改范围再采用，保留原包和原样式。

```sh
forge locate FILE --id ID --save pick.json
forge try-edit pick.json '{"color":[28,99,9]}' trial
forge guide trial
forge accept trial ORIGINAL_PACK NEW
```

5. **[采用与重建](accept.md)**　原包有样式时给 accept 加 `--style STYLE`。用 `guide NEW` 接着改。下一版普通配方或全局计划用 `rebuild NEW/record.json NEXT_INPUT OUT`。只在 ok、complete 同时为真时继续。
6. **已有副本**　`focus-apply`、`check-edit` 继续可用。普通配方可 `reapply OLD NEW COPY`。世界用 [world-preserve](preserve.md) 将已采用的修改带入下一版计划，运行 `world-preserve BASE ADOPTED NEXT-PLAN NEW`，检查 `ok` 和 `complete`。计划之间用 `world-diff PLAN NEXT_PLAN` 查物件进出和换区。另用 [world-audit](drift.md) 查漂移。
7. **复用**　`keep PICK NAME@VERSION` 收录实物，`place NAME@VERSION - NEW` 独立放置。世界中按区批选与样式见[世界收录](world-keep.md)。仅带走本轮变化用 `take PICK INTENT --work WORK`。

## 复杂参数与细节

- 用 `try-edit PICK @patch.json WORK --brief detail.json` 传补丁对象。`locate`、`try-edit`、`focus-apply`、`check-edit`、`take`、`reuse` 末尾可加 `--brief FILE`。原回包写入独立新文件，分页不变。超过 5 项的数字数组或数字行仅显示行数与短摘要。摘要只供辨识，重用请传原文件。定义可用 `collect project/cafe.json saved coralChair --out library.json` 直接落盘。
- [扫掠与放样](sweep.md)从 `show forge/sweep@1 --example` 开始。[实包检查](inspection.md)看装配间隙、整件、细节与游玩距离。跨项目复用[独立子件](handoff.md#只带走一个-sdk-子件)只带所选 shelf 版本与所需实现。

## 成本和边界

- `guide WORLD` 只检查清单。检查全部分区布局用 `world WORLD DIR`。对全局计划，`guide`、`overview`、`check`、`trace` 都重演规划与布局，不写文件或生成网格。普通配方的 `check` 仍生成网格。`trace` 给出所选根的世界姿态、种子、外部点或规则调用与跟随源，只解释所给计划，无法推断生成脚本或确认世界副本仍和计划一致。
- `locate WORLD` 按清单顺序逐区查布局，返回 `total`、默认前 5 项、`remaining`，有下一页时传 `--offset N`（N 取 `nextOffset`）。`--limit` 范围 1–100。`--labels` 名称按 `区键/路径` 给出。重名、匹配的失效标签、漏读分区均不能保存单选。跨区选择下次使用时也会重查同一范围的唯一性。加 `--near X Z R` 后仅加载与搜索圆相交的区，`scannedZones` 给出查过的区数。按世界坐标中的 XZ 锚点筛选，半径以米计，不判断模型相交。已知区时加 `--zone` 可只加载一区，层级、材质与保存批选也需指定区。`find` 和 `world-find` 的旧版模糊查询仍会全量输出。
- SDK 用 `Project::locate_world` 提供读取原始模板的回调，用 `Project::trace_plan` 追溯全局计划。复测运行 `python3 scripts/guide_test.py`。
