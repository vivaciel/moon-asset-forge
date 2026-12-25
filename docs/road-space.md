# 让规则直接使用实际道路

取 `forge land --example` 的全局计划，在 scene 末尾加一项即可。

```json
{"id":"edge","asset":"pine","space":"link","rule":"studio/along@1","params":{"start":2,"spacing":3,"side":3}}
```

`space` 可以是 land.roads 的 id。普通同名空间优先，也可在 spaces 中显式写 `{"id":"bank","road":"link"}` 再引用 bank。仅全局计划顶层支持，所有接受 Path 的登记规则都可用。传入实际铺路格心的世界 XZ 折线，Y 为零，按水平路程采样，沿用 Polyline 的 20,001 点上限。自动绕行和手填折线同样生效。规则摆放后再贴地，仍须通过联合占地和分区回验。批次自身的变换仍会作用于整条路径。

独立批次先采样并为 protect 留出空间。铺路后采样依赖批次和跟随层，再按原 scene 顺序避让。每条规则执行一次。依赖道路的批次不能反过来 protect 选路，改用 land.intent 或独立 slots。用 `land PLAN --preflight` 和 `land PLAN --batch edge` 查结果，`slots PLAN edge` 可把该批采样换成手填点，`land PLAN --expand` 可查实际路线。前者仍参与贴地和避让。改路会全局重算，稳定键只标识采样序号，精修位移用 rebuild 核对。

复验运行 `python3 scripts/road_test.py`。
