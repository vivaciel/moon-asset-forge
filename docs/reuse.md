# 把精修用到指定位置

## 只带本次修改

在项目根构建原生 CLI，按[四步改色](discovery.md#四步改色)采用并核验看海桌的蓝坐面。以下沿用该例的 `$d/work`。每次输出选新路径，所有相对文件名都从同一个项目根解释。

```sh
forge=_build/native/debug/build/cmd/forge/forge.exe
for name in 看海 向阳; do
  "$forge" locate "$d/work/result.json" 左椅 --in "${name}的双人桌" \
    --labels out/tide/story.json --save "$d/$name.json"
done
"$forge" take "$d/看海.json" "$d/blue.json" --work "$d/work"
"$forge" reuse "$d/blue.json" "$d/one" --style out/tide/s4/style.json --to "$d/向阳.json"
```

- `locate` 的 `edited` 指该节点。唯一命中有子件时另看顶层的 `descendantEdits`。本例椅子自身没有覆盖，后代有一处。
- `take PICK INTENT --work WORK` 重新执行工作集校验，要求选择来自与采用结果一致的配方，主动写入都在所选子树内。只取该轮 edit.json 的非空字段，保留相对路径，根为 `.`。灯柱改高后套环和灯罩可以跟随，但不会多写它们。省略 `--work` 取现状中该子树全部显式 edits，含旧例外，不含定义、摆位默认值和自动跟随。
- 记录内的 `edit` 可改值或删减，保留其余来源信息。再次使用时会重查来源、标签、工作集和所选目标。需要保留原文件。无此轮改动的跨稿重放仍可用 `reapply`，另存定义用 `collect`。
- `reuse INTENT NEW [--style FILE] [--file FILE] --to PICK...` 一次接收多个选择。已知准确路径时换成 `--ids ID...`，直接在当前版本查找，不具备旧选择快照的防过期能力。默认接收方在来源配方内，`--file` 可指定保留了相同来源上下文的新稿，例如上次的 NEW/result.json。[世界分区](world-keep.md)同样可以收录、复用。替换资产和嵌套 rules 修改请继续用原精修入口。
- 按真实父链、相对路径和每个生成器版本检查整个子树。登记别名可不同。目标不能重叠或包含来源。失效选择、缺失根、非法记录整体拒绝。已有独立覆盖和拟改字段冲突时整件留出，其他兼容项继续。检查不自动扩大到目标之外。组合重建、预算、占地、局部重放或整包核对失败时不采用。共享定义、原工作集和原稿均保留。
- `applied` 是加入候选的件数，`same` 已具有这些值，`conflicts` 保留未动，`unchecked` 是未检查目标数。看 `uncheckedAspects` 区分参数、外观与视野。摘要最多列六件，余数见 `omitted`。完整目标和原因见 NEW/report.json。仅有改动时才写 NEW/result.json 和 NEW/pack.json。接受时从这个配方副本继续编辑即可。参数模式不保证与来源外观相同，视野仍用 observe。

### 复测

已有第四稿、标签、样式和原生 CLI 时运行以下命令。干净归档先执行 `python3 studies/tide/make.py`，它会刷新 out/tide。

```sh
python3 scripts/reuse_test.py
python3 scripts/reuse_town.py out/reuse-town
```

脚本从四步改色重新开始。其后只需两个中文地点和“左椅”，手填实例 ID 数为零。两次定位可并行，再提取、预演，共四条命令，按三次决策安排。本地一次实测依次返回 566、562、229、633 个 UTF-8 字节，路径长度会影响数字。坐面变蓝，靠背仍为原色，另 3,532 行相同。具体输入和返回文本见 steps.json。

定位及记录校验会重建布局，工作集校验另有局部绘制。每次有改动的批次在内存各打一次原包与候选包，落盘一个完整包，并核验实际文件。每件还会在局部重放。测试在计数外另从副本打包，逐字节复核清单和原型。咖啡馆实测两件改色、一件同值、一件保留旧色，重复使用同一记录时三件同值、一件冲突。小院一次指定 94 组旋转双砖，只改 94 条，另外 1,772 行相同，各自随机细节仍有差异。

## 借用整件外观

仍用上面的两份选择，从同一份工作集副本起步。需要真实样式时在 `reuse` 时传入。按材质定位时沿用选择所带的样式。其他情况没有 `--style` 时只对默认材质给出结论，回包标记 `styleInput: default`。配方没有保存上次打包采用的样式文件名。

```sh
"$forge" take "$d/看海.json" "$d/look.json" --look
"$forge" reuse "$d/look.json" "$d/both" --style out/tide/s4/style.json --to "$d/向阳.json"
```

本例 `--work` 只借蓝坐面，`--look` 同时借红靠背。整件操作实测四条命令返回 2,215 个 UTF-8 字节，其中定位可共用，再跑后两条只读 1,087 字节。3,531 行未变，目标 12 个节点沿用自己的种子。不同机位、外层旋转和缩放下的屏幕像素不在一致性结论内。

旅行箱的锁扣还依赖路径绑定。下面从第二只箱子借给第一只，已知两个 ID 时只需三条命令。

```sh
"$forge" locate examples/luggage.json --id pair/r0c1 --save "$d/trunk.json"
"$forge" take "$d/trunk.json" "$d/trunk-look.json" --look
"$forge" reuse "$d/trunk-look.json" "$d/boxes" --style worlds/lacquer.json --ids pair/r0c0
```

- 只写箱子主色、锁扣颜色。箱身和箱盖按函数联动，三个原型改变。原样式的 `paths` 只给第二只锁扣指定了 jade，生成的 `boxes/style.json` 仅追加第一只锁扣的绑定。以后用它和 `boxes/result.json` 一起打包。没有新路径时继续用原样式。若目标路径已明确指定不同材质，保留原件。
- `before` 统计参数、相对子件姿态、实际网格、材质、资产或槽位、种子有差别的节点数。外观模式从父到子重算参数，能跟随的不额外写入。参数不同但姿态和实际几何均已相同时只处理材质。支持纯样式变更和无显式 edits 的来源。
- `exact: true` 限于该配方与这次提供的样式。检查真实父链、每个子件的局部位置、旋转、缩放、完整原型字节（含色和法线）及同一材质表中的生效材质键。根的摆放留给接收方。相同参数在不同种子下仍可能生成不同网格，遇到这种差异会报告具体部件，按需改用参数复用或修改生成器。
- 祖先或子树绑定到宿主资源时标记 unchecked，请在宿主核对。未知材质键由打包校验拒绝。不能按参数对齐的内部摆位、结构或槽位变更可能需要原精修流程调整。全局校验失败不出候选。不推断摄影、灯光、遮挡、引擎着色或碰撞效果。

## 一次选中全部命中

同一配方需要处理许多件时，用 `locate ... --save-set SET` 显式选择整个查询的结果。先在原有草地试改一丛，下面从它的已采用副本提取颜色。已知来源是 `lawn/p0`，无需填写另外 154 个 ID。

```sh
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
d=$(mktemp -d out/grass.XXXXXX)
"$forge" locate examples/vegetation.json --id lawn/p0 --save "$d/grass.json"
"$forge" try-edit "$d/grass.json" '{"color":[98,151,71]}' "$d/leaf"
"$forge" focus-apply "$d/leaf"
g="$d/leaf/result.json"
"$forge" locate "$g" --id lawn/p0 --save "$d/g-src.json"
"$forge" take "$d/g-src.json" "$d/leaf.json" --work "$d/leaf"

"$forge" locate "$g" 草 --limit 2 --save-set "$d/set.json"
"$forge" reuse "$d/leaf.json" "$d/field" --set "$d/set.json"
```

- `--limit` 控制看的样例数。确认 `savedSet` 已生成，`total` 表示整批根数，`selectedNodes` 包括其后代，`editedNodes` 和最多三项 `editExamples` 提醒已有例外。集合需要明确筛选条件，不和 `--offset`、`--save` 混用。世界清单要用 `--zone` 限定一个区。范围名不唯一、相关标签过期、结果为空或父子交叠时不生成集合。`--save` 保持唯一命中规则。
- 格式 2 保存完整 ID 表、查询和路径，并对配方、展开结果、标签、角色和布局等原有证据计算摘要。仍可读取格式 1。见[三档落盘量与复验时间](sets.md)。重用时从相同路径复查查询和快照，即使成员数相同也拒绝变动的配方。新稿重新执行一次查询。沿用本次 `reuse` 的样式，集合不保存网格和材质。
- `sourceSkipped` 明示是否排除了来源，`requested` 是实际目标数。各状态各列一个样例，优先展示冲突和未核实项。整包差异列前两条，省略数分别见两处 `omitted`。完整逐件结果在 report.json，实际全量数据在 pack.json。
- 在已有来源记录下，`python3 scripts/reuse_test.py --keep out/reuse-cases` 对照两条路线。一次实测两页查询返回 23,754 字节，给命令传 154 个 ID 需要 1,460 字节，应用返回 1,423 字节。集合查询与应用分别返回 612 和 786 字节，集合文件 2,789 字节。以上均为 UTF-8，具体取决于输出路径。每条路线各打一次原包和候选包。两路候选配方、清单和 156 个网格文件逐字节相同，来源和三棵树未变。另在最后一个目标加独立配色，旧集合被拒，新集合改 153 件并列出最后一件冲突。记录见 grass-cost.json。

## 把自己的物件加进现有场景

`forge` 代表[短入口](../SKILL.md)中的可执行文件。以下例子从工具仓库根运行，文件和目录用新名字。

```sh
forge show forge/tree@1.0.0 --out tree.json
forge show forge/field@1 --with @tree.json --into examples/cafe.json --at 16 0 0 --out forest.json
```

第一行取得可编辑单件，已有自己的树可跳过。第二行把这棵树用于林地规则，新增部分沿 X 轴平移 16 米。树和咖啡馆原稿都不变。要换成别的摆法，可从 `search 林地 --with @tree.json` 等搜索结果的 `next` 出发。

- **只拿一件或组合**　给 `show` 的取稿命令追加 `--out 新稿.json`。多件稿用 `show @多件稿.json --asset 定义名`，也能给规则的 `--with @多件稿.json` 加同样的 `--asset`。取的是 `assets[].id` 对应的定义及依赖，不会把某次摆放的例外推广到所有实例。
- **复用手改**　单个独立摆位的配方用于 `--with` 时，取换件后的实物。存在摆位参数或单件修改时会将生效的定义和局部修改带进新稿，可能固化项目引用。原位置、旋转和摆放尺度由新排布接管。需要精确复用一棵带实例修改和材质的复杂子树，仍可用[已有收录](handoff.md)。
- **整份加入**　`show @树林.json --into 山谷.json --out 山谷二稿.json`。也能用项目场景卡。`--at X Y Z` 是以米计的相对平移。省略它就沿用源坐标。省略 `--out` 时只输出 JSON。`--into` 接普通配方，大地图可选区内配方。
- **跟着已有物件摆**　把 `--at X Y Z` 换成 `--at 灯杆.end` 或 `--at 桌面.top`，保留[连接关系](agent-reference.md#用点起形和局部改稿)。未加 `repeat` 的多件 `parts` 草稿会整体接上，保留内部相对位置。给 `show 单件ID --params JSON` 加 `--id 灯杆` 可直接命名。
- **把几件变成一件**　`forge show @room.json --group lamp --id 灯杆 --id 灯罩 --out lamp.json`。省去所有 `--id` 就取整稿。选有已知高度的顶层独立摆位，带上依附对象。成组会带入已生效的换件和局部修改，保留子件与相对位置。批量排布可另取 `--asset`。改名后随机结果可能变化。
- **直接批量复用**　`forge show forge/field@1 --with @room.json --group lamp --id 灯杆 --id 灯罩 --size 24 24 --out park.json`。也可直接用已有的 `--with @lamp.json`，省去成组和选择参数。
- **原稿保护**　同名且依赖一致的定义可以共用。冲突时给新内容改名，并同步改引用、挂接、换件表和实例修改。目标原有位置、姿态、种子和参数必须保留。新增排布使用目标种子和实际 ID，可能重新采样。不会自动挪动其他物件让路，几何相交和遮挡由作者判断。要保留既有点位可先用 [slots](slots.md)。
