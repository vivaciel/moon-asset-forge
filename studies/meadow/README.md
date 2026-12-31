# 日光林缘

想拿一份能改的树、草地或岩石，直接在本地打出的轻量版里运行 `node forge.mjs search 自然植被 --preview`。看中树就用 `node forge.mjs search 树 --out 树.json --preview`。配方留着改形，OBJ 带顶点色。

| 搜索 | 默认生成器 | 可以直接改的资产参数 |
| --- | --- | --- |
| 树 | `forge/tree@1.2.0` | `height`、`radius` 定树高和冠幅半径，`taper` 收尖，`crownColor` 和 `trunkColor` 各自换色 |
| 草地 | `forge/grass@1.1.0` | `length`、`lean` 定叶长和弯度，`spread` 决定草根散开的半径，设为 0 只留一丛 |
| 岩石 | `forge/rock@1` | `width`、`height`、`depth` 控制外包盒，`moss` 为 0 留裸岩，`mossColor` 单独改苔色 |

三个生成器都能用配方种子变形。可选的 `detail` 在 0 到 1 之间，默认 0.58。远景降低它可省面，保留锚点和占地契约，局部轮廓会变。草地在 0.35 以下共用 16 种种子形状，同参数时可以合批。单丛草最多 8 片，单块最多 65 丛。大片覆盖需要布置多块，`散布` 遵守占地间距，适合疏植。示范草坡允许草梢相交，直接在场景中沿地面布点。

旧配方精确指定的树和草保持原样。已有树要采用新形状，可在副本中只换 `source`，保留原稿中明确给出的树高、半径和颜色。缺省尺寸随版本变化，批量布局时先核对实例数。比如 `树 林地` 的 24 米见方示例里，新版默认冠幅更宽，自动排下 6 棵，锁定 `forge/tree@1.0.0` 仍有 41 棵。

## 同机位复现

在仓库根目录运行，选择两个尚不存在的输出目录。需要 MoonBit、Python 标准库和[本地 Three.js 归档](../../docs/game-review.md#本地复跑)。

```sh
moon build --target native --debug
python3 studies/meadow/make.py out/woods
python3 studies/meadow/make.py out/woods-before --before
for scene in out/woods out/woods-before; do
  python3 scripts/inspector/preview_pack.py "$scene/pack/pack.json" \
    --views "$scene/views.json" --three out/review/three-0.174.0.tgz -o "$scene/view.html"
done
```

[布景脚本](make.py) 只写参数、位置和六个镜头。地形、树、草、石和小花都从配方生成，花用已有旋转体。原稿用旧树 1.1.0、旧草 1.0.0 和七边旋转体占位。此前没有独立的岩石生成器。两个场景的地形、路、花、种子、实例变换、相机和日照一致。看树冠外沿和背面分叉、草根到叶尖的色阶、岩石肩部剥层与苔色。按 H 隐藏界面，可切线框。

检查器给新版默认材质补充叶面明暗、草叶受光和岩层纹理。自选材质和已有 `finishes` 优先。这个示例在 `views.json` 里选了 `"sky":"daylight"`，共用日光、云、远雾和道路边界过渡。删去它即可回到检查器原有的光照环境。静态预览和 OBJ 保留网格、顶点色，WebGL 表面效果仅在查看器内可见。叶片和草没有风动。

本地两版各 2,454 个实例。新版完整 OBJ 有 527,558 个三角面，打包后 171 份网格。浏览器每个镜头的可见面数会不同。复核了三个锁定版本的旧样例，`examples/vegetation.json`、`examples/versions/trees-upgraded.json` 和 `examples/courtyard.json` 的布局与 OBJ 均和修改前逐字节一致。
