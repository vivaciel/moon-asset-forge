# 接手速查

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
