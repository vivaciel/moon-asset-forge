# 用同一份模型试画风

粗模有了大形，先给人看一张能比较的图。完整源码在仓库根运行下列命令，`forge` 代表[源码版 CLI](quick.md)，静帧需要[预览环境](quick.md#预览环境)。[GitHub 轻量包](../README.md)只需 Node.js 22 或更新版本，把 `forge` 换成 `node forge.mjs` 即可。

```sh
forge search 自由起形 --out 灯.json --preview
forge build 灯 试色 --compare 灯 --art mini@1
forge build 灯 像素 --like 灯 --art pixel@1
```

把 `试色/preview.png` 发给人看，左边原稿，右边彩绘微缩。`像素/preview.png` 是同机位单图。两次都直接读取灯的 OBJ。选好后，改稿时加 `--like 试色` 复用右图的画法。画风只影响预览，原稿仍可自由建模和着色。

## 看画面选方向

[下载七种画风的离线演示](https://github.com/vivaciel/moon-asset-forge/releases/download/portable-20261231-4/MoonAssetForge-looks.html)，在支持 WebGL 2 的新版浏览器打开。左边选推荐搭配，右上角在当前模型上切换画风或看原稿。演示单独下载，给模型出图只需要轻量包。

![七种画风的实渲例子，上排两种山水、微缩小镇与街市，下排渡船、拱桥和林间栈道](looks-studies.png)

| 想要的效果 | `--art` | 画风做什么 | 模型和机位能帮什么忙 |
| --- | --- | --- | --- |
| 淡彩水墨 | `wash@1` | 按高低和远近积雾，借表面方向断开墨线 | 给谷地留白，近景留一处重墨 |
| 青绿山水 | `mineral@1` | 赭金、石绿和石青随高度与坡向变化，保留向光面和折痕 | 错开高峰和岸线，陡坡聚色，平水面留空 |
| 彩绘微缩 | `mini@1` | 保留部件色差，接缝压暗，边缘提亮 | 屋檐、台阶和窗口要有厚度 |
| 色块三渲二 | `cel@1` | 沿用原色，以分档受光、硬投影和轮廓线组织大面 | 先定主色，给投影留出平面 |
| 像素绘本 | `pixel@1` | 在粗网格上重新判断可见面和明暗，放大时保持方格 | 别让桅杆细到小于一格 |
| 分层剪影 | `silhouette@1` | 景深分色，桥洞留出明亮的远层 | 让轮廓错开，太阳和窗光可用 `--keep` |
| 黑白逆光 | `noir@1` | 以雾衬出剪影，远树虚焦，亮点向周围散光 | 把主体摆在清晰的前层，拉开背景距离 |

题材图分别选模型和镜头，方便看各自擅长什么。[街景对照](looks-street.png)锁定同一 OBJ、同一机位，只换 `--art`。两组都来自带顶点色的三维模型。

渡船的[碧潭水面](../studies/looks/pond.py)单独建模。样例根据船体和码头的实际形状算出倒影，把波纹、倒影和浮叶写进水面顶点色。换机位或移船后需要重算。单用 `pixel@1` 只改变画法，水面由你决定。

[可编辑样例](../studies/looks/make.py)复用草稿、地形和街市配方，树丛、山脊和桥洞等剪影按固定视角设计。重建整套样例需要轻量包和[预览环境](quick.md#预览环境)，平时用轻量包给已有模型换画风只需 Node.js。在仓库根执行 `python3 studies/looks/make.py out/portable/forge.mjs out/looks`，输出到新目录。

用 `search --in 画风` 找卡片，`guide --short art/mini@1.json` 看造型建议。光影仍可从 `search --in 渲染` 独立查找。旧卡 `dusk@1`、`apricot@1` 继续只提供配色。要把材质或参数写进配方副本，沿用 `style`。

<details>
<summary>自己改画风、覆盖光影和交互预览的范围</summary>

复制一张 JSON 卡，用 `--art 文件.json` 试。静帧换到带 `print` 的新卡时自动用卡内光影。显式给 `--render ID` 会替换光影参数，`--render none` 只用色板。快照嵌入卡片，回放时不依赖原文件。`--keep` 保护实例的底色并跳过分层着色和雾化，仍会受光。只有孤立 OBJ 时无法恢复实例 ID。

可选的 `print` 包含与渲染卡同格式的 `settings`。可用 `sky` 两色设定背景上下端，`layers` 两到八色配合 `blend` 做深度分色，`height` 和 `separation` 控制高度、朝向。其余按需调整，`source` 保留原色，`contact` 压暗接缝，`edgeLight` 提亮侧缘，`brush` 控制干笔，`pigment` 控制矿物色沉积，`fiber` 控制纸绢纤维，`haze` 控制逆光雾气，`glow` 让画面中可见的亮窗等向周围散光，`valley` 控制低处雾量，`defocus` 控制远景虚焦。强度取 0 到 1，`pixel` 是 2 到 16 的整数。省略整个 `print` 就是传统色板。

交互稿也读这组参数。色料、干笔和谷雾随模型的世界坐标、坡向和高度计算，景深分层、接缝、虚焦和亮点散光随视角更新。像素绘本会降低三维场景的采样分辨率，再按方格放大。WebGL 用透视镜头和实时阴影，和 `build` 的正交静帧会有差异。这些画法不写进网格。

</details>

## 单独换材质

水泥、掉漆、玻璃等近景材料可直接在[自然写实](real.md)中点选。用同一机位[对比白天、黄昏和入夜](skylight.md)。

仓库版交互稿中，树 1.5 默认跟随画风。想保留树干或树冠时在「微调」里选具体材质，切换画风会保留这项选择。点「原材质」只取消这一层的特殊表面处理，画风卡仍处理整体配色和光影。[复制树形或只借一种材质](../studies/meadow/README.md#只借一层)。

已有 pack 材质可以直接按名称复用表面效果。例如[双岸机位](../worlds/harbor/views.json)已经有水面，想让船上的金属也反光，在 `finishes` 里一起指定。键来自 pack 的 `materials`，不用猜部件名。只写要改的项，其他已有映射可以保留。

```json
{
  "finishes": {
    "gold": "metal",
    "enamel": "enamel",
    "bay": "shallows"
  }
}
```

`metal` 和 `enamel` 用视角、表面方向和粗糙度模拟亮带，`felt` 用纤维和掠射亮边模拟植绒。

**一块水平水面就能动。** 把水面材质槽映射到 `shallows`，打开离线交互稿即可。水边放岩石、木桩或一段斜坡，预览会按模型与水面相交的位置生成碎沫。加上浅滩地形就有深浅过渡，沙地槽用 `sand` 还会随浪变湿。无需画泡沫、铺波纹或导出逐帧模型。

- 默认沿水面包围盒较长的一边流动。想指定方向，可在机位文件里与 `finishes` 同级写 `"flow": [-0.33, 0]`，表示每秒沿 X 负向 0.33 米，第二项是 Z 方向的速度。零流速仍有风浪。只有水时点「暂停水面」定格。有风时点「暂停动态」可同时停住风和水。系统开启减弱动态时默认暂停。
- 岩石槽用 `moss` 让苔斑聚在背光和朝上的面，用 `snow` 让雪落在顶面。二者是额外覆盖层。只想保留建模时的苔色就继续用默认岩石。木桩可用 `bark`，树 1.5 也能在「微调」里只换树干的树皮。
- 水深与岸距在打开时按场景计算一次。共用一张最长边约 900 格的俯视图，极细物件可能漏掉，垂直叠放的水面取顶层。没有水底时按离岸距离过渡。倒影只能利用画面内可见的物体。水流驱动材质和岸边湿痕，碰撞、水量与网格高度保持原样。旧静态 `water` 仍可选。

这些 WebGL 效果只在交互预览中计算，OBJ、静态 PNG 和通用 pack 保留原有输出。

### 林地里的风

[林缘示例](../studies/meadow/README.md)打开就有风。交互稿按生成器识别树 1.4 / 1.5 和草 1.1。换材质槽或指定 `finishes`，仍保留风动、同步阴影和自动 LOD。草尖先弯，树梢稍后跟上，树干和草根固定。云影缓慢移过地表，日光天空中的云也同向移动。换画风沿用同一阵风。

想改风时，在机位 JSON 顶层写 `"wind": [-2, 0.38]`。两项是阵风沿世界 X、Z 方向每秒传播的米数，预览将速度限制在每秒 8 米内。写 `"wind": [0, 0]` 恢复静态植被和云影，已有水流方向与速度仍由 `flow` 决定。

同一批树草在交互稿里自动做 LOD。推远时草叶从弯曲的多段面逐渐收成一片，保留根部中心和草尖的风动。树冠先收细笔触，再收外沿碎叶，实体主干、树枝和叶团保留。拉近时按原路恢复。每批在所有实例都收好后才停止绘制相应三角面。镜头视角、距离、实例尺寸和实际渲染分辨率都会影响切换。写 `"lod": false` 可看完整网格，写 `"wind": [0, 0]` 只停风。单件 `--model` 和线框始终保留原网格。

风动时同步刷新投影，大场景会增加绘制开销。单件 `--model` 检查、静帧、OBJ 和布局按原姿态保留。交互稿的选取仍按原网格，点快速摆动的草尖可能选到后方物体。

## 打开交互稿

在工具仓库根执行。以下 `forge` 代表 [当前源码的可执行文件](quick.md)。Three.js 归档使用[检查器已有的 r174 版本](game-review.md#本地复跑)。相对路径以当前目录为准。页面在本地打开，需支持 WebGL 2。保留原稿，请用新文件名。

```sh
forge pack examples/cafe.json out/cafe-pack
python3 scripts/inspector/preview_pack.py out/cafe-pack/pack.json \
  --three out/review/three-0.174.0.tgz --views worlds/cafe/views.json \
  --art art/mini@1.json --art art/cel@1.json --art art/pixel@1.json \
  --keep tables/r1c0/left/seat -o out/cafe-look.html
```

右上角选画风，默认使用第一张卡及其光影。点“看原稿”再点“恢复选择”，相机不动。点实物看路径。H 隐藏操作栏。单件可把 `--views 文件` 换成 `--model`。

要单独选光影，可再传 `--render render/ink@1.json --render render/flat@1.json`。此时先用第一张渲染卡，在下拉框选“随画风”即可恢复画风自带的光影。只用渲染时不传 `--keep`。

**保护的是固有色。** `--keep ID` 跳过所选实例及其子树的色板映射。受光、阴影色、材质纹理与边线仍起作用。跨区重名请写 `区名/实例路径`。找不到或重名会停止生成。保护同一批里的部分实例，可能使该批拆为两次绘制。使用独立的 pack 作输入，不会反写实例、材质或网格。

在种好树的区包上还可以[逐株生成分枝近景](branches.md)。

## 借给自己的 Three.js 项目

[print_look.mjs](../scripts/inspector/print_look.mjs) 无需 Forge 运行时。已有不透明 MeshStandardMaterial 时，导入该文件并把自己的网格交给它。先按原项目方式准备 art 与 render JSON。单个材质传 true 可保护固有色，多材质网格按槽位给布尔数组。相同源材质且保护选项相同会共用派生材质。

```js
import { createPrintLook } from './print_look.mjs'

const look = createPrintLook(THREE)
look.bind(mesh)
look.set(art, render)
```

只用色板时传 `look.set(art.palette, null)`，让光影跟着画风时传 `look.set(art, null)`。先绑定网格再选画风，默认按它们的整体包围盒计算高度。已有世界坐标包围盒时可以传给 `createPrintLook(THREE, bounds)`。

轮廓、纸纹、接触阴影、虚焦和散光需要全屏通道。已有线性颜色纹理、普通透视深度纹理与全屏四边形时，用 `look.post(target, camera, orbit.target)` 取得该四边形的材质。最后一项可省，景深默认以包围盒中心为准。远景虚焦用半浮点颜色目标的 Alpha 通道标记受保护物体。像素画需要宿主同步缩小渲染目标并关闭多重采样，见[检查器的 sizeTarget](../scripts/inspector/inspect.mjs)。需要直射光。自定义着色器改掉标准颜色或输出段时不能直接套用。透明、物理扩展材质、对数深度和 WebGPU 未支持。

临时关闭用 `look.set(null, null)` 并切回自己的全屏材质。完成后调用 `look.dispose()`，恢复保存的原始材质引用，释放派生材质。源几何、光源、原材质、渲染目标和相机归宿主管理。完整接线见[检查器](../scripts/inspector/inspect.mjs)。

## 验证

`python3 scripts/sections_test.py` 验证了单件、整组保护与失败路径。可选浏览器复测使用能加载 playwright-core 的 Node 和本机 Chrome，CHROME 变量为可执行文件路径。生成上面的交互稿时加上两张渲染卡，再运行 `node scripts/inspector/print_probe.cjs out/cafe-look.html`。探针逐张切换画风，然后在三个机位核对回原稿、选取、绘制统计与窄屏控件。测得的帧间隔受设备、窗口与刷新率影响。

## 出图和复用机位

在工具仓库根使用 [forge](../SKILL.md)，每次输出到新目录。

```sh
forge build examples/cafe.json rough --draft --art dusk@1 --render ink@1
forge build examples/cafe.json fine --compare rough
forge build fine/scene.obj another --like rough --render flat@1
```

第一行看占位，第二行左边旧稿、右边实物，第三行沿用相机和配色，只换渲染。咖啡馆已有 `refine` 换件表。自己的白盒若没有指定替换件，去掉 `--draft` 不会自动长出细节。也可跳过占位，直接从第二行的配方或已有 OBJ 开始，用 `--preview` 试原色。传入画风、渲染或机位选项即请求预览。无预览选项时，原有导出无需 Python。

| 目的 | 给 `build 输入 新目录` 追加 |
| --- | --- |
| 直接看图 | `--preview`。用配方时生成 OBJ 与布局，用已有 OBJ 或构建目录时只写图片和设置 |
| 试画风或光影 | `--art dusk@1` 或 `--render ink@1`，可单独用，支持项目 ID 或 JSON 文件 |
| 弱化远景 | `--mist 0.65`。0 到 1，值越大越靠近带一点冷色的纸色。`--mist 0` 关闭 |
| 保留主体 | `--keep 窗/右`。该件及下级跳过雾化和画风换色，保留明暗、线条、投影。可重复传入，`--keep none` 清除 |
| 复用上一稿 | `--like 旧目录` 读取 `preview.json` 里的相机、投影和画法快照。可单项覆盖或用 `--art none`、`--render none` 取消 |
| 同机位对照 | `--compare 旧构建目录` 沿用旧预览设置。对比两份模型时两边用同一套画法。直接给旧 OBJ 则联合取景。显式 `--like` 优先 |
| 重新构图 | `--eye 0.52 0.78 1` 重定方向并重新取景。固定机位时新加的内容可能在画外 |

静帧按相机深度淡化，物体越远，色块和边线的对比越弱。不会改变几何或导出材质。`build` 从配方预览时把面归属和 OBJ 校验值写入 `preview.json`。复用时用 `--like` 或 `--compare` 指向上次预览目录。只有同一份 OBJ 能沿用旧面序，单独的 OBJ 无法推断部件 ID。保护范围以预览里可识别的绘制实例为准。交互预览的 `--keep` 仍只配合 `--art` 使用。

**只看一件和周围**　普通配方用 `locate 稿.json --id ID --local --out 近看`。可加 `--like 全景目录` 沿用方向和画法。过长的点列只给行数和摘要，`context` 提示挂接位置、至多三个直接挂件和一个同层近邻。近邻按锚点估算。查完整参数可去掉 `--local --out 近看`，不生成网格。

**先看是否值得改形**　用 `build 近看 试光 --compare 近看 --render relief@1` 在同一份 OBJ 上试明暗。要改形，给原来的 `locate 稿.json --id ID --params JSON --out 二稿.json` 追加 `--compare 近看` 可锁定旧画框。移动或改大时再加 `--local`，让两边用同一新画框，尽量纳入改前占位和改后网格。已有全景也可直接 `--local --compare 全景目录`。原稿不变，跟动件看 `moved` 和 `following`。

局部取景仍导出完整场景，保留遮挡和投影。`localBounds` 是当前所选子树的实际网格范围。`visibility` 只看当前稿这个机位，`visible` 表示有可见采样点，`hidden` 时 `occlusion` 给出一个前方物件，`unsampled` 表示采样不足。换个角度可用 `--eye`。

**想让粗模读出厚度**　用 [relief@1](../render/relief@1.json) 看同一粗模的转折。可试 `forge build rough light --compare rough --render relief@1`，画面保持两档明暗，在可见轮廓与明显转折处提亮左上侧、压暗右下侧，不改网格。只有 OBJ 时两处 `rough` 都换成同一个 OBJ 路径。希望边缘更干净可换 `flat@1`。手画局部亮边或需要真实圆角，见[局部细化](quick.md#从几笔轮廓到局部细化)。

项目有 `render/` 目录时，检索和 `--render ID` 只用这个目录，空目录也一样。没有目录或只有名为 `render` 的普通文件时，优先用工具仓库随附的渲染卡，找不到目录则用内置卡。也可显式传 JSON 文件。画风卡仍只读项目所选的内容。

`settings.relief` 是可选的 0 到 1 强度，省略为零。它跟随画面方向，转动时亮边会移动。静帧借深度和面法线，交互预览借深度差。贴得很近的面或很薄的小件可能漏边。既有画风与光影可独立选择。

只对比画法可用 `forge build rough looks --compare rough --render flat@1`。两边指向同一份 OBJ，左边用旧预览的画法，右边试新画法。选中右图后，下次改稿可直接用 `forge build 二稿.json fine --compare looks`。纯预览目录根据记录复用同级构建目录的 `scene.obj` 或同级 OBJ。跨目录、原件移动或使用符号链接时，显式给 `--compare 原模型.obj --like looks`。换配色也可用 `--art`。`show` 或 `locate` 写 `--out rough.json` 时同样能加静帧参数，输出到同名新目录 `rough/`。

静帧写 `preview.png` 和 `preview.json`。`guide --short rough` 可提示模型和源配方路径，搬过目录或改过稿时请核对来源。设置快照保存画法数据，不用回读旧画风文件。光影范围不足时两侧共同扩大投影范围。只换画面直接传原 OBJ，不会重新计算布局。预览失败时已导出的模型可以继续使用。

**按实例保色或转动查看**　`forge pack examples/cafe.json room --preview --three out/review/three-0.174.0.tgz --art dusk@1 --render ink@1 --keep tables/r1c0/left/seat` 输出 `preview.html`。已有包可以把配方换成 `pack.json`。沿用[交互预览](look.md)的 `--model`、`--views` 和多选画法。`--keep` 只保护底色，需配合 `--art`。可用 `FORGE_THREE` 指定本地归档。

**运行环境**　这条直连预览路径面向 macOS 和 Linux 的 native CLI。它调用工具库原有 Python 脚本。指定解释器用 `FORGE_PYTHON`，未指定时优先用工具仓库的 `out/viewer/bin/python`，其次用 `python3`。静帧需要 [NumPy、Pillow、trimesh](verification.md#独立读取与预览)。工具不下载依赖。也可以保留独立 Python 调用，旧脚本 `--compare` 的原色与上色对照行为不变。
