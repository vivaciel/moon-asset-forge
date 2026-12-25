# 核对两稿世界里的实例编辑

改道路、分区线、父件或模板后，在采用新稿前运行 `forge world-audit BEFORE.json AFTER.json`。两份输入都用原有的 [world 清单](world.md)，各自的模板路径相对所属清单。检查读取所有区，包含模板和分区上的普通 `edits`。只需布局，不需要相机、网格、手记、旧选择或 `refine.at`。原文件始终只读。

`world-audit` 只检查两稿间的编辑漂移，若要将已采用的普通编辑带入下一版全局计划，用 [world-preserve](preserve.md)。

## 先复现一个会误改的例子

从仓库根执行，给测试脚本一个未使用的输出目录。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
python3 scripts/drift_test.py --keep out/audit
"$forge" world-audit out/audit/before/world.json out/audit/after/world.json
"$forge" world-find out/audit/after/world.json z11 --id lights/mark2/shaft
"$forge" world-audit out/audit/before/world.json out/audit/after/world.json --follow
```

这里用原有逐区编号作对照。两稿沿 888 米道路的 148 处灯位完全相同，只有 z10 和 z11 的分界从 407 米移到 414 米。原本涂红的 z11 区 `lights/mark3/shaft` 路径仍能成功构建，红色却从 428.5 米落到 434.5 米。对照脚本逐处核对实际布局，用两次 `world-build` 的 OBJ 红色顶点独立验证了这 6 米差距，另外 22 区的布局逐字节相同。

第一次核验返回 `ok:false`，`issues[0].kind` 为 `moved`，`distance` 为 6。原位置的候选是 `lights/mark2/shaft`。可用 `world-find` 查明实际父件，再决定留在原位置还是跟着当前路径。若作者明确允许这一稿的所有编辑随原对象移动，才选 `--follow`。此例返回 `ok:true`、`followed:1`，仍在 `moves` 列出位移。

## 机器读取

**先检查进程成功退出并且 JSON 的 ok 和 complete 都为 true。** 完成检查后即使发现冲突也会正常返回 JSON。命令或世界清单本身无效时按原 CLI 约定非零退出。核验不自动移动编辑，也不改写任何版本。

- `policy` 默认为 review。按区键和区内路径找同一对象，比较沿实际父链解析的资产名、代码来源、项目引用、声明占地、组合直接子件和生成器非 RGB 默认值。世界位置使用实际子件锚点，经过父链和区变换，计三维欧氏距离。大于 0.000001 米列为 moved。`--follow` 只允许上述身份保持的位移。它不允许悄悄丢掉编辑字段。
- `edits` 是旧稿已构建的普通编辑条数，`added` 和 `modified` 统计新增编辑和原目标修改过的参数补丁。主动改色可以通过，只要目标、位置和原覆盖字段符合策略。核验不判定颜色是否合心意。检查不把摆位 override 或 childDefaults 计为普通编辑。
- `conflicts` 是待处理事项数。`issues` 最多六条，`omitted` 是未显示数。`before` 与 `after` 给出同键目标、资产和世界坐标。identity 表示绑定变化，missing 表示区或路径消失，removed 表示对象仍在但实例编辑被移走或删除，fieldsRemoved 表示部分字段不再显式覆盖。新旧稿中任何区构建失败会产生 invalid，`complete:false`。模板缺失、重复编辑、过期目标、越界或预算错误都须先修复。失败区的变更统计可能不全。
- 检查完整时，按旧位置和相同资产、来源查找候选。`candidateCount` 给出数量，`atPreviousPosition` 最多列三条，`ambiguous:true` 表示多解。候选仅作线索，需另查父链。即使新稿明确改了编辑路径或区键，仍会列为待复核。跨区实例路径可能重复，工具不会凭相同名字自动迁移。
- `zones` 统计两稿区键的并集。布局节点、区变换、区范围、引用、编辑变化或无法核验的区在 `affected` 中，默认最多 24 个，完整数量看 `affectedCount`。允许的位移只列前六条，总数看 `followed`。`--all` 展开区列表、全部冲突和允许的移动，仍保留每个位置的三条候选上限。

## 适用范围

稳定键和版本的业务含义由作者保证。同名、同来源、同位置和同绑定的资产如果在宿主中被替换，或作者只更换内部代码而不升级版本，工具无法识别。姿态变化会反映在区影响中，当前位置策略只约束世界锚点。未比较样式、生成网格、未实例化的全部定义或外部模型。`ok:true` 不能证明视觉结果不变，也不能据此跳过打包。

CLI 的两稿都用当前项目目录和同一份已编译的代码。需要跨项目版本比较时，先分别冻结模板，或用 SDK 为两稿提供各自的索引。请保留旧稿依赖，两个清单若仍指向同一份已被覆盖的模板，就无法复原旧值。

MoonBit 入口为 `before.audit(after, book, load_before, load_after, follow=false, all=false)`。两个 World 由 `@recipe.World::new` 创建。加载函数分别接收相对路径并返回 `(raw, project.expand(raw))`，独立配方可传 `(raw, raw)`。每稿按模板路径缓存，逐区比较两版场景，查旧位置时按需重建覆盖该位置的新稿分区。调用和无绘制验证见 [SDK 回归](../tests/audit_test.mbt)，命令行反例见 [脚本](../scripts/drift_test.py)。
