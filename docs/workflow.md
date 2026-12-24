# 从项目目录到单实例精修

这里用三个场景检验同一件事。新接手的 Agent 从搜索词出发，能否找到已有成果、组合复用，最后只改一件物体。旧版小院继续承担兼容性回归。最短的上手流程见 [SKILL.md](../SKILL.md)。

## 先复现再拆开看

在仓库根目录运行。生成场景只需要 MoonBit 和本机编译器。下方最后一组预览命令另需 [预览依赖](verification.md)。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
"$forge" list 双砖
"$forge" show paths:panel@1
"$forge" build examples/promenade.json out/promenade
"$forge" list 星盘
"$forge" show atlas:instrument@1
"$forge" build examples/orrery.json out/orrery
"$forge" find examples/orrery.json /planet
"$forge" build examples/orrery-edited.json out/orrery-edited
"$forge" build examples/lamps.json out/lamps
"$forge" freeze examples/orrery-edited.json > out/locked.json
"$forge" build out/locked.json out/clock
cmp out/orrery-edited/layout.json out/clock/layout.json
cmp out/orrery-edited/scene.obj out/clock/scene.obj
```

### 把整条路段再铺一次

![由六个路段拼装，后排中间的路段单独改变砖色和方向](promenade.png)

1. [weave](../examples/weave.json) 的 pair 由两块青砖组成，尺寸为 0.24 × 0.06 × 0.24 米。
2. [paths](../project/paths.json) 用 ref 引用它。路段 panel 的 floor 子节点调用铺地规则，排出三列两排方块。组合锚点 [0.36, 0, 0.24] 把左后角为原点的排布转为底面中心锚定的单元。
3. [promenade](../examples/promenade.json) 只导入 panel，仍用同一条铺地规则把路段排成三列两排。共 6 个路段、36 个方块、72 块砖。删除 edits 可恢复全青色编织纹。保留 edits 时，只有 walk/r0c1 下的砖改色并取消交替旋转。
4. 要同时改 6 段路，在 slab 的 params 加入 `"rules":{"floor":{"alternate":false}}`。改共享定义则在 paths 的 floor.params 修改。单个目标的 edits 最后生效。rules 按直接子规则 ID 和字段合并，普通参数传给该组所有后代生成器，必须全部兼容。混合材质组合建议用 find 找到具体部件再改。

### 同一台星盘，只换一颗星的造型

![左为原始星盘，右为只改右前方星体的版本](orrery-pair.png)

[原配方](../examples/orrery.json) 只导入 atlas:instrument@1。底座、星球、扭纹轴、轨道和尖晶来自 [通用车削预设](../project/turnery.json)。[星盘装配](../project/atlas.json) 中，环形规则把 10 颗尖晶排进一个卫星台，再把整个卫星台排 6 次。长短刻度共用名为 chapter 的局部空间。对照测试将它向上移 3 厘米，只有 60 个刻度随动。

[精修配方](../examples/orrery-edited.json) 增加一条编辑，沿用 `clock/system/slot0/planet` 的锚点和 0.36 米半径。调整截面、颜色、扭角、棱数和高度后，右前方的球变成红色尖晶。两版都有 204 个节点。测试逐项比较了所有节点的 ID、父子关系、资产、变换与种子，并确认另 203 个节点的参数也一致。三角形数由 30,048 变为 29,736。

### 从星盘借四个预设做灯

![三盏灯用同一组合，后两盏单独改变灯罩形态](lamps.png)

[灯具配方](../examples/lamps.json) 复用 drum、spindle、halo 和 pearl，分别作为灯座、灯柱、连接套和灯罩。这里又用到最早的矩形铺地，整盏灯提供矩形尺寸，所以可以直接沿展台摆三盏。后两个 glass 实例改成扭纹和褶边。灯具是顶点色几何，预览里的光源由查看脚本提供。

可选重渲染，以下假设已按验收记录安装 out/viewer 环境。

```sh
out/viewer/bin/python scripts/preview.py out/orrery/scene.obj --eye .87 1.1 1 --compare out/orrery-edited/scene.obj --output out/pair.png
out/viewer/bin/python scripts/preview.py out/lamps/scene.obj --eye .2 .36 1
out/viewer/bin/python scripts/preview.py out/promenade/scene.obj
```

## 给项目添加定义

- CLI 从当前工作目录的 `project/*.json` 和 `examples/*.json` 非递归读取，按目录及文件名排序，再加载 [forge.index.json 显式登记的配方](discovery.md)。只在全局检索、项目 show 和解析项目引用时发现文件。生成器与规则来自应用编译时登记。独立配方可从其他目录读取。建议把草稿、快照和导出物放在 out，目录中损坏的文件会影响项目索引。
- 一个库文件至少包含 assets 数组。namespace 默认取文件名去掉 .json，version 默认字符串 1。可在 about 中按本地 ID 写 purpose、tags。参考 [paths.json](../project/paths.json)。目录按名称、用途、标签等文本匹配，先列组合再列预设和登记项。
- 完整引用形如 `{"id":"myPair","ref":"weave:pair@1"}`。库内子节点按本库 ID 绑定，要跨库先用 ref 起本地名。相同短名可并存，相同完整 ID 冲突时报出两个来源。版本缺失不回退。只展开依赖闭包，检查导入循环与组合循环。层级上限为 32，每个场景最多 20,000 个节点、40,000 次子项调用，另有单规则和网格预算。
- 精确版本选择本地定义。同一版本文件被原地编辑时，下一次构建跟随变化。固定交付用 freeze 保存解析后的 JSON，再保留对应的代码修订和工具链。快照包含已引用的配方定义，仍需要登记的算法。外部模型继续由宿主加载。若发布新行为，应另登记版本并保留原定义。
- 在其他 MoonBit 应用中，按 [CLI 读取逻辑](../cmd/forge/project.mbt) 创建 `@recipe.Project::new()`，逐份调用 `add(doc, default_name, origin)`，再把 `project.expand(data)` 交给 `@recipe.build`。读取目录和写文件都由应用负责。
- 顶层和组合都可声明 spaces，包含 id、width、depth 和可选变换。规则节点选用 space 或内联宽深，不能两者同时写。空间按当前父级查找，先应用规则节点的局部变换，再应用空间变换和父变换。规则结果键来自行列、候选点或槽位，路径由每层名字和键拼接。
- `show forge/lathe@1.0.0` 给出参数范围。profile 每行依次为高度比例、半径比例和辅色权重。首尾高度为 0 和 1，严格递增。cut、ribs 控制凹槽，twist 控制整体扭角，bore 用于贯穿孔。通过 [Structured 字段及登记示例](../library/radial.mbt) 可添加自己的复杂参数校验。
- 实例精修先合并参数，再调用同一生成器的描述函数。只有尺寸、圆形半径和锚点保持一致才放行。树高与收冠比例可改，改变半径或砖宽会报出路径。要改变真实占地，另建预设并让规则重排，或把重要对象移出批量排布，用显式 ID 固定放置。外部资产没有本地几何参数。

## 已知边界

当前用声明的排布信息保护布局。环排用外接圆保留外沿余量，并按扇区投影检查相邻间距。矩形组合会检查子盒范围。圆形占地没有垂直上限，抬高、倾斜或更换轮廓后仍需检查穿插。独立规则分支间没有全场碰撞求解。改变布局拓扑时槽位 ID 表示逻辑位置，不能保证原来的物体仍在原地。

目录只做本地文本检索，未做语义检索、动态插件加载或引擎接入。另有一次[展厅独立盲测](refinement.md#展厅盲测)，只覆盖一次新使用者任务。参见 [验收脚本](../scripts/acceptance.py)。
