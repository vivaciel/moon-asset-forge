# 先选画风，再按需要选渲染

搜 `search --in 画风` 读形、明暗、颜色怎么取舍。搜 `search --in 渲染` 选实际光影。用 `guide --short art/dusk@1.json` 看视觉重点和静帧命令。转动查看时可给 `pack` 传同一张画风卡。原来的 `style` 对资产参数和材质的改变留在配方副本里。

- **只想出图**　[从同一份 OBJ 预览](quick.md#同一份稿的四个选择)。OBJ 缺少实例身份，不能按 ID 保色。
- **要转镜头或保护某件物品**　用下面的 pack 路线。给原有检查器传同样的文件，不用改配方。没有卡片时检查器沿用原显示。两个预览器取相同的颜色角色，机位、光源和边缘采样有别，不能用来逐像素对齐。

## 打开交互稿

在工具仓库根执行。以下 `forge` 代表 [当前源码的可执行文件](quick.md)。Three.js 归档使用[检查器已有的 r174 版本](game-review.md#本地复跑)。相对路径以当前目录为准。页面在本地打开，需支持 WebGL 2。保留原稿，请用新文件名。

```sh
forge pack examples/cafe.json out/cafe-pack
python3 scripts/inspector/preview_pack.py out/cafe-pack/pack.json \
  --three out/review/three-0.174.0.tgz --views worlds/cafe/views.json \
  --art art/dusk@1.json --art art/apricot@1.json \
  --render render/ink@1.json --render render/flat@1.json \
  --keep tables/r1c0/left/seat -o out/cafe-look.html
```

每项都可单独省略。只用渲染时不传 `--keep`。传多个卡片后，按文件顺序提供选项，首项作为初始值。单件可把 `--views 文件` 换成 `--model`。点“看原稿”再点“恢复选择”，相机不动。点实物看路径。H 隐藏操作栏。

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

这样可用画风的配色与主要光照分档。仅用配色时传 `look.set(art, null)`。轮廓、纸张底色及颗粒需要全屏通道。已有线性颜色纹理、普通透视深度纹理与全屏四边形时，可用 `look.post(target, camera)` 取得该四边形的材质。需要直射光。自定义着色器改掉标准颜色或输出段时不能直接套用。透明、物理扩展材质、对数深度和 WebGPU 未支持。

临时关闭用 `look.set(null, null)` 并切回自己的全屏材质。完成后调用 `look.dispose()`，恢复保存的原始材质引用，释放派生材质。源几何、光源、原材质、渲染目标和相机归宿主管理。完整接线见[检查器](../scripts/inspector/inspect.mjs)。

## 验证

`python3 scripts/sections_test.py` 验证了单件、整组保护与失败路径。可选真实浏览器复测使用能加载 playwright-core 的 Node 和本机 Chrome，CHROME 变量为可执行文件路径。运行 `node scripts/inspector/print_probe.cjs out/cafe-look.html`。探针用双画风、双渲染，在三个机位切换，核对回原稿、选取、绘制统计与窄屏控件。测得的帧间隔受设备、窗口与刷新率影响。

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
