# 先选画风，再按需要选渲染

搜 `search --in 画风` 读形、明暗、颜色怎么取舍。搜 `search --in 渲染` 选实际光影。用 `guide --short art/dusk@1.json` 拿静帧命令 `next` 和交互命令 `viewer`。原来的 `style` 对资产参数和材质的改变留在配方副本里。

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
