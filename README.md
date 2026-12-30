# MoonAssetForge

给 **Coding Agent 和游戏开发者** 用的 MoonBit 三维建造库与命令行工具。用 JSON 写下部件、摆放规则和种子，生成带顶点色的 OBJ 与可查询的实例布局。改院宽可以重排围墙，改门口那棵树只需指定它的 ID。两次修改都能留下可重建的配方。

**从这里开始创作**　在项目根运行 `moon run cmd/forge --target native -- guide --short`。想自己画可搜 `search 自由起形`，借现成物件可搜 `search 松树 林地`，接手已有稿用 `guide --short 路径`。本地新增[起形、细化与同机位预览](docs/quick.md#从几笔轮廓到局部细化)，待实跑。[短入口](SKILL.md) · [按类查找](docs/search.md) · [从占位到上色](docs/quick.md#同一份稿的四个选择)

![同一机位看院宽从 6.24 米变为 7.20 米，围墙随地基延长，入口仍接着路面](docs/yard-width.png)

左图 **6.24 米**，右图 **7.20 米**。两张图均从下方命令导出的 OBJ 重建。北墙首排从 26 块变为 30 块，瓦棚仍是同一套部件。[重建对照图](docs/verification.md#重建首页图片) · [申报验收表](docs/release-plan.md) · [Agent 入口](SKILL.md)

**版本选择**　[Mooncakes 0.1.1](https://mooncakes.io/docs/vivaciel/moon_asset_forge@0.1.1) 新增缺角砖、按种子变化的树冠和瓦肩。旧配方保留原来的生成器版本。两种院宽也可用 [0.1.0](https://mooncakes.io/docs/vivaciel/moon_asset_forge@0.1.0) 重建。查看[版本实测与边界](docs/verification.md)和 [main 的 Ubuntu CI](https://github.com/vivaciel/moon-asset-forge/actions/workflows/ci.yml?query=branch%3Amain)。

## 第一次运行

需要 Git、C 编译器和 [MoonBit 工具链](https://www.moonbitlang.com/download)。在 macOS 或 Linux 终端执行。已有仓库时从仓库根目录运行第二段。首次更新索引和获取 `moonbitlang/x` 需要联网。生成模型无需 Python、游戏引擎、AI 账号或密钥。

```sh
git clone https://github.com/vivaciel/moon-asset-forge.git
cd moon-asset-forge
```

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon version --all
moon update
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
- **只改一棵树**　搜索 `out/wider.json` 末尾的 `edits`，将 `gateTree` 的 `crownColor` 改为 `[45,120,90]`，重跑第三条。重新执行第二条会重新生成配方。

### 只安装已发布的 CLI

已装工具链并更新索引后，可在空目录匿名安装。用库的项目可在模块根目录执行 `moon add vivaciel/moon_asset_forge@0.1.1`，见 [SDK 入口](docs/guide.md#从-moonbit-调用)。

```sh
moon install vivaciel/moon_asset_forge/cmd/forge@0.1.1 --bin "$PWD/bin"
./bin/forge yard 7.2 > wider.json
./bin/forge build wider.json wide
```

空目录可使用内置生成器。查询项目里的 `list 双砖` 需切回带有 `project/`、`examples/` 和索引的仓库根目录。

### 试用 0.1.1 的缺角和种子变化

在含 [新配方](examples/versions/seeded.json) 的源码根目录运行 `moon run cmd/forge --target native -- build examples/versions/seeded.json out/seeded`，先确保 `out` 已存在。会生成 44 个实例，含 11 块墙砖，其中 7 块缺角。看[实物对照和树的主动升级](docs/guide.md#用种子改变形状)，原小院仍锁定旧生成器。

### 用手里的物件起稿

本工作树的[短检索](docs/search.md)可以把物件和排布方法一起找。请用这份源码编译 CLI。仓库中的松树、蓝砖和路灯随项目文件提供。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
"$forge" search --short 松树 林地
```

第一条的 `next` 会带上松树的项目引用。把示例存为 JSON，再用 `layout` 只取位置，或用 `build` 同时出 OBJ。已有文件时从 `"$forge" guide --short 文件路径` 接手。

## 接着做什么

| 目标 | 入口 |
| --- | --- |
| 基础生成与排列 | [砖、瓦、草、树，砌墙、铺地、铺瓦、散布](docs/release-plan.md) · [两块砖组合再用](examples/weave.json) · [版本升级](examples/upgrade.json) |
| 让 Agent 接手 | [先查再改](SKILL.md) · [短指引](docs/quick.md) · [按任务检索所有案例与命令](docs/guide.md) |
| 进阶建造 | [单件精修](docs/focus.md) · [地形与道路](docs/land.md) · [分区](docs/world-plan.md) · [从 MoonBit 调用](docs/guide.md#从-moonbit-调用) |
| 可选工具 | [Atlas 分片缓存](docs/atlas.md)用 Python 标准库。[观察器](docs/observation.md)另用 NumPy 和 Pillow。[离线漫游](scripts/journey/README.md)另需 Three.js 和 WebGL 2。 |
| 交付与维护 | [验证记录与排错](docs/verification.md) · [源码统计与 Python 职责](docs/languages.md) · [设计与扩展](docs/architecture.md) · [讲解与答辩](docs/owner-guide.md) |

## 验证

```sh
moon fmt --check
moon check --target native --deny-warn
moon test --target native
```

`sh scripts/verify.sh core` 还会执行默认后端测试、最小配方和树的两版重放，无需 Python。用 Python 3.9+ 标准库运行 `sh scripts/verify.sh` 可再独立读取 OBJ、检查实例和回放场景。后者会更新 `out/` 下的研究样例，建议在新克隆中执行。CLI 推荐 native。0.1.1 的 wasm-gc 仅支持库，原因及其他目标见[验证记录](docs/verification.md#后端与文件系统)。

输出单位为米。布局可引用宿主已有模型，合并 OBJ 需要所有可见模型的网格。未承诺引擎插件、实时流送或跨平台文件逐字节相同。

[MIT](LICENSE) © 2026 vivaciel · [依赖、原创范围、AI 辅助与参考来源](docs/sources.md) · [赛事官网](https://moonbitlang.github.io/Hackathon2026/)
