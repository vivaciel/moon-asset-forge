# 让规则直接使用实际道路

取 `forge land --example` 的全局计划，在 scene 末尾加一项即可。

```json
{"id":"edge","asset":"pine","space":"link","rule":"studio/along@1","params":{"start":2,"spacing":3,"side":3}}
```

`space` 可以是 land.roads 的 id。普通同名空间优先，也可在 spaces 中显式写 `{"id":"bank","road":"link"}` 再引用 bank。仅全局计划顶层支持，所有接受 Path 的登记规则都可用。传入实际铺路格心的世界 XZ 折线，Y 为零，按水平路程采样，沿用 Polyline 的 20,001 点上限。自动绕行和手填折线同样生效。规则摆放后再贴地，仍须通过联合占地和分区回验。批次自身的变换仍会作用于整条路径。

独立批次先采样并为 protect 留出空间。铺路后采样依赖批次和跟随层，再按原 scene 顺序避让。每条规则执行一次。依赖道路的批次不能反过来 protect 选路，改用 land.intent 或独立 slots。用 `land PLAN --preflight` 和 `land PLAN --batch edge` 查结果，`slots PLAN edge` 可把该批采样换成手填点，`land PLAN --expand` 可查实际路线。前者仍参与贴地和避让。改路会全局重算，稳定键只标识采样序号，精修位移用 rebuild 核对。

复验运行 `python3 scripts/road_test.py`。

## 临街与单件锁定

`forge search 临街` 或 `forge show studio/frontage@1 --example`。两侧各写一个批次。例如把下列批次用于有 main 道路的全局计划。

```json
{"id":"left","asset":"post","space":"main","rule":"studio/frontage@1","params":{"side":-3,"gaps":[[4,5]]}}
```

默认右侧，side 为 left 则自动选左侧。按实际铺路格宽、单位占地或预留和 land.gap 估算侧偏及间距，均至少 3 米，起始里程至少 1.5 米且不小于沿程半长。显式数字优先。额外变换、弯角和斜路还需查看实际避让结果，局部 -Z 面向路心。负 side 在左侧。face 可选 road、tangent 或路径坐标系的 [X,Z]。gaps 按中心里程闭区间跳过，mark 序号不重排。预留完整空地还需用 land.blocks 或占地保护。拐点采用出段切线，注意弯道相交、实际道路宽度和外侧越界。用 [intent](intent.md) 指定单件必留或允许退让。

`land PLAN --id left/mark0` 对已放件给出 pin。将整条 pin 加到计划顶层 moves 数组可锁定主件贴地前的世界位置、旋转和尺度，跟随层一起移动，地高仍按新地形计算。只锁位置可继续用原 moves.position。改线后若键消失、与道路冲突会拒绝写出。保护上游独立对象才用 protect。
