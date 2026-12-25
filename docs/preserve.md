# 让已采用的局部编辑跟着计划重建

适用于 [world-plan](world-plan.md) 生成的世界。保留基线旁的 `plan.json` 和原区模板。把明确选用的世界副本传给命令，预览不会自动进入记录。普通配方仍用 `reapply`，手工分区世界可能重名，只用 [world-audit](drift.md) 核查漂移。

## 这轮马上要重建

```sh
forge world-preserve base/world.json base/red.json next.json rebuilt
```

左边是修改前的基线，中间是采用后的完整世界清单，右边是下一轮全局计划。结果写到新目录。检查进程成功且 `ok`、`complete` 都为真，再采用 `rebuilt/plan.json` 作为手写计划的新起点。对应世界在 `rebuilt/world.json`。只用 `focus-apply` 打印的本轮增量替换整条编辑会丢掉以前的其他字段。

## 脚本每次从零生成

在采用时保存证据。下例蓝稿改了三个字段，红稿仅改其中的颜色。第二次以蓝稿为基线。

```sh
forge world-preserve base/world.json base/blue.json --snapshot one.json
forge world-preserve base/blue.json base/red.json --snapshot two.json
forge world-preserve --from one.json next.json first
forge world-preserve --from two.json first/plan.json second
forge world-preserve --from two.json second/plan.json verify
```

逐步检查成功标记。最后一步应为 `applied:0`，`already:1`。若脚本已经生成带蓝稿编辑的计划，直接对它重放第二份记录。若所有改动来自同一基线，也可从最初基线与累计红稿一次捕获。后者会同时保护三个字段，下一轮主动改细分时会报冲突。分轮处理可把新细分放进第二轮的输入。

记录只保存差异目标的覆盖、生效参数、父链、种子、来源与世界姿态。它可离开旧目录使用，CLI 校验内容摘要，损坏时需从可信的基线和采用稿重取。不要编辑快照。输出另存 `snapshot.json`，`report.json` 有输入来源、逐字段状态与所有问题。输入脚本和原文件保持原样。

## 怎么判断

- 只迁移基线至采用稿间有变化的普通编辑字段。未改变的字段跟随下一稿。按子规则、参数分别合并 `rules`。比较显式存在性、覆盖值和实际生效值，相同则跳过。取消覆盖时还要回验继承值。第三种状态视作冲突。
- 先核验基线模板确由相邻计划生成。新稿按全局摆位键定位，核对生成规则或跟随来源、父链资产与引用、种子和世界姿态。仅换区可以继续。换绑定、移动或删除需复核。报告里的旧位置候选仅供查找，绝不就近套用。
- `applied`、`already` 以字段计，`migrated` 以跨区目标计。冲突处保留下一稿，安全字段继续。重新构建对应分区并核验最终值，若取消覆盖后继承值不对，回退该字段并重新核对其余字段。组合无法构建或再次失效时回退该区并列出 `rollback`。再用合并后的全局计划回验。输入本身失效时先修输入，例如删除目标时还留有悬空编辑。
- `refine`、直接改区模板或区域描述不自动搬运。遇到这些变化会提示复核。摘要只列前三项问题，`omitted` 为省略数。单看审计通过或机位像素数相同都不能证明颜色已保留。
- `dependencies: resolved now` 表示依据捕获时的目录和编译实现。原项目在捕获前被覆盖时无法恢复历史。采用时就取快照，另留源库、代码版本与实际包。重放用快照中的旧证据和新稿自己的依赖，仍要能构建新稿。快照不备份整个项目。几何、外部模型与独立样式未核验，用同一 STYLE 的实际 pack 另行检查。

SDK 用 `Project::capture_world` 接收原计划、两个 World、读取双方原始模板的回调与目录。`Project::preserve_world` 接收记录、新计划和目录，返回 input、plan 和 report。SDK 调用者自行管理持久化和完整性，CLI 另加文件摘要。

复测 `python3 scripts/preserve_test.py --keep DIR`。沿用港口店屋，普通招牌从米色改蓝、倒角 0.05、细分 3，再只改红。扩区重建后核对全部 30 份网格和 222 条实例，另验独立改细分、冲突、跨区、删除、失效依赖及损坏记录。
