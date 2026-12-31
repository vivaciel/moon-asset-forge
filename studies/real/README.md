# 江湾和橱窗 · 自然写实

[回到画风图册](../../docs/looks/README.md) · [打开交互稿](#打开交互稿) · [木材、挂布与陶瓷](#只改一只陶罐) · [这次更新](#这次更新)

![黄昏的高架列车，侧窗透出车厢内的扶手和座椅](train.jpg)

| 白天看车门、密封条和座椅 | 黄昏从低处看顶灯和对侧车窗 |
| --- | --- |
| ![侧窗与门板](door.jpg) | ![从窗下看车内照明](window.jpg) |
| **镀锌管、喷漆机箱和积水** | **同一套门窗组件做成展柜** |
| ![屋顶的管线与设备](pipe.jpg) | ![夜间展柜的灯带和搁板](store.jpg) |

## 打开交互稿

从[完整源码](../../README.md#第一次运行)构建好 `"$forge"`。在仓库根目录准备 Python 3、支持 WebGL 2 的浏览器和 Three.js 归档。首次下载后可以离线使用。

```sh
mkdir -p out/review
test -f out/review/three-0.174.0.tgz || curl -fsSL https://registry.npmjs.org/three/-/three-0.174.0.tgz -o out/review/three-0.174.0.tgz
```

**先试橱窗**　[14 行配方](../../examples/glazing.json)配上[材质分配](../../worlds/glazing.json)，适合复制到自己的项目。

```sh
"$forge" pack examples/glazing.json out/store worlds/glazing.json --art real@1 --views studies/real/store.json
```

打开 `out/store/preview.html`，切入夜。在「调材质」里选 `lightStrip` 整槽，亮度拖到零，看背板和花瓶变暗。撤销后选 `clearGlass` 调透光。

**再看江湾**　[模型和布局](roof.json) · [材质分配](style.json) · [12 个机位与材质参数](views.json)

```sh
"$forge" pack studies/real/roof.json out/bay studies/real/style.json --art real@1 --views studies/real/views.json
```

打开 `out/bay/preview.html`，选「落脚点」切换黄昏和入夜，或切到「车门」「管道」看近景。按 H 隐藏操作栏。保存设置后，将命令里的 `views.json` 换成保存的文件，并使用新输出目录。

![入夜后从屋顶看楼群，窗户分组亮起](night.jpg)

## 只改一只陶罐

![同款陶罐放在木板上，左边亮釉开片，右边保留哑光，背后是五褶挂布](materials.jpg)

按上文准备好预览环境，运行下面一行。点左罐，选「仅此件」，把「釉面开片」拉到零。右罐仍跟随整槽。

```sh
"$forge" pack studies/real/materials.json out/materials studies/real/materials-style.json --art real@1 --views studies/real/materials-views.json
```

改[造型](materials.json)里的 `folds` 调褶皱，改[材质分配](materials-style.json)指定部件，在[预览设置](materials-views.json)中调木纹、透光和釉面。也可以直接[在浏览器里改材质](../../docs/real.md#木材布料和陶瓷)。

## 这次更新

| 想改什么 | 从哪里改 |
| --- | --- |
| 窗户、门板和展柜 | [同一门窗组件](../../docs/glazing.md)可装进已有开口，也可自带背板、搁板和灯带。展品接在 `deck`、`shelf1` 上，随柜高移动。 |
| 材质 | [17 种表面](../../docs/real.md#从一开始就知道用什么材料)可按件调新旧。木材调纹向，布料调透光，陶瓷调釉光和开片。 |
| 弯管与设备 | 按[中心线](../../docs/sweep.md#直管弯头和风道)改弯头，在[盒体各面](../../docs/surface.md)排百叶和螺钉，再[量间距](../../docs/inspection.md)。 |
| 街区和楼群 | 用[街区名](../../docs/atlas.md)找建筑，按[邻楼占地](../../docs/land.md#在已有物件旁找空位)试位。远楼用[立面和窗灯](../../docs/skylight.md)，近景才建内饰。 |

## 导出静态 GLB

用 Node.js 22+ 读取上一步生成的网格包。只想看图可以跳过。

```sh
node scripts/glb/export.mjs out/bay/pack.json --views studies/real/views.json -o out/bay.glb
```

[GLB](../../docs/glb.md)保留几何、贴图、玻璃透明度和灯带自发光。天空、局部照明和实时反射需要在目标引擎中设置。图中效果来自交互预览，玻璃采用透明混合，灯带照明未计算隔墙遮光。
