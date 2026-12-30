# 接手速查

[首次安装](../README.md#第一次运行) · [设置 forge 路径](../SKILL.md#先拿下一步) · [按需查用法](agent-reference.md)

- **从零开始**　搜 `forge search 自由起形` 或 `forge search 松树 林地`。有单件就借摆法，如 `forge search 砌墙 --with paving:blue@1`。只想找一类看[短检索](search.md)。
- **已有稿**　用 `forge guide --short 路径`，可以给配方、Forge OBJ、pack.json 或输出目录。想先试画面直接用现有输出。改造型回可编辑源。
- **拿不准改哪里**　试 `forge search 提高完成度`。先在主视角缩小看。贴在一起先拉开空隙，转过来会穿帮再补实体。复查要保留的部位，够用就停。

从 `hits` 选一项，按 `provide` 替换 `next` 中用到的值。将数组逐项传给 forge，以 `python3` 开头时直接运行。路径含空格也保留为一个参数。配方存为 FILE，`layout FILE DIR` 只出布局，`build FILE DIR` 同时出 OBJ。每稿用不同目录。`build` 和 `pack` 成功后的 `next` 可直接拿去预览。只要模型就到这里，导出本身无需 Python。

## 从几笔轮廓到局部细化

本地新增，以下示意待实跑。任选需要的一步。

```sh
forge show forge/sweep@1 --params '{"outline":[[-0.6,0],[0.6,0],[0.4,0.9],[0,0.65],[-0.55,1]],"depth":0.12,"color":[84,119,145]}' --out shape.json
forge build shape.json rough --render relief@1
forge locate shape.json --id sample/rim --params '{"color":[48,73,98]}' --out trim.json
forge build trim.json fine --compare rough
```

这几笔画出一片有缺口的剪影。用 `search 自由起形` 换成弯线或半边旋转。只想试明暗，可以把第二行的配方换成已有 OBJ。想把侧面压暗才用第三行，正面继续沿用原色。想手画一小段收尖的亮边或暗缝，可搜 `亮边` 或 `暗缝`，按自己的机位放置。

**只想给一个白盒倒角**　`forge locate room.json --id desk --params '{"bevel":0.02}' --out soft.json`。此例假定 desk 是未单独改过的顶层白盒，最短边大于 0.04 米。它会沿用当前尺寸和颜色，在 `refine` 里只换这一件。用 `--draft` 还能看原占位。[参数与适用范围](agent-reference.md#用点起形和局部改稿) · [只试渲染](look.md#出图和复用机位)

## 把自己的物件加进现有场景

本地新增，以下示意待实跑。每稿用新路径。

- [把一棵树种进已有场景](reuse.md#把自己的物件加进现有场景)　`forge show forge/field@1 --with @tree.json --into room.json --out garden.json`。多件稿加 `--asset 定义名`，整组平移用 `--at X Y Z`。
- [出图和复用机位](look.md#出图和复用机位)　`forge build garden.json rough --art dusk@1 --render ink@1`。改稿后加 `--compare rough` 同机位对照。只换画面用 `forge build rough/scene.obj other --like rough --render flat@1`。

## 先占位再换成选好的物件

在项目根执行 `forge search 旅行箱 占位`。将首项的 `next` 输出保存到新文件。

```sh
forge show atelier:trunk@1 --draft > suitcase.json
forge guide --short suitcase.json
forge build suitcase.json rough --draft
forge build suitcase.json fine
forge locate suitcase.json 锁扣中心
```

普通配方只命中一件时，`locate` 的 `edits` 给出带已有覆盖的模板。可用上面的 `--params` 直接写副本，也可手动在副本中按 ID 更新或追加，保留其他条目。有多个颜色字段时，`colorHelp` 提示各自用途。例如这颗锁扣的 profile 中辅色权重全是零，只改 color 即可。用 `guide --short fine` 可取预览命令，改形仍用配方。正交预览的 `--eye 0.15 0.45 2` 指从物件朝向相机的方向，Y 向上，三个数只取比例。

改 `scene` 中的 `position`（米）和 `yaw`（绕 Y 轴的角度）。两稿同源，`refine` 是占位与实物的替换表。要做街角可用 `forge show cafe:table@1 cafe:table@1 harbor:boulevard@1 --draft`，两组桌椅共用一套定义。起始沿 X 轴依次放置，相邻留 0.25 米。改过摆位请自行检查物件间距。

占位尺寸取生成配方当下的实物占地。之后若把实物调大，请同步调整预留，重跑会检查换件。底面中心锚点、具有尺寸的物件或有高度的圆形占地可尝试自动占位。若子件越界或信息不足，仍可用 `show ID --example` 直接摆实物。SDK 调用 `project.draft_example(ids, book)`。项目的 forge.labels.json 可用生成器 ID 为子件命名，具体引用和人工名称优先。

## 同一份稿的四个选择

随时可以从其中一项开始。

- **借画风**　`forge search --in 画风` 只看项目的视觉方向。起稿前就能用 `forge guide --short art/dusk@1.json` 看形状取舍和重点。原有 `style` 调整材质和外观，用 `forge search --in 资产 外观` 查。
- **起形**　搜 `forge search --in 资产 咖啡馆`，用 `forge guide --short scenes/cafe@1.json` 取场景。复制 `currentInput` 指向的配方。窗户和后墙已有细节，吧台、桌椅等先看占位。自己起形可搜 `forge search 起形`。
- **试光**　`forge search --in 渲染 描边`，从首项的 `next` 取预览命令。粗稿就能试，配色和光影可任选其一。只想出图可用已有 OBJ。要按 ID 保色或转镜头，直接给 `guide --short` 一份 pack.json，见[交互稿](look.md)。
- **挑一处细化**　`forge guide --short examples/cafe.json` 给出 `draft` 与 `build`，也会指出首条 `edits`。在副本改摆位，按需用 [refine](refinement.md) 把占位换成已选实物。没有替换关系的配方不会自动长出细节。

以下为仓库根的复现命令。两次构建可用作者的配方副本。最后一行可选，使用安装有 NumPy、trimesh、Pillow 的 Python 环境，依赖与[首页对照图](verification.md#重建首页图片)相同。

```sh
forge build examples/cafe.json out/rough --draft
forge build examples/cafe.json out/fine
python3 scripts/preview.py out/fine/scene.obj --art art/dusk@1.json --render render/ink@1.json --eye 0.52 0.78 1 --output out/dusk.png
```

给预览加 `--compare out/fine/scene.obj`，同一机位左侧原色，右侧应用选项。对照草稿和细稿时把第一个 OBJ 换成草稿。静帧工具按顶点 RGB 的色系分配有限颜色，保留相近明度差。不会自动执行文字里的构图和改形要求，也无法按 ID 锁某个显色。光照分档、轮廓和网点只写入新 PNG。需要转动镜头或按 ID 保色见[交互稿](look.md)。在其他项目目录工作时，短入口沿用工具仓库的脚本路径，画风和渲染定义从当前项目读取。若只搬走可执行文件，按 `provide` 补脚本路径。

**分开出图也要对齐**　相同的 `--eye` 只固定方向。若要在草稿、细稿间来回切换，可给两次命令传同一组 `--frame-with` 文件和方向。当前稿、对比稿和这些 OBJ 共同确定取景与阴影范围。作为取景参考的文件不会被画进去。三稿比较就把三份文件都列上。用新的 PNG 路径。

```sh
python3 scripts/preview.py out/rough/scene.obj --frame-with out/rough/scene.obj out/fine/scene.obj --eye 0.52 0.78 1 --output out/rough-fixed.png
python3 scripts/preview.py out/fine/scene.obj --frame-with out/rough/scene.obj out/fine/scene.obj --eye 0.52 0.78 1 --output out/fine-fixed.png
```

## 接手哪份稿

- **从零开始**　在空项目可将 `forge mount --example` 或 `forge land --example` 的标准输出存为 JSON，交给短入口。普通配方默认查三项，纯体块直接出当前造型，有换件表时提示占位，已有单件修改时可按首条 ID 核对。`firstEdit` 只摘录第一条的 ID 和显式三通道 `params.color`（若有），不代表全部修改或作者指定的保护项。手工世界先查首区三项，全局计划推荐 `land PLAN --preflight`。预检在执行下一步时才发生。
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
