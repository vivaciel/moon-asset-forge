# 把带材质的静态模型交给游戏引擎

在完整项目里使用 Node.js 22+，导出只需 Node 自带模块。[网格包](pack.md)已有几何、层级与材质，无需重建或在引擎里逐件贴图。只有 OBJ 时，请从源配方重新 `pack`。用新文件名，保留原稿。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
"$forge" pack examples/luggage.json out/cases worlds/lacquer.json
printf '%s\n' '{"finishes":{"paint":"chippedPaint","gold":"steel","hide":"fabric","jade":"glass"}}' > out/cases/views.json
node scripts/glb/export.mjs out/cases/pack.json --views out/cases/views.json -o out/cases.glb
```

已有交互预览就沿用它的 `views.json`。材质名是 `steel` 等[写实表面名](../scripts/inspector/finishes.json)时可省略 `--views`。显式 `finishes` 优先，单独给某个名字填 `"base"` 可恢复该材质的原始粗糙度和金属度。命令返回文件大小、节点、网格、材质、贴图数量和警告。

- 每次读一个 pack 或分区包。保留局部变换、米制、父子关系、实例名、种子和资产 ID。分区包另加区变换根。缺失原型、外部模型引用或循环层级会中止。相同网格、材质和纹理偏移共用一份 glTF mesh，目标引擎的批处理需要另设。
- 普通材质保留底色、粗糙度、金属度和顶点色。写实材质改用与交互预览同源的 256×256 贴图。颜色转线性后相乘。嵌入颜色、切线空间法线、遮蔽/粗糙度/金属度三张 PNG。剥落旧漆和喷漆金属按漆面覆盖率合并单色顶点和底色，缺口分别露出灰水泥和金属，整面保持不透明。多色网格或超过 16 种独立漆色后，缺口也会随底色着色，命令会提示。
- 按模型局部米制与面朝向生成盒投影 UV，再拆分接缝并写出切线。实例缩放会缩放纹理，曲面与斜角可能显出接缝，细节分辨率和重复图案需要在游戏距离复核。
- 只交付静态资产。预览的灯光、天空、反射算法、发光窗、风、水流、LOD 和画风不会写入 GLB。对应的旧特效材质按 pack 基础参数保存。宿主要布置自己的灯光和反射环境，尤其要复核金属和玻璃。没有生成角色、蒙皮、骨骼动画或物理碰撞。

## 给同一材质槽里的箱扣单独换表面

直接使用编辑器保存的 `views.json` 即可。下例把箱体设为喷漆金属，金属扣共用拉丝薄板。第一只箱子左侧的第一个扣子改用氧化钢，第二个恢复原始材质，其余扣子不变。

```json
{
  "finishes":{"paint":"paintedMetal","gold":"sheetMetal","hide":"fabric","jade":"glass"},
  "finishPaths":{"pair/r0c0/leftBuckle0":"oxidizedSteel","pair/r0c0/leftBuckle1":"base"},
  "weathering":{"age":0.32,"spots":0.18,"slots":{"paint":{"age":0.58,"spots":0.74}}}
}
```

`finishPaths` 按编辑器允许换表面的实例完整 `id` 精确匹配，导出分区包时在路径前加上分区 ID 和 `/`。只接受写实表面名或 `base`，优先于 `finishes`。单件沿用原槽底色。新旧、斑点等独立数值填到 `weathering.paths` 下的同一路径。删掉单件的表面和数值条目后重新跟随整槽。

父级路径不影响子件，其他分区的设置可以保留在同一份文件里。没有匹配到本包可编辑实例的路径会被跳过，导出报告汇总数量。遇到提示时可先核对分区 ID、部件名，以及是否选到了灯光或植被等特殊对象。

[木纹与陶瓷](real.md#木材布料和陶瓷)使用颜色、法线和 ORM 贴图。薄布的逆光散射在静态 GLB 中用双面透明近似，导出会提示。也可读材质的 `extras.clothTransmission` 在引擎中实现透光。

## 带走编辑器里调整过的新旧和斑点

将[交互稿](real.md)保存的机位文件直接交给 `--views`，不用逐件重配。手写时，下面这份旅行箱设置让箱面比金属扣和织带更旧、斑点更多。

```json
{
  "finishes": {"paint":"chippedPaint","gold":"steel","hide":"fabric","jade":"glass"},
  "weathering": {"age":0.32,"spots":0.18,"slots":{"paint":{"age":0.58,"spots":0.44}}}
}
```

- `age` 控制新旧程度，`spots` 控制局部斑点，均为 0 到 1。槽名取自 pack 的 `materials`。只写某槽的 `spots` 时沿用整场的 `age`。可选的 `detail` 调节[近景纹理](real.md#近看时先分清轮廓和表面)，支持的六种材质会在导出时复用预览的基础颜色、法线和 ORM 贴图。`gloss` 增强[四种金属表面的光泽](real.md#按表面选金属)，写入 ORM 绿色通道。锈区受金属度遮罩保护。环境探针、实时板边高光和墙脚积垢留给引擎。空对象 `{}` 启用可调材质的默认值。省略 `weathering` 或传旧的数字写法保留原来的贴图和位置。编辑器从旧稿只改一个槽时保存的 `legacy` 数值会继续应用到其余槽。
- 可调材质按完整实例 ID 在 16 组贴图偏移里选一组，移动、重排、换加载区时纹理跟着同一个 ID。雨后水泥、住宅和玻璃塔楼保持原位，让积水和楼层对齐。纹理偏移只增加 UV 数据和网格引用，位置、法线、切线和索引继续共用。引擎载入后可能为不同 UV 建立独立顶点缓冲。
- 同一表面和相同的有效新旧、斑点、纹理与光泽设置复用贴图。两种漆面还会按实际底色分别烘焙颜色图。即使底色相同，斑点或新旧不同也会独立保存。大场景尽量先改整场，只给需要区别的材质槽设置例外。大量不同设置会增加生成时间和文件大小。

## 实机复核

`node scripts/glb/export_test.mjs` 检查双砖与旅行箱的层级、复用、颜色、贴图通道和错误路径。可选浏览器探针需要本地安装 playcanvas、playwright-core 与 Chrome。按实际路径设置 NODE_PATH 和 CHROME。传入机位文件时使用 `views` 的第一项，省略或给 `-` 则自动取景。末尾可加新 PNG 文件名。

```sh
node scripts/glb/playcanvas_probe.cjs out/cases.glb - out/cases-playcanvas.png
```

本地以 PlayCanvas 2.25.0、Chrome 159 和 WebGL 2 实际加载旅行箱 64 个可绘制实例、17 个网格和 13 张贴图。Khronos glTF Validator 2.0.0-dev.3.10 校验该文件及无贴图小院均为 0 错误、0 警告。探针只用一个方向光和环境色，固定 1280×720，预热 15 帧后统计 90 次浏览器帧间隔和末帧绘制次数。保留层级的小院实测 1,771 次绘制。反射环境、动态阴影、角色开销、设备帧率与正式场景仍需单测。

用上面的可调材质再测同一对旅行箱，GLB 共用 17 份位置数据，得到 55 个带不同 UV 的网格引用，仍为 13 张贴图。改用单件箱扣示例，PlayCanvas 导入 64 个可绘制实例、55 个网格、7 种材质和 16 张贴图。两份文件均为 0 错误、0 警告。对未指定 `weathering` 和旧数值 0、0.54、1 分别复测，本地导出结果均与 `9630062` 对应文件逐字节相同。

### 重复建筑较多时

对同一个文件和机位再执行一次 `BATCH_METRES=32 node scripts/glb/playcanvas_probe.cjs out/cases.glb`，比较 `calls`。这会在 PlayCanvas 中把相邻、材质兼容的静态物件合并绘制，GLB 原件保留。数值是批次包围盒的最大边长（米），按场景调整；常规导入默认不开。整组可见时可能会把屏幕外的部分也提交，注意检查内存、加载时间和实际帧耗时。

游戏中已加载资产时可以复用以下部分。示例假设整份文件只放静止建筑。需要单独移动或换材质的门、角色和开关灯应留在组外。

```js
const root = asset.resource.instantiateRenderEntity()
app.root.addChild(root)
const group = app.batcher.addGroup('static', false, 32)
for (const component of root.findComponents('render')) {
  component.batchGroupId = group.id
}
```

[住宅外墙和玻璃塔楼](real.md#一栋远楼只用一个体块)也复用同一组静态贴图。塔楼和旧版 `glass` 按有反射的实心面处理，水平封盖取不含窗格的面板色。`--views` 会把 `weathering` 对贴图的影响带入文件。`facadeVariation` 只在实时预览生效，大于 0 时导出会提示。预览中额外按包围盒计算的边角磨损、随视角变化的环境反光、实时亮窗和空气透视仍需在引擎内设置。

[近景门窗和展柜](glazing.md)用 `clearGlass` 时，GLB 用 `BLEND` 和底色透明度近似正视透光。灯带 `lightStrip` 按灯色和亮度导出自发光。请带上编辑器保存的 `--views` 文件。掠射角反光、灯带对 `interior` 的局部照明和时段变化留给目标引擎。多层透明面要在目标相机下检查排序。
