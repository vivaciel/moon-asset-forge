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

## 单独取路线与按距离变化

`forge land PLAN --road link` 或 SDK 的 `project.query_land(input,{"road":"link"},book)` 只返回指定路线。points 是实际格心 [X,Z]，width 为请求宽度，cell 为单格尺寸，pavedXZ 为每个格心覆盖的矩形宽深，gap 为净距。仍执行计划采样和选路，不输出地形高度表。可把结果交给脚本计算，再回填 slots。

在 land.bands 按主批次名声明条件，例如对 patch 使用下列一组。

```json
{"patch":[
  {"metric":"height","range":[0,5]},
  {"metric":"slope","range":[0,2]},
  {"polygon":[[1,1],[18,1],[18,14],[1,14]],"inside":true},
  {"point":[14,11],"range":[1,80]},
  {"metric":"boundary","density":[[0,1],[4,1]]},
  {"road":"main","scale":[[1.5,0.5],[3.5,1],[7.5,1.2]],
   "color":{"field":"crownColor","stops":[[1.5,[0,20,0]],[5.5,[100,100,80]]]}}
]}
```

- 每批 1–16 个条件，按顺序取交集，只作用于点名的批次。以主槽中心测量实际地高、所在三角面坡度（升高量除水平距离）、距世界边界、指定点、实际路中心线或多边形边的距离。多边形内正外负，边界算内，可用 inside 为 false 留空。创作范围与加载区无关。整块空地请用 blocks。保护单件和完整姿态 pin 跳过密度与缩放，仍检查区域范围并在该点计算颜色。protect 先参与选路，pin 不改路，整个 protect 批次不能同时设置 bands。
- 曲线 1–64 个递增节点，分段线性插值，范围外用端值。density 是按稳定种子保留原始采样的概率，scale 乘原尺度（连同跟随层和预留），颜色按 RGB 插值并取整，字段要适用于实际资产。同字段后者优先，单件 edits 最后生效。用已有 mix 可另行指定加权资产池。
- 测量在 moves 后、避让前。范围或密度筛掉的键直接进入跳过或阻断，不再自动挪入。通过后若另有避让备选，复查目标处范围与内外；曲线取值仍跟随原采样。用 --id 查看 bands 读数和 bandDefaults。每次筛选和备选分别限制 3200 万次测量工作，过大时简化区域或外部筛选。复验见 scripts/road_test.py。
