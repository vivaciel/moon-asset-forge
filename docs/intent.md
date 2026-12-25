# 建模前试算空间

以下 forge 指编译后的 CLI，先用 `forge land --example` 取计划。也能在已有全局计划中使用。

```sh
forge land PLAN --space '{"size":[2,3],"points":[[15,7],[15,12]]}'
forge land PLAN --space '{"size":[2,3],"rect":[0,0,32,16],"step":1,"limit":4}'
```

可把相同对象存入文件，改传 `--space @ask.json`。SDK 调用 `project.query_space(input, request, book)`。

- 在世界 XZ 检查以点为中心的轴对齐矩形，size 是宽和深（米）。检查已选路线、禁区、通过筛选的主槽及跟随层的联合占地或预留。即使原计划主动关闭避让，查询仍按实际保留项试算。gap 默认沿用地形净距，可提高，贴边按现有 1e-8 米容差判定。
- 直接给 1–64 个 points，按输入顺序查看 fits、占地 bounds 和首个 blockedBy、blockingBounds。也可给 rect（最小 X、最小 Z、最大 X、最大 Z），整个占地须在范围内。从左上界各内缩半宽、半深，按 step 先增 X 再增 Z，最多 65,536 个样点，默认找到 5 项即停，limit 可为 1–32。samples 是采样总数，tested 是实测数。空结果只表示这些采样没找到。空间索引和检测另有限额，过大时缩小搜索。
- **默认是独立备选**，彼此可能重叠。要同时放多件，在 rect 查询加 `"separate":true`，按扫描顺序贪心保留，候选彼此也遵守 gap，数量不保证最多。position 是地面世界坐标。无额外变换、自动贴地的主批次直接把 slotPosition 复制到 slots 的 position，Y 为 0，避免重复加地高。若已使用 absolute，请自行指定世界 Y。无 land 时没有地面采样，height 为 null。
- 必留项有冲突时也可原地问备选。若返回 blocked 和警告，试算只避开已保留项和道路、禁区，冲突项未占位，原计划仍被阻断。无有效路线、无效策略等采样错误仍拒绝。
- 这里仍会全局采样，不造网格。自动划区只检查总边界，显式分区要求矩形落在同一区。它不会替作者检查新物件实际几何、竖向空间、坡面支撑或插入后的重新分区。选好后把真实资产和点位写进新计划，运行 `world-plan PLAN NEW` 和 `world-diff BEFORE_PLAN PLAN`。

复验运行 `python3 scripts/intent_test.py`。

## 指明哪些主槽必须保留

```json
{"intent":{"avenue":{"onFail":"skip"},"avenue/gate":{"onFail":"error"}}}
```

把以上字段并入计划的 land。单个主槽覆盖批次策略，未指明的沿用 land.avoid（默认 skip）。没有备选时，error 要求原位放下，否则整份计划拒绝写出。skip 允许放弃。手填 slots 默认仍可被过滤，旧计划会提示首个意外跳过的手填键。已有 edits（含跟随件）、moves、protect 不允许被 skip 悄悄丢弃。omit 主动舍弃，不可与必留冲突。avoid 为 off 时仍可自写取舍，不接受 intent。

error 本身不改变道路或优先级。确需优先占地并允许自动路绕开时另加 `"protect":["avenue/gate"]`。固定 mode 为 line 的路不会绕行。无法铺路会在采样阶段报错。

```sh
forge land PLAN --preflight
forge land PLAN --id avenue/gate
forge land PLAN --skipped --limit 5
```

SDK 用 `project.preflight(input, book)`。读取 JSON 的 ok 判断能否生成，规划冲突本身作为正常查询返回。stage 为 sampling 时尚未完成采样，placement 汇总主槽的 placed、skipped、blocked，每类问题最多展示三例。explicitSkips 计明确策略和 omit 的放弃，implicitSlotSkips 计未单独指明策略的手填跳过。详情用 --id，--skipped 也含被阻断项。通过占地检查后进入 replay，继续检查区界、实例预算和编辑，verified 表示与 world-plan 同源的无网格验证通过。没有 land 的全局计划也可预检，terrain 为 false、avoid 为 off，不做贴地与自动避让。仅关闭避让则仍贴地。预检仍需解析整个计划，不生成 OBJ 或包，也不检查可见性。

## 只试作者允许的退让

把以下策略放在 land.intent。这里同一批可以共用步骤，单键覆盖整条批次策略。

```json
{
  "avenue":{"onFail":"skip","try":[{"offset":[0,0,2]},{"scale":0.8}]},
  "avenue/gate":{"onFail":"error","try":[{"offset":[0,0,5]},{"position":[0,0,0]},{"offset":[0,0,1.7]},{"offset":[0,0.1,1.7],"scale":0.8},{"position":[20,0,12]}]}
}
```

先按原有保护优先级和采样顺序保留所有能原位落下的对象。其余按采样顺序各自尝试 1–16 步，第一个满足地界、道路、禁区与实际联合占地净距的方案生效。不挪已保留物件，不重算路线，不回溯。仍无解才执行 onFail。protect、moves 锁定位置，omit 明确舍弃，均不尝试备选。没有 try 就只看原位。

- 每步都相对最初的主槽，offset 按世界轴平移，position 直接给世界位置，两者只选其一。Y 在自动贴地时是偏移，absolute 批次才是绝对高度。scale 是原有缩放的 0.05–1 倍，可单用或与位移合用，整件、跟随件及预留围绕主槽原点一起缩放。跟随件共用主槽地高。种子、角度和选型不重抽。
- 原始主槽和跟随层锚点仍须在地图内，规则和预留本身须合法。显式 intent 会检查整个联合占地是否越界。每轮尝试按家族成员累计，最多 200,000 次，仍受原净距工作量限制。后续分区、编辑、参数和预算回验失败会报错，不再回头换备选。
- `land PLAN --preflight` 的 placed 只计原位，resolved 计成功备选。写出后，land.json 的 kept 包含两者。先看少量 resolvedExamples 或 blockedExamples。只读关键项可用以下分页，默认 5 项，每页最多 100 项。SDK 的 `project.query_land` 用同名 status 字段，和 batch、near、limit、offset 取交集。旧 --skipped 包含 blocked 和 skipped，--status skipped 只取允许跳过的项。
- `--id` 中 world 是最终姿态（失败时展示原位），original 是尝试前的姿态，step 从 1 开始，rejected 按顺序列出原位和先前每一步的阻挡者。near 按显示的姿态查。新计划里的 edits 随键走，已有精修要核验位移时用 [accept 和 rebuild](accept.md)，自动贴地主件的 --follow-ground 取实际选中位置与姿态作证，不能借机改 XZ 或缩放。

```sh
forge land PLAN --status blocked --limit 10
forge land PLAN --status resolved
forge land PLAN --id avenue/gate
```

跑 `python3 scripts/intent_test.py --keep out/intent-check`（新目录）。retry.json 的固定路穿过原位，第一个备选让给原本能放的 avenue/later，第二个越界，第三个净距不足，第四个落在 XZ 为 15、8.7 的坡地。pressure.json 可验证 681 项冲突中直接取出 7 项阻断。
