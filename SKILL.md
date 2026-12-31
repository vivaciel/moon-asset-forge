---
name: moon-asset-forge
description: 在 MoonAssetForge 中查找、编写和复用 MoonBit 部件与布局规则，隔离预览并精修单个实例，按分区导出布局、OBJ 和实时网格包。
---

## 先拿下一步

有 Node.js 22 或更新版本，直接[下载试用版 forge.mjs](https://github.com/vivaciel/moon-asset-forge/releases/download/portable-20261231-5/forge.mjs)。先逛逛用 `node forge.mjs search`，有构思就加一句带引号的场景描述。直接起稿用 `node forge.mjs search 自由起形 --out 稿.json --preview`，改稿用 `node forge.mjs build 稿.json 二稿 --compare 稿`。已有作品可以从 `guide --short 路径` 开始。

[已安装 CLI](README.md#只安装已发布的-cli) 可直接用 `"$forge"`。从源码使用时，在仓库根构建一次，再到项目目录创作。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
```

- **画**　`search 自由起形`，加 `--out 稿.json` 保存。已有作品用 `guide --short 路径`。
- **看**　`build 稿.json 初稿 --preview`。看轮廓、留白和大色块。缺[预览环境](docs/quick.md#预览环境)可先只导模型。
- **改**　改草稿副本，用 `build 二稿.json 复看 --compare 初稿` 同机位对照。没思路可搜 `search 提高完成度`。

**粗模就能试画风。** `search 画风` 看 ID，也可搜 `search 画风 古风`。保留原色试 `cel@1`，小件多试 `mini@1`。直接用 `build 初稿 试色 --compare 初稿 --art mini@1`，把 `试色/preview.png` 发给人选。选定后改稿加 `--like 试色`。需要时再看[七种搭配](docs/look.md#看画面选方向)。

**在完整源码里做城市。** `search 街区规划 --out 城市.json` 先按[地块分批](docs/atlas.md)，各自定楼型和疏密。搜 `隔壁` 给邻楼[找空位](docs/land.md#在已有物件旁找空位)。

**写实材质。** 完整源码版用 `pack 输入 新目录 --art real@1`，点「调材质 → 检查材质」查漏，选单件、同名组或整槽换表面。AI 搜 `调材质`，取 `guide --short art/real@1.json` 的 `viewsExample`，用 `--views` 复用。单件例外写在 `finishPaths`，用完整网格路径。[新旧和斑点](docs/real.md)用 `weathering`，槽内差异只写 `weathering.slots`。想加强近处的金属擦痕或墙面雨垢，试 `weathering.detail` 0.6。裸板选 `sheetMetal`，想让亮带更清楚，试本槽 `gloss` 0.8。镀锌管选 `steel`，有漆的金属壳选 `paintedMetal`。住宅与塔楼重复时再调 `facadeVariation`。

**近景门窗。** 搜 `橱窗` 找 [forge/glazing@1](docs/glazing.md)。有开口用 `back:false`，展柜用默认背板，展品接 `窗.deck` 或 `窗.shelf1`。先试 `pack examples/glazing.json 新目录 worlds/glazing.json --art real@1`。在「调材质」里选透光玻璃或室内灯带的整槽就能分别调整透光和亮度。需要接收灯带光的物件选受光内饰。

**近景细节。** 搜 `贴面排布`，用 [face](docs/surface.md) 选盒体一面，`at` 贴一件或 `stations` 排一批，跟着主体移动。搜 `管道` 或 `风道`，改中心线和转弯半径，两端用 [start 和 end](docs/sweep.md#直管弯头和风道) 挂接。交互稿点第一件，选「与另一件比较」，再点第二件看间距和遮挡。验证实际接缝用[装配检查](docs/inspection.md)。

可只借一项，也可继续用自己的代码。[从几笔到复看](docs/quick.md#从几笔轮廓到局部细化) · [按类查找](docs/search.md) · [完整用法](docs/agent-reference.md)
