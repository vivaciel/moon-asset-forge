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
- 这里仍会全局采样，不造网格。自动划区只检查总边界，显式分区要求矩形落在同一区。它不会替作者检查新物件实际几何、竖向空间、坡面支撑或插入后的重新分区。选好后把真实资产和点位写进新计划，运行 `world-plan PLAN NEW` 和 `world-diff BEFORE_PLAN PLAN`。

复验运行 `python3 scripts/intent_test.py`。
