---
name: moon-asset-forge
description: 用 MoonAssetForge 查找和复用三维部件，搭建场景，按 ID 精修，导出布局、OBJ 和带材质的 GLB。
---

## 先拿下一步

已有作品先用 `guide --short 路径`。起稿先搜项目内的例子，改稿用新目录。下文省略命令前缀。

- **轻量包**　Node.js 22+ 用 [forge.mjs](https://github.com/vivaciel/moon-asset-forge/releases/download/portable-20261231-5/forge.mjs)，前缀 `node forge.mjs`。
- **完整源码**　按[第一次运行](README.md#第一次运行)构建，前缀 `"$forge"`。静帧需[预览环境](docs/quick.md#预览环境)。

| 目标 | 先试 |
| --- | --- |
| 起稿 | `search 自由起形 --out 稿.json --preview` |
| 自动细化 | 源码版用 `search 自动细化` 取例子。[接头和收边](docs/accents.md)用 `accents`，[挂布](docs/drape.md)用 `folds` |
| 选画风 | [看图选 ID](docs/looks/README.md)，或 `search 画风 古风` |
| 对照 | `build 稿 试色 --compare 稿 --art mini@1`，给用户看 `试色/preview.png` |
| 精修 | `build 二稿.json 复看 --compare 稿`，沿用选定画风用 `--like 试色` |
| 写实 | 源码版从[橱窗](studies/real/README.md)起步，`guide --short art/real@1.json` 取设置示例 |

按需查 [街区规划](docs/atlas.md) · [门窗](docs/glazing.md) · [材质与单件调整](docs/real.md) · [管线](docs/sweep.md) · [贴面排布](docs/surface.md) · [装配检查](docs/inspection.md) · [GLB](docs/glb.md) · [完整命令](docs/agent-reference.md)
