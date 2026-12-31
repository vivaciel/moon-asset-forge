# 12 月 MoonBit 黑客松验收对照

范围取自[开发前的申报清单 6e776eb](https://github.com/vivaciel/moon-asset-forge/blob/6e776eb3edd40dab36fe23cf1cd583b5af18e845/docs/release-plan.md)，含 8 项首版承诺和 5 项复用验证。该清单记录了项目方提供的范围，本次未取得飞书原表逐字比对。[公开版计划与原演示步骤](https://github.com/vivaciel/moon-asset-forge/blob/3cf9b25a04f1567c5146df18aef192579c10dda4/docs/release-plan.md)作为历史留档。下文打勾表示工程自验，最终结论和截止日期以[赛事通知](https://moonbitlang.github.io/Hackathon2026/)为准。

## 当前交付状态

**GitHub main**　[实机图与可编辑配方](../studies/real/README.md) · [画风图册](looks/README.md) · [写实版实测](verification.md#写实与画风)。以下保留已发布版本的验收记录。

**0.2.2**　先看[成果说明与可复现演示](owner-guide.md)，再查[版本验证](verification.md)和下方的原始申报项。原配方仍锁定旧版生成器。2026-12-31 在 macOS 重新导出两版小院，宽度从 6.24 米改到 7.20 米，实例从 1,866 增至 1,970。再单改门口树冠，另 1,969 条实例记录完全相同，OBJ 只改了 18 个顶点的颜色。另一个[包边示例](curve-edit.png)展示同一套编辑命令如何用于自由造型。

### 首版验收记录

下表和下列历史记录保留当时的版本与数据。

2026-12-27 对 0.1.0 的独立预检中，九项要求有八项通过，第 3 项的缺角、单件种子变化和树升级演示待核实。0.1.1 补齐了这三项工程用例。下表沿用开发前的八项分类，申报范围以原始表单为准。

- [x] [公开快照 41224bf](https://github.com/vivaciel/moon-asset-forge/tree/41224bfbf7a53066300429d89d9a1b013d520aa1) 经匿名克隆复验。共 140 个提交，12 月 24 日 44 个、25 日 96 个。可用 `git log --reverse --oneline 41224bf` 复核。提交日期不能证明各次推送时间。
- [x] 0.1.0 的 [Ubuntu verify](https://github.com/vivaciel/moon-asset-forge/actions/runs/51808261946/job/160167040361) 成功。独立 macOS 预检从空包缓存重建，native 与默认后端各 95/95。[Mooncakes 0.1.0](https://mooncakes.io/docs/vivaciel/moon_asset_forge@0.1.0) 已发布，386 个包文件与该 Git 快照的对应文件一致。见[匿名安装](../README.md#只安装已发布的-cli)。
- [x] 0.1.1 的[功能快照 1d6f390](https://github.com/vivaciel/moon-asset-forge/tree/1d6f3907c0408a38f8b06b2606a49fcd45efe8c9) 已通过 [Ubuntu verify](https://github.com/vivaciel/moon-asset-forge/actions/runs/52080581008) 和 macOS 干净归档复验。native 与默认后端各 101/101。见[新旧生成器对照](verification.md#生成器实物对照)。
- **0.1.1 变更**　新增 `forge/brick@1.2.0`、`forge/tile@1.1.0` 和 `forge/tree@1.1.0`，修正 Node 参数处理。原有精确版本可继续重放。wasm-gc 仅提供库。核对[模块版本](https://mooncakes.io/docs/vivaciel/moon_asset_forge@0.1.1)、[版本提交的 CI](https://github.com/vivaciel/moon-asset-forge/actions/workflows/ci.yml?query=branch%3Amain) 和[安装方式](../README.md#只安装已发布的-cli)。
- 最终交验渠道与时间以赛事组当期通知为准。工程验证记录仅说明技术结果。

赛事还关心有效工作和 AI 使用。开发前清单到小院、跨配方、分区和回归均有实际提交。项目归类、是否符合申报起点及本期有效工作量由赛事方认定。原有 Issue、PR 和提交应照实保留。见[原创与依赖](sources.md)、[所有者演示稿](owner-guide.md)。引擎表现、美术与后续目标另看[架构验收](core-v2.md#6-迁移与验收)。

## 逐项重放

在干净仓库根目录完成 [README](../README.md#第一次运行)。下面用 `"$forge"` 加表中命令参数。每行可以单独检查，`sh scripts/verify.sh` 一次跑核心与标准库验证。证据栏的 MoonBit 测试由 `moon test --target native` 执行，A 代表 `python3 scripts/acceptance.py` 中的独立检查函数。

```sh
moon build --target native --debug
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
mkdir -p out
```

| 申报项 | 实现入口 | 执行命令 | 实测结果和证据 |
| --- | --- | --- | --- |
| ✅ 1 登记与目录 | [契约](../registry.mbt)、[目录](../project/catalog.mbt)、[检索](../recipe/discover.mbt) | `"$forge" list 双砖`、`"$forge" show forge/brick@1.0.0` | 能找到 paths:panel@1，砖宽默认 0.24 米。用途、范围和默认值随登记项提供。[发现回归](../scripts/discovery.py)及 A.errors 检查字段路径 |
| ✅ 2 JSON、种子和版本 | [引用](../recipe/project.mbt)、[随机派生](../registry.mbt)、[解析](../recipe/read.mbt) | `"$forge" check examples/paving.json`、`"$forge" check examples/upgrade.json`、`"$forge" show forge/brick@latest` | 两版各 12 块、144 面，首块上沿 RGB 从 87/112/129 变为 95/120/137，几何不变。最后一条预期失败。见[版本与确定性](../tests/regression_test.mbt)、[引用冻结](../tests/project_test.mbt) |
| ✅ 3 四种生成器 | [砖](../library/brick.mbt)、[瓦草树](../library/models.mbt)、[三个砖预设](../examples/courtyard.json) | `sh scripts/verify.sh core`，另跑 `python3 scripts/seed_test.py` | 砖尺寸、颜色和色差，瓦拱高与厚度，草长与倾斜，树高、冠半径、收窄比例和颜色可调。0.1.1 另测[缺角](../library/chip_test.mbt)和[单件种子变化](../library/models_test.mbt) |
| ✅ 4 四种排列 | [规则与输入约束](../library/rules.mbt) | 同一命令后四项，另执行 `"$forge" check examples/courtyard.json` | 铺地、错缝、搭接、散布均非空。北墙第二行首砖 X 为 0.24，瓦面逐行下降，树草共用 scatter。A.courtyard、A.errors |
| ✅ 5 网格、颜色和 OBJ | [几何](../geometry.mbt)、[导出](../recipe/obj.mbt) | `"$forge" build examples/courtyard.json out/base`，按[图片步骤](verification.md#重建首页图片)独立读取 | A.geometry 验证顶点有限、RGB 范围、三角索引和尺寸。Trimesh 验证非零面积、绕序一致和顶点色。无贴图、显式法线或封闭性保证 |
| ✅ 6 可复现小院 | [派生](../courtyard/yard.mbt)、[完整配方](../examples/courtyard.json) | `"$forge" yard 7.2 > out/wider.json` 再执行 `"$forge" build out/wider.json out/wide` | [同机位实物](yard-width.png)可见入口、两段铺路、单坡棚、树草。1,866 → 1,970 节点，无警告。A.courtyard 核对 6.24 米生成配方与样例相等 |
| ✅ 7 正常与失败测试 | [测试包](../tests/)、[独立检查](../scripts/acceptance.py) | `sh scripts/verify.sh`、`"$forge" yard 3` | 0.1.1 的 native 和默认后端各 101 项。院宽越界返回非零并指出 5.76–12。A.errors 另查负尺寸、预算、错误引用、递归、失效编辑 |
| ✅ 8 交付材料 | [首页](../README.md)、[MIT](../LICENSE)、[模块](../moon.mod)、[来源](sources.md)、[CI](../.github/workflows/ci.yml) | `git rev-list --count 41224bf`、`python3 scripts/source_stats.py HEAD` | 0.1.0 的 MoonBit 字节占比 52.257%，0.1.1 本地统计 52.414%，核心可执行链路不依赖 Python。[口径与范围](languages.md) |

### 三个可复跑的使用例

1. **同一砖生成器调出不同预设。** 执行 `"$forge" build examples/versions/seeded.json out/seeded` 用 1.2.0 同时生成旧色墙砖和整块青砖。0.5 概率下 11 块墙砖切去 7 个上角，12 块路砖均完整。相同配方还用真实瓦铺顶、树草按区域散布。见[参数和单件修补](guide.md#用种子改变形状)。
2. **改排布、保留局部例外。** [小院](../README.md#第一次运行)由 6.24 米换到 7.2 米，北墙首排 26 块变 30 块。再改单树冠色，另 1,969 个实例保持原样。旧版也可跑。[混合用例](../scripts/seed_test.py)另验证单改一砖、一瓦、一树后 41 个其余实例和网格不变。
3. **两处引用主动升级。** [树的双版本重放](guide.md#用种子改变形状)只改一处共享定义，保留独立锁定的树、单件颜色和按资产绑定的材质。原稿与升级稿各自冻结后与本稿布局、OBJ 一致，缺版本拒绝替换。

### 原版八个内置最小示例

[纯 MoonBit 验证入口](../scripts/verify.sh)依次用 `show ID --example` 取 JSON，再交给 `check` 实际生成网格。八个 ID 都带前缀 `forge/` 和后缀 `@1.0.0`。数据针对各自示例，勿相加推算小院总量。

| 名称 | 实例 | 顶点 | 三角形 |
| --- | ---: | ---: | ---: |
| brick 砖 | 1 | 8 | 12 |
| tile 瓦 | 1 | 36 | 68 |
| grass 草 | 1 | 15 | 10 |
| tree 树 | 1 | 26 | 44 |
| wall 错缝墙 | 56 | 448 | 672 |
| pave 铺地 | 32 | 256 | 384 |
| roof 斜面铺瓦 | 72 | 576 | 864 |
| scatter 植被散布 | 8 | 120 | 80 |

原版规则示例自动选择首个满足尺寸要求的资产，roof 的 72 件使用矩形砖。0.1.1 另外用 [seeded.json](../examples/versions/seeded.json) 实测 10 片弧瓦。核心脚本也对三个新版本执行 show 和 check。

### 额外保留的验证

| 目标 | 实现与命令 | 可观察结果和证据 |
| --- | --- | --- |
| ✅ 组合再用 | [双砖](../examples/weave.json)、[层级](../recipe/scene.mbt)，`"$forge" check examples/weave.json` | 6 个父件和 12 个子砖。A.exchange 从父子四元数还原带旋转、缩放的锚点 |
| ✅ 共享与单件例外 | [覆盖](../recipe/scene.mbt)、[小院](../examples/courtyard.json)，`"$forge" find examples/courtyard.json --id gateTree` | 原冠色 211/109/42。A.courtyard 分别核对共享砖影响五墙与前路、后路覆盖、单树例外、只改 lawn 种子 |
| ✅ 空间复用 | [地基](../courtyard/yard.mbt)、[项目登记](../project/yard.mbt)，`"$forge" find out/wider.json --id north/r0c29` | 北墙首行 26 → 30 块，新砖 X 为 7.08 米。A.courtyard 确认地基同步增宽 |
| ✅ 外部资产布局 | [外部模型](../examples/vegetation-external.json)、[场景](../recipe/scene.mbt)，`"$forge" layout examples/vegetation-external.json out/trees` | 与内置植被的 158 条记录逐项比 ID、父级、姿态与种子。A.exchange 验证同类外部铺地缺网格会拒绝 build |
| ✅ 可扩展性 | [独立登记](../tests/extension_test.mbt)、[写法](authoring.md)，`moon test --target native`、`python3 scripts/inspector/extension.py` | 菱形地砖与内置铺地、居中规则与内置砖可交叉使用，小院布局不变。独立 CLI 扩展编译和冻结重放通过 |

## 失败与边界约定

| 情况 | 期望 |
| --- | --- |
| 尺寸为负、要求正步长的规则收到零、非有限数、数量过大 | 定位参数错误或预算超限，避免无限循环和无界分配 |
| 空区域、最后一排放不下、目标密度过高 | 给出确定的边界策略和实际数量，散布尝试有上限 |
| 错误版本、重复 ID、悬空引用、组合循环 | 指出出错的引用路径，拒绝静默替换 |
| 把只有占地半径的树拿去砌墙 | 提示缺少可堆叠尺寸 |
| 同配方、同工具版本和环境重复运行 | 布局、网格、颜色一致。更换局部种子只影响对应分支 |
| 替换或删除对象后旧覆盖失效 | 报告失效 ID，避免把修改应用到相邻对象 |
| 外部模型没有网格 | 布局能生成。完整模型导出应明确指出缺失资源 |

**首版不承诺** Unity、Unreal、Godot 插件，浏览器实时生成 SDK，动态加载、独立 DSL、在线资源市场、完整碰撞系统、任意曲面建造、复杂材质和全功能地图编辑器。设计边界见[跨平台接口](design.md)。
