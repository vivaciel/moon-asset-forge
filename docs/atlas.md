# 按需读取世界索引

## 起稿时定街区，改稿时找回同一片

在完整仓库根目录运行。给一片地取一次名字，`scene` 用这个名字排建筑，Atlas 也沿用它。下例的江湾有 4 座高楼，旧街有 16 栋低层街屋，两个设计区共用一个加载区。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
A=scripts/atlas.py
mkdir -p out
"$forge" search 街区规划 --out out/街区.json
python3 "$A" index out/街区.json out/初稿
python3 "$A" overview out/初稿 --region
python3 "$A" overview out/初稿 --region 旧街
python3 "$A" query out/初稿 --region 旧街 --limit 1
```

起稿先写下用途、建设年代、预算和希望保留的地标，再选建筑。比如同样是富裕住宅区，滨江公寓可以用整片玻璃和大退距，老城宅院可以留矮墙、树荫和窄巷。同一区里允许多种楼型，给需要独立调整的楼群各设一批，地标用有名字的固定 [slots](slots.md)。更换体块为带立面的组合时沿用原来的资产 ID、底部锚点和占地。先用 [world-diff](land.md) 确认没有挪楼，再看细部。改变行列数会影响规则槽位，已定稿的街道宜先保留槽表。

第一条概览只读目录，列出片区和实际主槽数。指定片区会读取落点所在的分片，按批次列出资产用量、跟随关系、编辑条数和受保护的根数。两种概览都可用 `--offset` 与 `--limit` 翻页，默认 3 条，最多 100 条。更早的索引仍能查询原标注，要自动识别原计划的命名空间，请重新建索引。

**只改这一排的外观。** 先看该批的 `outsideRoots`。值大于零时，整批改色会连带区外物件，`otherRegions` 给出其他命中的设计区。可先按 `query` 返回的 `edit` 单改，也可以在原稿中按区拆分批次。改公共资产前先用 `impact --asset` 检查其他引用。地形避让发生变化时还要复核邻区。

示例中 `街屋` 的 `outsideRoots` 为 0。复制原始计划为 `out/二稿.json`，按批次 ID 找到 `scene[1]` 的 `街屋`，补上 `"override":{"color":[154,112,84]}`。已有覆盖时只补对应字段，使用该资产支持的参数。索引返回的 `plan` 是只读快照，数组下标供这一稿定位，改过顺序后仍用 ID 找回。执行以下两条检查。实测仅 16 项颜色参数变化，20 个落点、种子和资产引用都保持不变。

```sh
python3 "$A" update out/初稿 out/二稿.json out/改色 --batch 街屋
python3 "$A" diff out/初稿 out/改色 --batch 街屋
```

**可选风格手记。** 给 `index` 或 `update` 加 `--notes 文件.json` 即可保存用途、风格和进度。标注不会改动模型。以下直接引用原先的 `spaces`，同名时连 `space` 也可省略。

```json
{"regions":[{"id":"江湾","purpose":"滨江办公","style":"蓝灰玻璃塔楼"},{"id":"旧街","purpose":"住宅","style":"暖色低层楼"}]}
```

- 默认按顶层矩形 `spaces` 的 `position`、等比 `scale` 和 90° 整数倍 `yaw` 计算世界 XZ 范围。跳过折线、道路、空矩形、斜置和倾斜空间，避免把外包矩形中的其他街道算进来。需要自定边界可用下文的 `rect`。显式同名区域优先。用 `{"id":"老城","space":"旧街"}` 改查询名后只列老城。
- 归属按实际世界锚点判断，含边界。跨区、重叠或共边时，一个锚点可能出现在多片，不能直接合计。跟随件按自身位置归属，保护沿用主件。未落下的候选和内部地形不计数量。片区标签与加载区、建筑生成器、材质选择相互独立。

## 无 Python 读取规划结果

从仓库根目录运行。输出名须未被占用。单用 MoonBit 时可直接检查分区、铺路接触与批次来源。

```sh
mkdir -p out
moon run cmd/forge --target native -- land --example > out/plan.json
moon run cmd/forge --target native -- world-plan out/plan.json out/snapshot --snapshot
cat out/snapshot/topology.json
```

`topology.json` 的 format 为 1。zones 给出世界 XZ 矩形和共边邻区，角点接触不算邻区。roads 给出实际铺路宽度、端点、保守外包矩形涉及的分区和直接接触的道路。共享铺路格或共边即计入 contacts，超过 100 万格次或 400 万配对时返回 null，空数组表示已算完且无接触。两种结果都不能证明角色可通行。batches 给出规则、嵌套资产、混排候选、跟随关系和依赖道路，不计内部地形。SDK 从 `Project::plan_snapshot` 返回的 WorldPlan.index 读取，普通 world_plan 跳过索引。

内置示例实测 4 区、27 个实例，地形筛掉 15 个主槽。可在 land.json 查看原因。

下文 Atlas 使用这些数据，再加入作者标注、查询分片、编辑记录和缓存校验。旧索引可只读查询。换了可执行文件要用原计划重新 index，再做编辑或增量复用。原有 world.json、slots.json、routes.json 和各区配方格式不变。

## 使用 Atlas 分片查询

在工具仓库先运行 `moon build --target native --debug`。接下来在任意项目根目录工作，A 指向工具仓库的 scripts/atlas.py。只用 Python 标准库。以下命令用 scripts/atlas_test.py 的 128 区输入。

```sh
python3 "$A" index large.json large
python3 "$A" overview large
python3 "$A" query large --near 530 270 8 --limit 1
python3 "$A" query large --id test2/r66c3
python3 "$A" overview large --zone r4c8
python3 "$A" impact large --road westEast
```

- index 需要新目录，使用同一轮 `world-plan PLAN NEW --snapshot` 固定项目定义、记录实际 routes.json，随后读取全部分区布局，不造网格。NEW/world.json 仍是可精修世界，NEW/plan.json 是展开项目定义的计划。保留原稿。普通 world-plan 不改行为。
- query 支持 --zone、--region、--batch、--near X Z R、--name（主键、资产、规则、批次标注）、--status（edited、protected、corrected、resolved 或作者状态），按主槽世界锚点筛选。--under 主槽或子件路径查后代，--id 支持完整子件路径。默认 3 条，--offset 和 --limit 取页，limit 上限 100。结果中 pick 是可直接给 forge 的参数数组，把末尾 PICK 换成新文件。用 [try-edit 和 accept](accept.md) 继续，原包用 world-pack NEW/world.json PACK_DIR ZONE。
- 需要标注时在 index 命令后加 --notes notes.json。示例见下。未填用途、完成度和已知问题返回 null。区域与加载分区独立。overview 可加 --region、--zone、--road 或 --batch 查邻接、路线、来源和受影响编辑。分区、区域邻接取相交或共边矩形；道路关联分区取铺路外包矩形。道路连接按铺路单元重叠或共边，超过 100 万格次或 400 万配对返回未知。
- impact 和 diff 可选的依赖选择器为 --road、--rule、--batch 或 --asset。impact 预测当前直接依赖、跟随层、现有分区和精修。新位置、被动避让、接缝变化仍未知。diff BEFORE AFTER --road lane 同时核对预测漏项、未改变的候选和意外分区。AFTER 可用另一索引或新计划文件，后者先预检，失效键返回阻断原因。
- diff 校验两份快照文件并全局运行 world-diff、world-audit，读取全部分区。changes 按根及其子树列首项差异，顺序为进出、世界姿态、层级或绑定与契约、参数、仅换区。colorFields 只说明可见的参数差异限于名称以 color 结尾或 band、accent，不能证明几何或材质相同。edits 是独立审计，失效或漂移应先复核。地表切片不当作物件。没有核验自定义代码换版、资源内容、网格、视线或角色通行。需要时接 [观察器](observation.md)。
- check INDEX 默认只统计，可加同样的批次、区域等筛选。用 --config 文件启用独立检查，例如 `{"group":"asset","maxRoots":12,"required":["chairs/mark0/seat"],"connected":[["lane","cross"]]}`。必需键在选区缺失为错误，密度与路面不连通为风险，审美不打分。也可把 scripts 加入 Python 路径后 `from atlas import Atlas`，遍历 `Atlas("large").query(near=(530,270,8))` 自定统计、优先级与报告。每行有 world、nodes、edits 和批次信息，nodes 中为分区内的父子局部姿态。

```json
{"regions":[{"id":"west","purpose":"庭院","rect":[0,0,32,32]},{"id":"east","rect":[32,0,64,32]}],"batches":{"chairs":{"tags":["排椅"],"status":"review"}}}
```

## 成本及可信范围

运行 `python3 scripts/atlas_test.py --keep out/index-check` 生成独立项目和 cost.json。一次本机实测 128 区、23,967 件，建索引约 1.29 秒，含可编辑世界约 40.7 MB。概览实际读 673 字节、零区，近点查询读 181,730 字节、一区，无过滤即使只取一条也读 17,949,816 字节、128 区。ms 为命令主体耗时，不含 Python 启动；read 计 Python 读取的快照字节和分区文件数，不计操作系统缓存与子进程额外读取。未换算 token。

查询针对建索引时的快照，只核对所读分片，不重新扫描原项目或重跑布局。摘要防意外损坏，无身份认证。不要原地改缓存，输入或代码变化后另建索引。在空目录运行也须有对应版本的编译实现。改稿前按 pick 在真实世界上重新定位并核对。

新索引按实际状态记下对应区。--status edited 命中有编辑的所属根，editIds 列前三条路径。跟随件的编辑落在跟随批次上，保护、移动和退让取自其主槽。批次标注的 status 与内置状态同名时按并集筛选。早期缺状态目录的索引仍逐区过滤，重新 index 可缩小读取范围。

`diff BEFORE AFTER --road lane --details NEW.json` 额外保存所有分类键、精修审计与预判。forecast.addedInBatches 是预判批次里新出现的键，missed 只含其他未覆盖的变化，unchangedCandidates 是事前候选中未变的旧键。仅换区单列，不计实际物件改变。Python 可用 `impact(Atlas("base"),"road","lane")` 取全量依赖。

overview INDEX --batch NAME 在新索引里展示原项目引用、子件实现、批次标注与实际落点涉及的区域、分区。区域按主槽中心归属。未提供区域标注时不推断用途。

## 局部试改与正式采用

以下示例从上面的 large 或 scripts/atlas_test.py 的 base 开始，A 指向 scripts/atlas.py。每次选择新目录。query 的 edit 数组可以直接替换 NEW 和 @PATCH 使用。

```sh
python3 "$A" edit large draft --id test2/r66c3 --params '{"crownColor":[12,31,62]}'
python3 "$A" query draft --status edited
python3 "$A" diff large draft --local
python3 "$A" verify draft approved
forge guide approved
forge rebuild approved/record.json large/plan.json again

python3 "$A" edit base one --id chairs/mark0/seat --params '{"color":[50,60,70]}'
python3 "$A" edit one two --near 55 11 0.1 --params '{"crownColor":[12,34,56]}'
python3 "$A" diff base two --local
python3 "$A" verify two adopted
forge keep adopted/pick.json local@1
python3 "$A" edit base higher --id park/one --params '{"height":1.32}' --full
```

- edit 接受 query 的筛选和 --params JSON 或 @文件。只接受唯一命中，不分页选第一项。复用 MoonBit 的单件预览、区内回放和实际参数合并，逐节点要求身份、绑定、父级、种子、姿态、占地（含高度）、连接点不变，其他节点参数也必须不变。只画选中分支及其必要的 SDK 调用。只支持参数覆盖，默认样式。预览包在 DRAFT/preview/pack.json，完整分区可用 world-pack。
- `diff ANCESTOR DRAFT --local` 仅从同一条链的祖先查到后代。核对两份本地快照、运行版本及草稿包摘要，按分片差异读取并比较实际生效的根与子树。changes 是净变化，edits.touched 是期间触及的目标，改回原值时仍有记录。前后倒置、平行分支或改路请用普通 diff。此模式不重算全局、不跑 world-audit，不证明可正式采用。
- 草稿可继续跨区试改，保留完整计划、世界、独立索引及有序补丁。未做全局采样与全区实包校验。verify 对比全量重算的槽位、每个分区配方和布局索引，并从初始编辑值逐轮运行 locate、try-edit、world-pack 和 accept，核对最后隔离包。耗时随轮次与全局规模增长。只有最后的选择、采用记录、可编辑输入和目标区包长期保留。guide 的 source 是历史来源，若 sourceAvailable 为假，请打开 currentInput。record 可独立重建。将 shelf/local@1.json 带到空项目可用 `forge place local@1 - placed`。完整采用见 [accept](accept.md)。
- 要扩大检查范围，直接给 edit 加 --full。它先复核已有草稿轮次，再按原有完整采用路径检查新参数，允许满足原布局规则的高度等改动。真正超限仍拒绝。--full 和 verify 生成正式采用目录，可再从其中的 plan.json 建索引开始新草稿链。尚未核验样式迁移、视线、装配或导航。
- 索引固定项目定义，外部项目文件更新不会自动改变快照。使用新项目定义应从原始输入重新规划。运行二进制摘要不同、旧索引或缓存损坏时先重新 index。局部副本逐文件检查元数据，文件身份、大小、mtime 或 ctime 变化时复查摘要。verify 和 --full 全读核对摘要。仅限可信本地文件系统与确定性实现，期间不要并发修改，无防伪保证。支持 APFS 独立写时复制，其他环境可能完整复制，不用硬链接。
- read 统计 Python 读取的快照内容。zonesRead 对模板与区分片按区名取并集去重，字节和文件次数包含重复读取。shardBytes、snapshotBytes、metadataBytes 分别记录区分片、源 JSON 和其余目录数据。statChecks 统计对已登记文件的元数据检查。work 单列写时复制、普通复制字节、原生输入文件大小及区布局复用数。全量时 fullZones 表示原生规划范围。计数不含操作系统缓存、工具二进制、临时输出与原生内部重复读取量。

## 改路、换算法或重新分区

```sh
python3 "$A" impact large --road westEast
python3 "$A" update large shift.json shifted --road westEast
python3 "$A" update large shift.json shifted-all --road westEast --full
python3 "$A" diff large shifted --road westEast --details changes.json
```

- update 接受完整的新计划。默认沿用旧标注，可给 --notes 文件替换。--road、--asset、--batch、--rule 仅指定对照的预判范围，不约束真实修改或可复用区域。使用含 ref 的计划读取当前项目定义，使用已展开的 plan.json 保持旧定义。输出是新规划快照，旧草稿链不会自动移入。跨计划保留精修应先 verify 原草稿，再用 rebuild 核验新输入。
- 始终重新全局采样、选路、避让、分区并完成每区的绝对与局部回验。随后只对输入变化的区再次导出布局。运行实现、区配方（含全部定义与地表）、区域描述、种子、世界槽位及状态均相同才复制旧分片。未用的资产定义变化也可能保守地触发重建。自写脚本可独立使用 `forge world WORLD DIR --zones LIST.json`，LIST 是非空不重复的区名数组，写 subset.json 和各区 layout.json。
- 默认按分片摘要跳过相同内容，读取有变化的区核对物件。sources 变化时读取全部分片。有精修时仍运行全局 world-audit。检查 ok、edits 和 forecast，特别是预测外的间接挤占。规划失败时不输出。精修冲突留下 ok 为假的待审候选，禁止直接在该索引上续改。纯换区按全局键列 zoneOnly，旧 world-audit 按区判定，带精修的换区需要通过 rebuild 复核。--full 强制重导全部布局，另跑两份 world-diff 规划及完整审计。详细键仍从 diff --details 取得。
- work.planningZones 是完整原生规划区数，layoutsRebuilt 与 layoutsReused 只计其后布局导出阶段。auditZones 为审计两侧区数，worldDiffPlans 为额外重算次数。read 与 afterRead 分别记录两份快照的实际读取，新快照还包含建索引时全读的模板、槽位等。layoutExportBytes 单列临时布局量。测试将道路端点从 z=258 改到 238，更新约 0.95 秒，全量约 2.69 秒。128 区中复用 96 区。605 件退出、637 件新增均在直接依赖预测之外。自动回归逐区比较了两种更新的清单和原型共 384 个文件。日常 update 不生成实包。

## 整图出包时复用未变区

`python3 scripts/atlas.py pack INDEX NEW [--reuse OLD]` 读取完整 Atlas 快照。第一次省略 `--reuse`，以后显式给出上次的包目录。NEW 必须是输入和旧包以外的新目录。直接用 [观察器](observation.md) 读 `NEW/pack-区键.json`。区清单共用 NEW 下的 meshes，整个目录可独立搬走。

在仓库根目录运行下面的复验。只测三区、增删区、换定义和损坏输入用第一条。其余命令接上上文的 128 区用例。

```sh
python3 scripts/atlas_pack_test.py
mkdir -p out
python3 scripts/atlas_test.py --keep out/index-check
A=scripts/atlas.py
python3 "$A" pack out/index-check/large out/packs
python3 "$A" pack out/index-check/large out/second --reuse out/packs
python3 "$A" pack out/index-check/draft out/test --reuse out/packs
python3 "$A" pack out/index-check/draft out/reference
diff -r -x report.json out/test out/reference
python3 "$A" pack out/index-check/shifted out/after-road --reuse out/packs
python3 "$A" pack out/index-check/shifted out/reference-road
diff -r -x report.json out/after-road out/reference-road
```

- 成功仅说明整套 [pack v1](pack.md) 已写出。草稿的 stdout、atlas-pack.json 和 report.json 都有 `draft:true`，仅供预览，正式采用仍走 `verify`。普通索引出包也不产生采用记录。待复核冲突的索引拒绝出包。
- 每次全读核验索引。按区比对已展开模板原始字节（含子依赖、槽位和地表）、全局种子及区描述（含变换、种子输入和有序精修）。其他区和备注不参与本区判断，模板中未使用的定义变动也可能触发重建。用当前快照的实际输入判断，不依赖改动预判。
- 仅支持默认样式、同一运行环境中只依赖快照与编译实现的确定性部件。原生程序摘要变化须重新建索引，旧包实现不同时全区重打。出包在隔离工作目录运行。外部资源仍只交付键与版本，宿主实际文件、联网或依赖环境状态的代码不在保证内。其他样式使用原来的 `world-pack`。
- atlas-pack.json 存版本、实现、输入及文件摘要。给 OLD 时检查旧证据、每份登记清单和全部引用网格，包括退出区。损坏时拒绝，去掉 `--reuse` 可从有效索引重打。仅复制仍需的字节，不共享可写链接。沿用可信本地文件和无并发修改的前提，摘要无法鉴别恶意重写整套证据。
- 重建、复用和退出各举最多四区。report.json 的 actions 对每区记下 fresh（未给旧包）、new（新增）、input（区输入变化）、runtime（实现变化）、reused 或 removed。generated 只列实际调用的原生计数及警告。该报告不参与复用。work.worldPackCalls、instances、encoded 和 reusedEncodings 只统计重新打包的工作。oldBytesRead 包含旧证据、区清单和网格，copiedBytes 与 generatedBytes 只计新目录中的区清单及网格，每个共用网格一次。nativeInputBytes 按调用累计世界与对应模板大小。read 沿用上文快照统计。

一次本机 native debug 实测，128 区共 23,967 件。首包调用 128 次 world-pack，原样重放 0 次，单件改色只重打 r4c8，改路重打 32 区。两次 diff 均无差异，包括单改的 128 份清单与 133 个网格。单改时读了全部 128 区快照和 40,492,644 字节旧包，复制 40,140,607 字节、生成 324,760 字节。命令主体约 235 毫秒，同稿全量约 1,777 毫秒。未计建索引、全局复核与宿主加载。
