# MoonAssetForge 用法参考

按[短入口](../SKILL.md#先拿下一步)配置 `"$forge"`。以下 `forge` 代表这个可执行文件，项目根由当前工作目录决定。用 `search --full` 保留[旧脚本格式](search.md)。

[用点起形](#用点起形和局部改稿) · [最小配方](#从白盒到精修) · [已有场景](#接手已有场景) · [单件精修](#单件精修) · [跨配方](#在另一份配方引用已有路段) · [按任务查案例](guide.md)

需要真实分区边界、邻区、道路接触和批次依赖时用 `world-plan PLAN NEW --snapshot` 读 NEW/topology.json。带分片缓存的 [Atlas](atlas.md) 和观察器另用 Python。

用 `"$forge" search 缺角`、`"$forge" search "树冠 种子"`、`"$forge" search "瓦 种子"` 找到可改轮廓的版本。已有项目先查精确 ID，按[示例](guide.md#用种子改变形状)在副本升版。Mooncakes 0.1.0 不含这些新版本。

## 按需查详细用法

- [曲面、风格与远近两档](creator-upgrades.md)可顺次使用。`surface --example` 取可改的贴面和直立挂件。`search --in 资产 外观` 找外观配方。项目画风与渲染见[速查](quick.md#同一份稿的四个选择)。`style FILE CARD NEW` 从原稿派生。保留 NEW/result.json 和 NEW/style.json，`detail NEW/result.json FAR --style NEW/style.json --level far` 出远包。回近景从同一份配方重出，勿把包当作源文件。

完整 `forge guide [FILE]` 可查看项目与输入详情，可能重算布局。另见[接手速查](quick.md)。

- 建模前用 [空间试算](intent.md) `land PLAN --space '{"size":[2,3],"points":[[15,7],[15,12]]}'` 或 `--space @FILE`。默认各点独立，rect 加 separate:true 可一起选。自动贴地的无变换主批次用返回的 slotPosition。
- 全局计划先跑 `land PLAN --preflight` 看 ok、跳过和冲突。必留主件用 `land.intent` 中的 `"avenue/gate":{"onFail":"error"}`，可放弃用 skip。允许自动路绕开才加 protect。可在同一策略写 `"try":[{"offset":[0,0,2]},{"scale":0.8}]`，原位失败才按顺序试。用 `--status blocked` 查阻断，`--status resolved` 查退让结果。
- [沿曲线挂接](mount.md)用 `mount` 看短用法，`mount --example` 开始，用 `"stations":{"count":12}` 或 `"stations":[{"key":"main","at":0.51}]` 替换 at 来挂一批，悬挂件加 `"pin":"top"` 自动对齐顶面，`frames FILE ID 0.4 0.8` 取得和扫掠同源的姿态。
- [大地图分层读取](atlas.md)用 `python3 scripts/atlas.py index PLAN NEW`，再用 overview NEW 或 query NEW --near X Z R，唯一命中可用 `edit NEW DRAFT --id ID --params @PATCH` 局部试改，`diff NEW DRAFT --local` 查同链净变化，`verify DRAFT FULL` 正式采用。改路或共享规则时用 impact 预判，`update NEW PLAN NEXT` 全局规划并复用未变分区，diff 可独立复核。用 `python3 scripts/atlas.py pack INDEX NEW [--reuse OLD]` 生成独立区包，草稿仍须 verify。

- 用 `method-save FILE NAME@VERSION --about '{"tags":["沿线部件"]}'` 收录[可重算配方与区域方法](methods.md)，仅区域计划可用 `--freeze` 固定采样点。复制 methods 中对应文件到空项目，用 search 找到后 `method-use NAME@VERSION NEW [@PATCH]`。

- [沿实际路线布置](road-space.md)在规则批次直接写 `"space":"link"`，引用 land.roads 的 id。用 `search 临街` 找朝向、入口与两侧默认规则，`land PLAN --road ID` 取实际折线。land.bands 按批次做区域筛选与渐变。
- [地形、道路和跨区避让](land.md)看 `guide` 的 `land`。先用 `forge land --example` 取全局计划。给道路端点和禁区，用 `land.protect` 指定主批次或单个主槽 `BATCH/KEY`。只挪一件用计划顶层 `moves` 的 `id` 配 `position` 或 `offset`，按世界轴、贴地前计算。`forge overview PLAN` 看冲突摘要，`forge world-plan PLAN NEW` 写出各区和 NEW/land.json。只接管高度和路线用 `forge land PLAN --expand > NEW.json`。查消失主件用 `land PLAN --id BATCH/KEY`，附近用 `--near X Z R --skipped`，地面用 `--point X Z`。自写取舍先读 `forge land PLAN --candidates` 的实际占地，再用 `omit` 指定舍弃的键。大数组先存文件。
- [从零布置不同区域](regions.md)先看 `guide` 的 `placement`。共用一份资产，各批用 `override` 调颜色和高度。野外用 `forge/field@1`，只给矩形也能散布，`params.grid` 可留路。格心用 `forge/mask@1`，指定树池或自写算法用 `slots`。先跑 `forge show forge/field@1 --example`。
- 部分接管用 `forge slots FILE BATCH > NEW.json`，只把一个顶层规则展开成世界点位。保留原稿和稳定键。想只改外观时直接用编辑。需要复用算法时看[登记入口](authoring.md)。
- 加载区可以后划。用 `forge world-plan --grid-example` 取自动划区输入，用 `forge locate WORLD --near X Z R` 按米查附近，可加 `--batch ID`。风景区域名用批次 ID，重划加载区后继续用原批次名。
- 未知区键时用 `forge locate WORLD 关键词` 或 `forge locate WORLD --id ID --save PICK`。跨区默认返回前五项与总数，重名加 `--zone KEY`。全局摆位追溯用 `forge trace PLAN ID`。观察脚本加 `--brief --no-image -o NEW` 留明细，长路线先查 counts、reasonCounts。
- 普通配方或全局计划用 `forge try-edit PICK @PATCH WORK --brief DETAIL`，核对后 `forge accept WORK ORIGINAL_PACK NEW [--style FILE]`。[接着改](accept.md)用 `guide NEW` 和 NEW/pick.json。下一版运行 `rebuild NEW/record.json NEXT_INPUT OUT`，只推进 ok、complete 均为真的记录。若仅地面升降，凭本版采用记录显式加 `--follow-ground`，核对 ground。
- `forge show forge/sweep@1 --example` 取[曲线放样](sweep.md)。用[实包查装配和近远景](inspection.md)。可独立重放的 [SDK 子件](handoff.md#只带走一个-sdk-子件)直接 keep，跨项目带上该 shelf 版本和所需实现。
- 已有世界副本用 `forge world-preserve BASE ADOPTED --snapshot FILE` 留存已采用的编辑，再用 `forge world-preserve --from FILE NEXT-PLAN NEW`。检查 ok 和 complete 后从 NEW/plan.json 接着改。见[保留精修](preserve.md)。
- [世界收录](world-keep.md)直接用采用稿的 PICK。世界批选用 `locate WORLD 关键词 --zone KEY --save-set SET`，同区 `reuse INTENT NEW --set SET`，跨区用 `borrow NAME@VERSION WORLD NEW --zone KEY --set SET`。

- 先用 [统一检索](search.md) `forge search 沿路` 或 `forge search 海蓝坐垫`，按 `next` 取示例或查版本。用 `--offset N` 翻页。看 `kept`、来源和用途，拿命中的完整版本名查 `forge shelf sea-seat@1`。标准件仍用 `show ID --example` 和 ref。
- `forge place sea-seat@1 - NEW` 新建一件可改的实例，换成已有配方路径可追加。已有目标用 `forge borrow sea-seat@1 FILE NEW --to PICK`，只借参数加 `--edit`。继续用 NEW/result.json 和输出的 style.json。作者用 `forge keep PICK 名称@版本` 显式收录，样式另传 `--style FILE`。见[跨场景接手](handoff.md)。
- 要让新增位置也用这一版，运行 `forge adopt sea-seat@1 FILE NEW --rule chairs`，继续编辑 NEW/result.json。它只切换一个顶层单资产摆位。实例编辑仍是局部例外。样式、失败和复验见[规则默认值](adopt.md)。
- 搜到含子件描述的组合时，先看 `match` 和 `children`。按 `place` 回包的 `partMaterials` 选材质键，照 `locate` 提示运行 `forge locate FILE --under ROOT --material KEY --style STYLE --save PICK`。核验时将同一 STYLE 传给 `check-edit`。见[按材质定位](handoff.md#按材质找子件)。
- 自写算法可用 `forge slots --example` 取最小配方，在摆位上用 `slots` 代替规则，每项给稳定 key 和 position。用 `forge overview FILE` 查数量。见[外部点位](slots.md)。
- 沿全程采样时，`forge world-plan --example` 取全局计划，`forge world-plan PLAN.json NEW` 写出各区模板。用 `forge world NEW/world.json DIR 区键` 单区重建。见[路径与区界](world-plan.md)。
- 改道路、模板或区界后，用 `forge world-diff PLAN NEXT_PLAN` 查物件进出、选型、移动与换区。精修另跑 `forge world-audit 旧世界.json 新世界.json`。检查 ok、complete 和 issues，明确允许同身份移动时加 --follow。见[漂移核验](drift.md)。
- [观察分区](observation.md#判断是否漏载了可能挡住目标的区)时给 observe.py 或 sightline.py 传 `--world WORLD.json --watch 区键/路径`。先看 coverage.status，再看 complete 和像素。若为 missing，按 load 补区后重测。
- 两层共用位置时，在同级规则 trees 后写 `{"id":"beds","asset":"bed","follow":"trees"}`。偏移相对每个槽位，先检查源槽的预留范围。见[共用位置与 SDK](layers.md)。
- 查一条摆放规则生成的根实例用 `forge locate FILE --batch RULE_PATH`。手记有批次名也可 `forge locate FILE 路口花坛 --labels STORY --limit 1 --save-set SET`，保存全部命中。
- 只有中文名时用 `forge locate FILE 关键词 [--zone 区键] [--labels story.json] [--in 地名] [--in 子件名]`。例如 `forge locate examples/cafe.json 坐垫 --in 靠窗双人桌 --in 左椅`。
- `edited` 表示有独立编辑。用 `--id ID` 精查，`--children ID` 看直接子件，`--under ID` 查后代。`--save PICK.json` 只保存唯一命中。查库用 `list` 和 `show ID --brief`，提取可用配方用 `show ID --example`。见[查找与别名](discovery.md#先查现场)。
- 对已保存的唯一选择运行 `forge try-edit PICK.json '{"color":[10,60,90]}' WORK`。核对变化和预览后用 `forge focus-apply WORK` 生成副本，最后 `forge check-edit WORK 原包清单 [STYLE]`。每稿用新目录。详见[四步改色](discovery.md#四步改色)。
- 从采用的副本选中来源和目标。用 `forge take PICK INTENT --work WORK` 只取本轮主动改动，省略 `--work` 取子树已有覆盖，改用 `--look` 对齐整件局部外观。`forge reuse INTENT NEW [--style FILE] --to PICK...` 批量生成候选，保留冲突。多件用 `locate FILE 关键词 --limit 2 --save-set SET` 保存全部命中，再用 `reuse INTENT NEW --set SET` 排除来源并批量试改。见[精修复用](reuse.md)。

## 按任务选入口

- **只细化附近一片**　给原来的批量 `refine` 加 `"within":{"center":[34.4,0,44.52],"radius":8}`。按原摆位锚点选取，区内米制，单独 ID 条目优先。先查 `overview`，再构建。见[范围和例外](refinement.md#按范围精修)。

- **把刚做的部件带到新场景**　用 `find` 追到本地资产名，按[选件登记](discovery.md)执行 `collect FILE NAMESPACE ASSET ...`，核对结果后登记。带走少量依赖，实例例外单独处理。看[木桥和叶轮的跨题材使用](../studies/transfer/README.md)。
- **查一路上有没有变糟**　用 `scripts/sightline.py --before 旧包 --after 新包 --watch ID --views 机位文件`。先查 regressed 和 uncertain，再看关键帧。项目的复用经验按题材或症状在 studies 下找。[树冠遮挡反例](../studies/tide/lesson.md)附可重复的候选和机位。
- **接收人类反馈**　[回顾与手记](../scripts/journey/README.md)可选。收到手记时，用 `python3 scripts/journey/check_notes.py STORY NOTES --pack 候选包`。保留项冲突时继续其他工作，保留原稿。喜欢与普通建议仅供参考。只把明确的偏好用于指定范围。无需等待问卷或回复。

- **从画面定位可改实例**　先 pack 或 world-pack。用 [scripts/observe.py](observation.md) 传入完整场景包和透视相机，按 `--pick X Y` 拾取，或 `--watch ID` 查目标与主要遮挡物，分区键写成 `区键/实例路径`。加 `--source` 可直接取 find、focus 参数。先查 complete、投影像素和同深歧义，改好副本后复用 camera.json 再测。
- **一次试多稿**　先 focus，再用 `focus-options WORK PLAN BATCH`，PLAN 填候选数组，每项给 id 和 edit 或 swap。按 index.json 的成本、影响范围、preserved 和 movedEdits 比较。直接把选中的 rounds/ID 当成下一轮 WORK，或用 focus-apply 生成副本。见[无图自动选稿、局部取色、规划遮罩和多稿对照](options.md)。
- **只借用点位或改变一层**　看[等距、成团与避让](variation.md)。SDK 可只调用规则的 plan，或给 Call.mix 传选型、缩放配色和过滤函数。
- **接手旧场景**　用 `find FILE --id ID` 或 `world-find WORLD ZONE --id ID`。看 `trace.placement`、`refs` 和 `ownerImplementation` 追来源，`overrideIds` 查已有编辑，`swapRoot` 和 `swapLimit` 查整件替换位置和可用空间。
- **换实现或对照参考**　看[仪表面板两轮改稿](review.md)。可留在命令行，参考由作者解读。继续写自己的函数见[登记入口](authoring.md)。

## 从白盒到精修

在仓库根目录运行，首次安装见 [README](../README.md)。配方和输出可放在临时目录。工作目录决定项目索引的位置。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
"$forge" list 白盒
"$forge" list 商铺
"$forge" show harbor:mint@1 --brief
```

项目资产先看 `footprint`（米，宽高深或半径、锚点）和 `example`。示例带 `format` 时可以直接保存成配方。去掉 `--brief` 看依赖和参数。搜索读取 project 和 examples 第一层、[显式登记的配方](discovery.md)以及编译时登记的算法。

**最小配方**　把下面保存为 `out/row.json`（先 `mkdir -p out`）。这是沿 X 排四个白盒、保留第二个白盒的做法。先省略 `refine` 和还没选好的资产也能运行。

```json
{
  "format": 1, "seed": 42,
  "assets": [
    {"id":"plot","source":"forge/block@1","params":{"size":[4,6.5,3.4]}},
    {"id":"shop","ref":"harbor:mint@1"}
  ],
  "scene":[{"id":"street","asset":"plot","rule":"forge/pave@1.0.0","width":16,"depth":3.4}],
  "refine":[
    {"asset":"plot","use":"shop"},
    {"id":"street/r0c1","asset":"plot","use":"plot","at":[6,0,1.7]}
  ]
}
```

```sh
"$forge" overview out/row.json
"$forge" find out/row.json --id street/r0c1
"$forge" build out/row.json out/plain --draft
"$forge" build out/row.json out/detail
```

- 单独放置可直接在 `scene` 写 `{"id":"door","asset":"plot","position":[2,0,2]}`。批量铺排从左后角开始，列沿 +X、行沿 +Z，编号从 0 开始。无间距时区域宽、深分别是单件宽、深乘列、行数。留缝用规则的 `params.gap`。白盒单件的 `position` 是底面中心。
- `refine` 只换顶层摆位。按原资产名换一类，按 `id` 给例外。用 `find FILE --id ID` 复制 `refine` 模板，只改 `use` 为本配方内的资产名。保留原名可排除这一件。保留 `at` 能拦截位置漂移。槽位默认按原占地检查上限，锚点必须一致。只改一件可用下方的 `focus`。
- `build` 同时写 `layout.json` 与 `scene.obj`。只取布局用 `layout`。尾参 `--draft` 从同一配方导出白盒对照，先校验精修，再跳过替换及其分支上的编辑。用不同输出目录保留两版。
- 世界清单先用 `overview WORLD` 看分区概况，再用 `overview WORLD ZONE` 看一个区。用 `world-find WORLD ZONE --id ID` 取区内模板，`at` 是区内坐标。只精修一个区时把 `refine` 或 `edits` 放到对应分区。

## 用点起形和局部改稿

[草稿示例](quick.md#从几笔轮廓到局部细化)可直接改。`show 单件ID --params JSON` 接受普通参数对象或 `@参数文件`，可直接接 `--into 原稿 --at X Y Z --out 新稿.json`。项目预设保留 `ref`。尺寸用米。`show @草稿.json` 可展开完整配方，直接编辑 `parts` 能保留原笔画。

| 想画什么 | 给 `--params` 或完整配方 `assets[].params` 的内容 | 展开后对应的参数 |
| --- | --- | --- |
| 轮廓拉厚 | `forge/sweep@1` 用 `outline` 的正面 [x,y] 点和 `depth`，可加 `smooth:true` | `profiles.main` 与 Z 向 `path`。支持凹多边形，顺逆时针均可，首尾可重复一次 |
| 一笔线 | 同一生成器用 `path` 的 [x,y] 点和 `width`，可加 `smooth:true` | 默认折线，方形截面。二维路径在 XY 平面，也可给三维点 |
| 圆弧 | `forge/sweep@1` 用 `"arc":[0.5,20,160],"width":0.04` | XY 平面，从 +X 朝 +Y 为正，起止角为 −360 到 360 度，可反向，最多一圈。任意形状用 [path](sweep.md#画一圈挂绳) |
| 球或圆片 | `forge/lathe@1.0.0` 用 `"profile":"sphere","radius":0.5`，圆片只写 `"radius":0.5,"height":0.04` | 球沿半圆取 17 层，两极保留半径的千分之一作为封口。默认高度为直径，显式写高度可拉成椭球。半径和高度均为 0.001 到 100 米 |
| 半边旋转 | `forge/lathe@1.0.0` 的 `profile` 写 [高度比例,半径比例]，另给 `height` 和 `radius` 控总尺寸 | 高度从 0 增至 1。可加第三列辅色权重，省略为 0 |

- `smooth:true` 让线经过写下的点。开放线用 2 至 86 点，闭合轮廓用 3 至 48 点。曲线可能越过点的包围盒，尖弯折叠时减小线宽或放缓转弯。`outline` 和 `path` 同时给出时只平滑轮廓。要手调路径的三次贝塞尔控制点，用 `bezier:true`。普通轮廓仍可写到 96 点，不能自交、有连续共线点或孔洞。
- `width` 可以是等宽的数，也可用 `[0.005,0.05,0.005]` 表示两端细、中段粗。2 至 64 个正数沿弧长均分，最细不低于最宽的万分之一。精确控制位置仍用[扫掠的 stations](sweep.md)，两种写法选一种。
- **一条线画几层**　搜 `包边`。例如 `"主线":{"path":[[0,0],[1,0.2],[2,0]],"width":[0.06,0.3,0.06],"depth":0.06}`，另写 `"亮条":{"path":"主线","range":[0.25,0.75],"offset":0.04,"width":0.02,"depth":0.075}`。名字直接指向画有 `path`、`arc` 或 `outline` 的部件，只借绘图坐标，摆位、颜色各自控制。原稿保留引用，展开完整配方时转为点列。改原线可让装饰跟随，沿线排挂件用 [mount](mount.md)。
- `range` 按采样弧长截取，比例从 0 到 1 递增。沿二维线前进，`offset` 为正向左，负向右，挂点仍取原中心线。加 `depth` 可独立指定厚度，两项可固定或用 2 至 32 个正数渐变，宽厚都渐变时采样数相同。加 `rim` 给窄侧边着色。闭合剪影的边按逆时针取，正偏移向内。过急的弯折可减小宽度或偏移。
- 在剪影上加 `"rim":[54,75,105]` 只改侧面，原来的 `color` 留给端面。它沿用 `rim` 子件的默认色，已有单件覆盖优先。自定 `bands` 要保留名为 `rim` 的区域才可用。`search 亮边` 和 `search 暗缝` 返回可贴到平板正面的一笔，改 `at` 的部件名即可。它们按包围盒对齐，旋转体用[外壁挂接](surface.md#在旋转体外壁贴一块饰片)。

扫掠以成形后的底面中心为锚点。SDK 可直接把简写定义交给 `Project::piece_example`。草稿和完整配方解析时都将 `rim` 转成 `childDefaults.rim`，两者只能写一个。圆角体 `forge/rounded-box@1` 也可直接填 `size:[宽,高,深]`，不要与分项尺寸混写。

**直接用草稿**　`build 灯.json 初稿 --preview` 读取 [命名部件](quick.md#从几笔轮廓到局部细化)，继续改同一份源稿。需要完整配方时才用 `show @灯.json --out 配方.json`。显式 `--group` 输出完整配方。[多份原稿拼装](slots.md#同一朵花摆两片)沿用 `show`。

- `parts` 的名字同时用作定义和摆位 ID。可混画 `path`、`outline`、`profile`、`size` 白盒、`size` 加 `bevel` 圆角体和 `span` 曲面。也可直接指定 `source` 或 `ref`，与摆位字段重名的参数放进 `params`。完整配方仍可直接写。
- **一份形状，多处摆放**　在 `parts` 里写 `"左砖":{"size":[1,0.4,0.5]}` 和 `"右砖":{"asset":"左砖","at":[1,0,0],"color":[180,97,76]}`。右砖直接引用左砖的定义，位置和局部参数自己定。颜色字段可用 RGB 数组或六位色值，如 `"#B4614C"`。脚本用稳定的部件名，无需另外编号。想让两块完全独立就分别定义，`pack` 仍可复用相同网格。
- **正反面只写差异**　搜 `双面`。在 `parts` 里加 `"背条":{"back":"正条"}`，沿用正条的造型和朝向，Z 换到另一侧（绘图轮廓按挤出中面算），`底牌.front` 自动换成 `底牌.back`。只改背条就按它的名字 `locate`，删掉单独写的字段即恢复跟随。直接指向原件，曲面挂件另给 `at`、`stations` 或 `offset`。
- **背面数字正读**　围绕字心画局部笔画，用 `position` 放到牌上，`"背字":{"back":"正字","yaw":180,"color":"#5AF5D5"}` 只转这个字。正字若有 `roll:13`，背字再给 `roll:-13` 可让倾斜方向贴合原图。需要完全不同的图案可单独画。
- **把草稿排一组**　规则的 `--with @灯.json` 默认保留原笔画。多件草稿按实际占地成组，单件沿用原来的槽位路径。输出的 `repeat` 沿用配方摆位字段，自动补足原型和默认批次名 `group`。修改这份副本里的 `parts` 会重算原型。成组前已有的局部修改保存在 `repeat.edits`，摆放后只改一处用 `locate` 写入顶层 `edits`。点位或尺寸改变后仍需检查摆放空间。
- 未指定摆位的线与剪影共用绘图坐标，配方中为 `align:"drawing"`。若要按底面中心放置，用 `at:[x,y,z]` 或 `position`。从起点对齐用 `align:"start"`。单件用 `align:"center"` 让坐标落在占地盒中心，旋转时随之调整。
- 摆位先绕 Z 轴转 `roll`，再绕 X 轴转 `pitch`，最后绕 Y 轴转 `yaw`，单位为度。`scale` 用一个数等比缩放。
- `at:"灯杆.end"` 优先取部件声明的连接点，也可对齐占地的 `top`、`bottom`、`center`、`left`、`right`、`front`（+Z）、`back` 或 `frontTop` 等上下沿。默认用相对的面接触，命名连接点默认接自身原点。`pin` 可改自身对齐面，`position` 在连接点坐标系内偏移。`fit:0.76` 按参照件局部 X 宽度的 76% **等比缩放整件**，可再乘 `scale`。曲面取点仍用 [mount](mount.md)。草稿自动排好依赖，手写普通配方时先放同层的参照件。
- `locate 灯.json --id 灯罩 --params '{"radius":0.3}' --out 调整.json --compare 初稿` 也能改简写草稿。直接改命名部件时保留 `parts` 和未改的控制点。生成出来的子件如 `月牙/rim` 仍用 `edits` 记录单件修改。独用的本地顶层定义可直接改形、移动或缩放，挂接件随之重算。普通配方只改颜色保留实例编辑。共享件、项目引用、批量和预留槽位仍按[单件精修](#单件精修)检查。也能直接改配方副本。
- 草稿中 `size` 搭配 `bevel:true` 取最短边的五分之一，最多 10 米。也能直接给半径，范围 0.00001 到 10 米且小于最短边的一半。普通配方中顶层 `forge/block@1` 没有摆放参数覆盖，且未做实例编辑或只改过颜色时，传 `bevel` 可只换这一件为 `forge/rounded-box@1`。可同传 `color`、`segments` 和 `smooth`。仍检查占位和对齐。`--draft` 可回看原白盒。

## 接手已有场景

```sh
"$forge" overview examples/cafe.json
"$forge" find examples/cafe.json --id tables/r1c0/left/seat
"$forge" overview worlds/district/world.json east0
"$forge" world-find worlds/district/world.json east0 --id shops/r0c1/front/shopSign
```

精确查找会给出生成器或组合类型 `source`、占地和锚点 `footprint`。`params` 是这件物体当前生效的参数。`edit.params` 只含已有的实例覆盖，未单独编辑时为空。继续调色时改 `edit.params.color`，把整条 `edit` 放回原来的 `edits` 数组，同一 ID 只保留一条。模糊查找适合先定位，再用 `--id` 取原值。见[咖啡馆、街区及可打开的检查页](refinement.md)。

## 单件精修

先用 `locate FILE 关键词` 或 `locate WORLD 关键词 --zone ZONE` 分页选 ID。想同时改几个子件就选它们的共同父件。以下从两只旅行箱中只取第二只，独立预览后生成场景副本。

```sh
mkdir -p out
"$forge" find examples/luggage.json /boss
"$forge" focus examples/luggage.json pair/r0c1 out/one-case &&
cat out/one-case/edit.json &&
"$forge" focus-preview out/one-case boss &&
printf '%s\n' '{"body":{"color":[28,100,140],"segments":3},"boss":{"sides":24}}' > out/one-case/edit.json &&
"$forge" focus-preview out/one-case body &&
"$forge" focus-apply out/one-case &&
"$forge" build out/one-case/result.json out/one-case/full
```

- `WORK` 用新目录或空目录。改参数时填写 `edit.json`，键是 `.` 或子件相对路径。只填需要改动的参数。示例首次填写用 `printf`，继续精修时保留已有改动。
- `focus-preview WORK [KEY]` 没有换件时只重放局部。带键时返回该件当前参数，可用 `show` 查看生成器支持的字段。`base/`、`preview/` 各有 OBJ、布局和 pack。[离线检查页](focus.md#只看模型)支持四个角度和点选相对键。
- 世界用 `world-focus WORLD ZONE ID WORK`。应用前回到准备时的项目根目录。`focus-apply WORK [COPY.json]` 检查目标并合入当前改动，拒绝覆盖。世界副本与原清单同目录，默认名加 `.focus.json`。模板已有同一 ID 的编辑时自动为该区派生模板。见[单杯实例与失败处理](focus.md)。

填好参数后，从原项目运行 [`focus-scope WORK`](focus.md#修改前检查联动)。`keep` 沿用当前工作集，`expand` 看跟随项，决定一起检查时用 `focus-retry WORK NEW` 生成带原增量和预览的新工作集，接着对 NEW 做 review。先检查 `complete`、`omitted`，用 `--all` 看全部。`invalid` 先改参数，`stale` 重新选取，`unknown` 先恢复依赖。

## 写回前看整场

1. 用上面的 focus 创建 WORK。只调参数时沿用 edit.json。换件时选顶层摆位，把 `{"use":"新名字","assets":[{"id":"新名字","source":"studio/dial@1"}]}` 这样的请求放进 `WORK/swap.json`。如已在配方声明资产，只填 use。旧覆盖不能丢失或错绑。
2. 可在 `WORK/intent.json` 记录目标、参考文件或链接、局部范围、借用特征、保留项、假设和视角。运行 `focus-review WORK ROUND`，ROUND 用新目录。看 report.json 的 impact、selection、context 和两组 OBJ。只比较周围布局时加 `--layout`。换件和整场检查都需回到原项目。
3. 继续在 WORK 调整，下一轮另取目录。选定后 `focus-apply ROUND` 会复核保存过的结果。外部脚本重生成时用 `reapply OLD NEW COPY.json` 尝试迁移普通配方的 edits。范围和失败处理见[改稿指南](review.md)。

## 先试精修，再决定要不要写代码

```sh
mkdir -p out
"$forge" list 倒角
"$forge" show atelier:trunk@1
"$forge" show forge/rounded-box@1
"$forge" find examples/luggage.json /boss
"$forge" pack examples/luggage.json out/rt-case worlds/lacquer.json
```

[两个旅行箱](../examples/luggage.json) 引用 [同一个预设](../project/atelier.json)。改预设的 `bevel` 和 `segments` 可统一细化边缘。第二只箱子的红漆与锁扣颜色保存在 `edits`，锁扣的独立材质保存在 [样式表](../worlds/lacquer.json) 的 `paths`。打开 `out/rt-case/pack.json` 检查实例使用的 `mesh` 和 `material`。下一步可看[新物体和新规则的写法](authoring.md)。

## 在另一份配方引用已有路段

```sh
mkdir -p out
"$forge" show paths:panel@1
cat > out/my-walk.json <<'JSON'
{
  "format":1, "seed":42,
  "assets":[{"id":"slab","ref":"paths:panel@1"}],
  "scene":[{"id":"walk","asset":"slab","rule":"forge/pave@1.0.0","width":2.16,"depth":0.96}]
}
JSON
"$forge" find out/my-walk.json slab
"$forge" build out/my-walk.json out/walk-default
```

在根对象加 `"edits":[{"id":"walk/r0c1","asset":"slab","params":{"color":[195,104,55],"rules":{"floor":{"alternate":false}}}}]` 即可只改一段。组合的 rules 以直接子规则 ID 为键。要让所有引用一起变，改共享定义。只影响本配方的同名预设时，改 ref 旁的 params。

## 精修与交付

```sh
"$forge" find examples/orrery.json /planet
"$forge" show atlas:body@1
"$forge" check examples/orrery-edited.json
"$forge" freeze examples/orrery-edited.json > out/locked.json
"$forge" build out/locked.json out/clock
"$forge" layout examples/vegetation-external.json out/trees
```

用 `find FILE --id ID` 返回的 `edit` 模板，保留 `id` 和 `asset`，填好 `params` 再加入根级 `edits`。已有同目标条目就修改它。查看 `show` 的 `instanceEdit`。默认批量槽位要求实例占地与锚点保持不变。若需要原地增宽，提前按 [三栋房屋](../examples/houses.json) 的方式给规则指定 `reserve`。更换拓扑后复核目标。保留源配方、冻结快照和对应代码修订，分目录输出。

## 分区与实时宿主

```sh
"$forge" world worlds/avenue.json out/avenue
"$forge" world-find worlds/avenue.json b02 lights/mark1/shaft
"$forge" world-build worlds/avenue.json out/avenue b00
"$forge" world-pack worlds/avenue.json out/rt b00 worlds/style.json
```

看[分区与混排](world.md)和[实时网格包](pack.md)。`layout` 与 `world` 可跳过绘制。带外部模型的区域可以导出实时包，由宿主加载资源。完整 OBJ 需要每个可见模型都有本地几何。

查看重复几何的成本时，读 `pack`、`world-pack` 或 `focus-preview` 摘要。一次打包内实际编码了 `encoded` 次网格，`reused` 次直接复用。已经落盘的文件另计。逐件绘制与预算检查照常执行，详见[计数和实测](pack.md#重复几何的成本)。

需要从玩家视角检查造型时，用[本地检查页生成步骤](game-review.md#本地复跑)加载实际 pack。可只重做需要检查的区。选择模型后复制精修模板，把局部路径放回对应区的 edits。共享造型改完要同时复核局部例外。

修改共享预设前，用 [`world-impact WORLD ID FIELD JSON`](world.md#先试一项共享参数)。例如 `"$forge" world-impact worlds/district/world.json harbor:shopSign@1 color '[140,34,92]'`。看 `affected`、`examples` 和 `overridden`，需要完整路径时加 `--all`。加 `--layout` 只看布局。命令不会写回共享文件。

## 什么时候写代码

先查 [现有能力和示例](workflow.md)。需要新的算法或结构联动时，按[作者指南](authoring.md)在项目包新增普通 MoonBit 函数，用 [project/catalog.mbt](../project/catalog.mbt) 登记，重新编译。CLI 和 SDK 都用 `@project.catalog()`。新代码跑 `moon test --target native` 和 `python3 scripts/acceptance.py`，核对原有场景与局部修改后的实际几何。
