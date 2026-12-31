# MoonAssetForge

用 MoonBit 写的三维建造工具，给游戏开发者和 Coding Agent 使用。用 JSON 描述部件和摆法，生成模型后还能按名字只改一扇窗、一棵树或一片街区。

**[看图选画风](docs/looks/README.md)** · [试写实场景](studies/real/README.md) · [下载轻量包](https://github.com/vivaciel/moon-asset-forge/releases/download/portable-20261231-5/MoonAssetForge-portable.zip) · [给 AI 的入口](SKILL.md) · [三分钟演示](docs/owner-guide.md)

[![江湾黄昏，雨后的屋顶、列车和远处的楼群。点击查看可编辑场景](studies/real/roof.jpg)](studies/real/README.md)

**江湾 · 自然写实 `real@1`**　上图截自交互预览。用 [main 源码](#第一次运行)打开展柜或江湾街区，切换日夜，点选零件调整玻璃透光、灯带亮度和金属磨损。[看列车和橱窗怎么搭](studies/real/README.md) · [这次更新](studies/real/README.md#这次更新)

## 用同一份模型试画风

[![水墨山谷、青绿山水、微缩小镇、三渲二街市、像素渡船、剪影拱桥、黑白林间栈道。点击看大图与画风 ID](docs/looks-studies.png)](docs/looks/README.md)

[全部画风和配色](docs/looks/README.md) · [同一条街换七种画风](docs/looks-street.png) · [下载七种画风的离线演示](https://github.com/vivaciel/moon-asset-forge/releases/download/portable-20261231-4/MoonAssetForge-looks.html)

只想试一张图，用 Node.js 22+ 和 [forge.mjs](https://github.com/vivaciel/moon-asset-forge/releases/download/portable-20261231-5/forge.mjs)。把 `mini@1` 换成喜欢的画风 ID。

```sh
node forge.mjs search 自由起形 --out 灯.json --preview
node forge.mjs build 灯 试色 --compare 灯 --art mini@1
```

打开 `试色/preview.png` 看左右对照。[轻量包](scripts/portable/README.md)按需下载画风，适合起稿和静帧。写实材质编辑和 GLB 导出用下方源码版。

## 第一次运行

安装 [MoonBit](https://www.moonbitlang.com/download) 和 C 编译器，在 macOS 或 Linux 运行。生成 OBJ 和布局无需引擎或 AI 服务。

```sh
git clone https://github.com/vivaciel/moon-asset-forge.git
cd moon-asset-forge
export PATH="$HOME/.moon/bin:$PATH"
moon update
moon build --target native --debug
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
mkdir -p out
"$forge" build examples/courtyard.json out/base
"$forge" yard 7.2 > out/wider.json
"$forge" build out/wider.json out/wide
```

![两份 OBJ 在同一机位下重建，小院从 6.24 米加宽到 7.20 米](docs/yard-width.png)

院宽从 6.24 米改到 7.20 米，北墙首排从 26 块砖变成 30 块。打开两个目录里的 `scene.obj` 看模型，`layout.json` 查位置、参数和种子。[只改门口一棵树](docs/owner-guide.md#现场演示) · [重建对照图](docs/verification.md#重建首页图片)

| 想做什么 | 从这里开始 |
| --- | --- |
| 从草稿到精修 | [画轮廓](docs/quick.md) · [查部件](docs/search.md) · [单件修改](docs/focus.md) |
| 搭场景 | [道路和植被](docs/land.md) · [街区与邻楼](docs/atlas.md) · [检查间距](docs/inspection.md) |
| 试材质，交给引擎 | [玻璃与内灯](docs/glazing.md) · [木材、挂布与陶瓷](studies/real/README.md#只改一只陶罐) · [写实材质](docs/real.md) · [导出静态 GLB](docs/glb.md) |
| 扩展工具 | [MoonBit SDK 和案例索引](docs/guide.md) · [架构](docs/architecture.md) · [完整命令](docs/agent-reference.md) |

## 只安装已发布的 CLI

<details>
<summary>Mooncakes 0.2.2 · 独立 CLI 和库，功能以该版本为准</summary>

在空目录运行。需要 MoonBit 和 C 编译器。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon update
moon install vivaciel/moon_asset_forge/cmd/forge@0.2.2 --bin "$PWD/bin"
forge="$PWD/bin/forge"
"$forge" search 自由起形 --out 灯.json
"$forge" build 灯.json 初稿
```

[版本说明](https://github.com/vivaciel/moon-asset-forge/releases/tag/v0.2.2) · [在 MoonBit 中调用](docs/guide.md#从-moonbit-调用) · [预览环境](docs/quick.md#预览环境)

</details>

## 验证

```sh
moon fmt --check
moon check --target native --deny-warn
moon test --target native
```

在新克隆中用 `sh scripts/verify.sh core` 重放模型，或用 `sh scripts/verify.sh` 跑完整回归，后者需要 Python 3.9+。[CI](https://github.com/vivaciel/moon-asset-forge/actions/workflows/ci.yml) · [验证与打包](docs/verification.md) · [申报验收](docs/release-plan.md) · [源码分工](docs/languages.md)

[MIT](LICENSE) © 2026 vivaciel · [依赖与 AI 辅助说明](docs/sources.md) · [赛事官网](https://moonbitlang.github.io/Hackathon2026/)
