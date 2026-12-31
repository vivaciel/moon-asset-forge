# MoonAssetForge

给 **Coding Agent 和游戏开发者** 用的 MoonBit 三维建造库与命令行工具。用 JSON 写下部件、摆放规则和种子，生成带顶点色的 OBJ 与可查询的实例布局。从几笔轮廓起形，也可以复用一棵树铺出林地，再按 ID 单独修改。粗模有了就能[在同一机位试画风](#用同一份模型试画风)，把对照图发给人选。

**[下载轻量试用包 ZIP](https://github.com/vivaciel/moon-asset-forge/releases/download/portable-20261231-5/MoonAssetForge-portable.zip)** · [只下载 forge.mjs](https://github.com/vivaciel/moon-asset-forge/releases/download/portable-20261231-5/forge.mjs) · [发布说明与校验值](https://github.com/vivaciel/moon-asset-forge/releases/tag/portable-20261231-5)

轻量版只需 Node.js 22 或更新版本。在 `forge.mjs` 所在目录用 `node forge.mjs search` 随手逛逛。也可以直接描述场景，选感兴趣的一项继续。

```sh
node forge.mjs search "白墙黛瓦间悬挂着布匹，街角有咖啡杯，三渲二"
node forge.mjs search 百叶窗 --out 窗.json --preview
node forge.mjs build 窗 试色 --compare 窗 --art mini@1
```

打开 `试色/preview.png`，左边原稿，右边彩绘微缩。选中右图后，改稿时加 `--like 试色` 沿用机位和画法。七张新画风卡随 GitHub 轻量版和 main 提供，Mooncakes 稳定版仍为 [0.2.2](https://github.com/vivaciel/moon-asset-forge/releases/tag/v0.2.2)。

下载轻量包后，用 `node forge.mjs search 自然植被 --preview` 离线挑树、草地和岩石。搜 [`铺满草地`](docs/land.md#只画草地范围) 或 `沿路种树`，加 `--out 草稿.json --preview` 看图。在完整项目的交互稿里，树草换材质也保留风动和远近细节。[复制同形资产，单独换细节、材质或画风](studies/meadow/README.md#只借一层)。

**完整源码版**　搜 `街区规划` 起稿，[按街区查找和修改](docs/atlas.md)，搜 `隔壁` 试放邻楼。搜 `贴面排布` 在[盒体表面](docs/surface.md)批量装窗框、百叶片或铆钉。搜 `管道` 或 `风道` 画[带弯头的管线](docs/sweep.md#直管弯头和风道)，点两件[查间距和遮挡](docs/inspection.md)。在[自然写实](docs/real.md)里用「调材质」检查混用，按单件或同名组换表面，调新旧、斑点和楼间差异，再把[带贴图的 GLB](docs/glb.md) 交给引擎。

内置造型可离线使用，素材和画风按需下载。共用轮廓搜 `包边`，正反面搜 `双面`，重生成后搜 `保留精修`。[轻量包用法](scripts/portable/README.md) · [本地打包与验证](#验证)

**从源码或已发布版起步**　[只安装 CLI](#只安装已发布的-cli) 或 [下载完整项目](#第一次运行)，任选一种。已有作品用 `guide --short 路径`。新建作品只需取一份能改的草稿。[给 AI 的短入口](https://github.com/vivaciel/moon-asset-forge/blob/main/SKILL.md) · [起稿和同机位复看](https://github.com/vivaciel/moon-asset-forge/blob/main/docs/quick.md#从几笔轮廓到局部细化)

## 用同一份模型试画风

[下载七种画风的离线 3D 演示](https://github.com/vivaciel/moon-asset-forge/releases/download/portable-20261231-4/MoonAssetForge-looks.html) · [查看各自搭配的模型](docs/look.md#看画面选方向) · [对比同一条街](docs/looks-street.png)

![淡彩水墨的雾谷、青绿山水的山脊、彩绘微缩的小镇、色块三渲二的街市、像素绘本的渡船、分层剪影的拱桥、黑白逆光的林间栈道](docs/looks-studies.png)

**先看手里的模型。** 已有满意的配色，试 `cel@1` 留住原色和硬投影。小零件多，试 `mini@1` 用亮边和暗缝衬出厚度。大形缩小后依然好认，试 `pixel@1`。

**从气氛出发。** `node forge.mjs search 画风 古风` 能找到留白起雾的 `wash@1` 和按海拔分色的 `mineral@1`。换成 `逆光` 可选紫红晚霞 `silhouette@1` 或黑白雾光 `noir@1`。

不知道有什么，就用 `node forge.mjs search 画风`。已知 ID 可直接用 `--art ID`，只试光影用 `--render ID`。换画风复用已有 OBJ，原稿、布局和顶点色都保留。[把自己的模型做成交互稿](docs/look.md#打开交互稿) · [让浅滩起浪](docs/look.md#单独换材质) · [让草、树冠和云影随风动](docs/look.md#林地里的风)

## 只安装已发布的 CLI

Mooncakes 0.2.2 包含同版的短稿、双面和精修命令。安装需要 [MoonBit 工具链](https://www.moonbitlang.com/download) 和 C 编译器。在 macOS 或 Linux 的空目录执行。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon update
moon install vivaciel/moon_asset_forge/cmd/forge@0.2.2 --bin "$PWD/bin"
forge="$PWD/bin/forge"
"$forge" search 自由起形 --out 灯.json
```

运行 `"$forge" build 灯.json 初稿` 就能得到 OBJ 和布局。已装[预览依赖](https://github.com/vivaciel/moon-asset-forge/blob/main/docs/quick.md#预览环境)时，初次构建加 `--preview`，改稿后用 `"$forge" build 二稿.json 复看 --compare 初稿` 同机位对照。

**从草稿到细化**　`search 剪影` 和 `search 弯线` 的笔画参数可直接写进完整配方中 `forge/sweep@1` 的 `params`。装饰贴斜面用 `search 贴在上面`。用配方出图时，`occlusion` 会提示当前机位完全被遮住的部件，保留哪些细节由你决定。

**[0.2.2](https://mooncakes.io/docs/vivaciel/moon_asset_forge@0.2.2)**　用 `search --in 工具`、`资产`、`画风` 或 `渲染` [分开查找](docs/search.md)。默认最多三组，旧脚本用 `search --full 关键词`。独立 CLI 随带预览脚本和三种渲染。画风和项目素材随工作目录切换。需要松树、蓝砖、画风示例和完整文档时，用下方完整项目。在 MoonBit 模块里用库可执行 `moon add vivaciel/moon_asset_forge@0.2.2`，见 [SDK 入口](docs/guide.md#从-moonbit-调用)。

![同一机位看院宽从 6.24 米变为 7.20 米，围墙随地基延长，入口仍接着路面](docs/yard-width.png)

左图 **6.24 米**，右图 **7.20 米**。两张图均从下方命令导出的 OBJ 重建。北墙首排从 26 块变为 30 块，瓦棚仍是同一套部件。[重建对照图](docs/verification.md#重建首页图片) · [成果说明与三分钟演示](docs/owner-guide.md) · [申报验收表](docs/release-plan.md) · [Agent 入口](SKILL.md)

## 第一次运行

完整项目可从 GitHub 克隆。已下载源码时，直接从仓库根目录运行第二段。首次更新索引和获取 `moonbitlang/x` 需要联网，生成模型无需 Python、游戏引擎、AI 账号或密钥。

```sh
git clone https://github.com/vivaciel/moon-asset-forge.git
cd moon-asset-forge
```

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon update
moon build --target native --debug
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
"$forge" search 自由起形
mkdir -p out
```

**生成小院 → 将宽度改为 7.2 米 → 从新配方重新导出**。三条命令依次执行。

```sh
moon run cmd/forge --target native -- build examples/courtyard.json out/base
moon run cmd/forge --target native -- yard 7.2 > out/wider.json
moon run cmd/forge --target native -- build out/wider.json out/wide
```

| 输出目录 | 实例数（含组合父件） | 顶点 | 三角形 |
| --- | ---: | ---: | ---: |
| `out/base/` | 1,866 | 19,539 | 28,058 |
| `out/wide/` | 1,970 | 20,371 | 29,306 |

- **看模型**　用 OBJ 查看器打开两个目录中的 `scene.obj`。仅看到灰色时，检查查看器是否支持顶点 RGB，或按[预览步骤](docs/verification.md#重建首页图片)生成 PNG。OBJ 不含贴图、MTL 和显式法线。
- **看数据**　`layout.json` 保留父子关系、局部变换、种子和参数。打开 [原配方](examples/courtyard.json) 与 `out/wider.json` 看布局如何变化。重复运行会覆盖同名输出，保留改稿时请换新目录。
- **只改一棵树**　用 `"$forge" locate out/wider.json --id gateTree --params '{"crownColor":[45,120,90]}' --out out/green.json` 另存，再运行 `"$forge" build out/green.json out/green`。对照[同机位结果](docs/yard-tree.png)。

### 试用缺角和种子变化

在含 [新配方](examples/versions/seeded.json) 的源码根目录运行 `moon run cmd/forge --target native -- build examples/versions/seeded.json out/seeded`，先确保 `out` 已存在。会生成 44 个实例，含 11 块墙砖，其中 7 块缺角。看[实物对照和树的主动升级](docs/guide.md#用种子改变形状)，原小院仍锁定旧生成器。

### 用手里的物件起稿

在完整项目根目录执行 `"$forge" search 松树 林地`。首项的 `next` 会带上松树的项目引用。把示例存为 JSON，再用 `layout` 只取位置，或用 `build` 同时出 OBJ。已有文件时从 `"$forge" guide --short 文件路径` 接手。

## 接着做什么

| 目标 | 入口 |
| --- | --- |
| 基础生成与排列 | [砖、瓦、草、树，砌墙、铺地、铺瓦、散布](docs/release-plan.md) · [两块砖组合再用](examples/weave.json) · [版本升级](examples/upgrade.json) |
| 让 Agent 接手 | [先查再改](SKILL.md) · [短指引](docs/quick.md) · [按任务检索所有案例与命令](docs/guide.md) |
| 进阶建造 | [单件精修](docs/focus.md) · [地形与道路](docs/land.md) · [分区](docs/world-plan.md) · [从 MoonBit 调用](docs/guide.md#从-moonbit-调用) |
| 可选工具 | [Atlas 分片缓存](docs/atlas.md)用 Python 标准库。[观察器](docs/observation.md)另用 NumPy 和 Pillow。[离线漫游](scripts/journey/README.md)另需 Three.js 和 WebGL 2。 |
| 交付与维护 | [验证记录与排错](docs/verification.md) · [源码统计与 Python 职责](docs/languages.md) · [设计与扩展](docs/architecture.md) · [讲解与答辩](docs/owner-guide.md) |

## 验证

[main 的 Ubuntu CI](https://github.com/vivaciel/moon-asset-forge/actions/workflows/ci.yml?query=branch%3Amain) · [版本实测与边界](docs/verification.md)

```sh
moon fmt --check
moon check --target native --deny-warn
moon test --target native
```

`sh scripts/verify.sh core` 还会执行默认后端测试、最小配方和树的两版重放，无需 Python。用 Python 3.9+ 标准库运行 `sh scripts/verify.sh` 可再独立读取 OBJ、检查实例和回放场景。后者会更新 `out/` 下的研究样例，建议在新克隆中执行。CLI 推荐 native。0.2.2 的 wasm-gc 仅支持库，原因及其他目标见[验证记录](docs/verification.md#后端与文件系统)。

维护者在仓库根运行 `python3 scripts/portable/build.py`，产物为 `out/portable/MoonAssetForge-portable.zip`。运行 `python3 scripts/portable/test.py` 从解压包复验。维护时需要 MoonBit、Python 3.9+ 与 Node，使用者只需 Node。详见[轻量包的范围与数据来源](docs/verification.md#轻量包)。

输出单位为米。布局可引用宿主已有模型，合并 OBJ 需要所有可见模型的网格。未承诺引擎插件、实时流送或跨平台文件逐字节相同。

[MIT](LICENSE) © 2026 vivaciel · [依赖、原创范围、AI 辅助与参考来源](docs/sources.md) · [赛事官网](https://moonbitlang.github.io/Hackathon2026/)
