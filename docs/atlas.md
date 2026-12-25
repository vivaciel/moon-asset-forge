# 按需读取世界索引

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

运行 `python3 scripts/atlas_test.py --keep out/index-check` 生成独立项目和 cost.json。一次本机实测 128 区、23,967 件，建索引约 1.13 秒，含可编辑世界约 40.7 MB。概览实际读 499 字节、零区，近点查询读 181,258 字节、一区，无过滤即使只取一条也读 17,949,344 字节、128 区。ms 为命令主体耗时，不含 Python 启动；read 计 Python 读取的快照字节和分区文件数，不计操作系统缓存与子进程额外读取。未换算 token。

查询针对建索引时的快照，只核对所读分片，不重新扫描原项目或重跑布局。摘要防意外损坏，无身份认证。不要原地改缓存，输入或代码变化后另建索引。在空目录运行也须有对应版本的编译实现。改稿前按 pick 在真实世界上重新定位并核对。

新索引按实际状态记下对应区。--status edited 命中有编辑的所属根，editIds 列前三条路径。跟随件的编辑落在跟随批次上，保护、移动和退让取自其主槽。批次标注的 status 与内置状态同名时按并集筛选。早期缺状态目录的索引仍逐区过滤，重新 index 可缩小读取范围。

`diff BEFORE AFTER --road lane --details NEW.json` 额外保存所有分类键、精修审计与预判。forecast.addedInBatches 是预判批次里新出现的键，missed 只含其他未覆盖的变化，unchangedCandidates 是事前候选中未变的旧键。仅换区单列，不计实际物件改变。Python 可用 `impact(Atlas("base"),"road","lane")` 取全量依赖。

overview INDEX --batch NAME 在新索引里展示原项目引用、子件实现、批次标注与实际落点涉及的区域、分区。区域按主槽中心归属。未提供区域标注时不推断用途。
