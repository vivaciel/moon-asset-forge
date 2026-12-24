# 本地验收记录

## 2026-12-25 本地参考与候选

同下方工具链。46 项 native 测试和 README 七个验证脚本通过。另把 compare_legacy.py 的归档版本临时改为 `3a165ee` 复验，18 份布局及其中 16 份可生成的 OBJ 字节一致。

[市集复验](options.md)从两个实际局部得到 RGB [195,64,45] 和 [35,86,95]，从规划图取到 6 个白格，按 5 列 2 行控制摊区。三稿场景分别为 42,324、42,276、41,028 个三角形。每稿均保留黄柜台和选区外 392 条记录。沿用第二稿的六个摊位，再调整指定一档的棚布，较低面数的版本为 42,180 面。与上一轮所选稿相比，只有一条实例记录变化，冻结重建的 OBJ 与候选相同。

可选图片测试使用本页的 Trimesh、NumPy 和 Pillow 环境。保留输出时给未占用的新目录。检查实际像素裁剪、遮罩、灰度缩小、无图选稿、错误输入、丢失和移位的例外、第二轮相机与原稿图像逐字节复现。相似度、运行帧率和人类偏好不在测试范围内。

```sh
out/viewer/bin/python scripts/options_test.py --images
```

## 2026-12-25 单件改稿与混排

macOS arm64，moon 和 moonrun 0.1.20261218、moonc v1.0.0-rc3+59b6157b9、moonbitlang/x 0.5.10，Python 3.9.6。格式和 native 严格检查通过，43 项单测及 README 六个脚本通过。另跑 compare_legacy.py，原基线 11 个布局及 9 个 OBJ 字节一致。

- [改稿复验](review.md)包含仪表面板两轮、14 厘米需求与 12 厘米槽位的冲突和重排、旧稿写回前的漂移拒绝、冻结复跑、咖啡馆黄坐垫保留与不兼容替换、旋转分区隔离、外部生成配方的实例覆盖重套，以及运行时拼装的望远镜外部资源布局。另用独立 OBJ 预览复用第一轮相机，第二轮三张图分别重渲染两次，文件一致。
- [混排](variation.md)通过颜色、固定尺度、重排、失效、饱和、避让与过大尺寸检查。试验里重排后装运线 104 条记录不变。未测大规模避让性能、引擎帧率、参考图主观相似度或陌生作者节省的操作量。独立验收另行记录。

## V2 本地回归

在 macOS arm64 上复用本页所列 moon、moonc、moonrun 和 x 版本。以 [分区实测](world.md)、[包格式与对照图](pack.md) 和 [CLI 验收](../scripts/acceptance.py) 为准。新生成器和规则从 [项目登记入口](../project/catalog.mbt) 进入真实 CLI。

- 组合灯保留中柱 0.32 米的例外，套环底、罩底为 0.42、0.48 米。平顶房屋逐块检查实际 OBJ。共享砖高从 0.06 改到 0.08 米后，屋顶底面从 0.60、0.72、0.60 变为 0.80、0.96、0.80 米。限高 0.60 米仅放 7 排，实放顶面 0.56 米。
- 两个嵌套小院 [courts.json](../examples/courts.json) 分别为 5.76 和 7.2 米。此次共 3,785 节点，窄院植被只放下 2 棵，保留警告。旧 yard 命令仍输出原格式。V1 适配器只接收自包含的旧定义，组合外层可修改院宽，已布置的内部叶子保持严格占地。小院给地面上方预留 3 米，不提供通用三维穿插检查。
- 实时包测试按父子变换还原三灯全部三角形，对照 OBJ 的位置和颜色，并检查法线、材质、外部替换、随机草的不同几何和磁盘原型冲突。近景示例两只旅行箱共 66 个节点、17 个原型，主材质、包角及锁扣各自可改。测试确认改共享预设后两处引用联动，单件例外保留。画面审美、实际宿主帧耗和跨引擎验收需独立记录。
- 额外运行 `python3 scripts/compare_legacy.py` 从本地 Git 归档 e66ead0，在临时目录独立编译。11 份旧布局及其中 9 份可生成的 OBJ 逐字节一致。需要完整 Git 历史和 tar。常规 CI 无需本地旧提交。

## 产品流程回归

在修订 `cc11a4d` 的独立源码目录复跑，使用已安装工具链和本机包缓存。默认与 native 后端各通过 18 个测试，6 组 CLI 检查全部通过。小院两个文件与下方基线逐字节相同。星盘精修版冻结后可独立重建，星盘对照图和灯具图可从 OBJ 复现。演示命令、结果与限制见[产品流程](workflow.md)。

## 小院原型基线

2026-12-24 在 macOS arm64 上验证，代码修订为 `1b96a64`。使用官方默认安装通道，`moon 0.1.20261218 (6ec65ea)`、`moonc v1.0.0-rc3+59b6157b9`、`moonrun 0.1.20261218`、`moonbitlang/x@0.5.10`。默认通道当日提供的编译器带 rc3 标记。复现比较限同一工具链和环境。

## 怎样复跑

按 [README](../README.md) 安装工具链。在项目根目录运行下列命令。最后两行会生成示例文件。

```sh
moon update
moon fmt --check
moon check --target native --deny-warn
moon test --target native
python3 scripts/acceptance.py
moon run cmd/forge --target native -- build examples/courtyard.json out
moon run cmd/forge --target native -- layout examples/vegetation-external.json out/trees
```

从 Git 导出源码到临时目录，未复制工作区的 `_build`、`.mooncakes` 或 `out`。第二次演练还使用了独立 HOME 和空的包索引、依赖缓存，复用已安装的编译器、标准库及头文件。实际重新下载依赖后，格式、编译、11 个 MoonBit 测试和三组 CLI 验收检查均通过。默认后端的 `moon test` 也通过。这是本地源码演练，公开仓库克隆、Linux CI 和 Mooncakes 发布均未验证。

| 小院文件 | SHA-256 |
| --- | --- |
| out/scene.obj | `8cf18bfed63fcfaef19409575e06acd99721ef5ec56eecfc1093e5e871d97382` |
| out/layout.json | `4fd3baf74e11de932b1bbc322664e2d0cd32f6484ca2f472fd7363fb5eab8f8d` |

## 按演示顺序核对

1. [单砖](../examples/paving.json) 默认 0.24 × 0.06 × 0.12 米，XYZ 分别为宽、高、深。0.72 × 0.48 米的地面得到 12 个节点、96 个顶点和 144 个三角形。配方副本 [upgrade.json](../examples/upgrade.json) 只改为 `forge/brick@1.1.0`，上沿默认提亮 8。旧版与新版并存。[回归测试](../tests/regression_test.mbt) 固定第一块颜色、顶点和索引，拒绝 latest。
2. [双砖方块](../examples/weave.json) 使用同一规则，组合 6 个方块和 12 个子砖。交替方向仅允许方形占地。[独立验证脚本](../scripts/acceptance.py) 加上平移、90 度旋转和两倍缩放，用导出的父子四元数还原第一块砖锚点，结果为 (1.12, 2, 2.76) 米。
3. [小院配方](../examples/courtyard.json) 的 blue 影响五段墙与 front。rear 在组合上覆盖颜色，删除该字段后恢复共享色。gateTree 通过 edits 单独改变树冠。脚本逐一比较修改前后的实例集合。
4. [小院生成函数](../courtyard/yard.mbt) 用院宽计算地面、入口、围墙和路面。院宽从 6.24 改到 7.2 米后，北墙首行由 26 块增至 30 块，节点总数由 1,866 增至 1,970。单独改变 lawn.seed 只影响 lawn。
5. 单独取出 grove 与 lawn 得到 [植被配方](../examples/vegetation.json)。换成 [外部树](../examples/vegetation-external.json) 后，158 个节点的 ID、位置、旋转、缩放和种子保持一致。外部资源键由宿主映射，完整导出会指出缺少网格的路径。
6. [扩展测试](../tests/extension_test.mbt) 登记菱形地砖和居中规则。前者套用内置铺地，后者摆放内置砖。登记前后完整小院布局保持一致。按 [Agent 指南](../SKILL.md) 可定位查询和示例。

## 独立读取与预览

[预览](courtyard.png) 来自导出的 OBJ。实测使用 [Trimesh](https://trimesh.org/) 4.12.2 独立解析，检查面绕序一致、三角形面积非零且存在顶点色。使用 Matplotlib 3.9.4 初查时发现大三角形前后遮挡排序不准确。随附的 [预览脚本](../scripts/preview.py) 用 NumPy 深度缓冲和 Pillow 输出带光照的图，检查了入口、编织纹、瓦棚与植被。预览光影不写入 OBJ。可选复跑步骤如下。

```sh
python3 -m venv out/viewer
out/viewer/bin/python -m pip install trimesh==4.12.2 numpy==2.0.2 pillow==11.3.0
out/viewer/bin/python scripts/preview.py out/scene.obj
```

输出为 `out/scene.png`。脚本针对本项目的小型示例。OBJ 保留各个单元的完整三角形，包含接触面。草叶有双面三角形，场景不保证封闭或适于 3D 打印。

## 配方和交换约定

- 配方与布局各自的 format 都是 1。配方必须有 0 至 2147483647 的整数 seed。能力 ID 精确匹配。可内嵌定义，也可用项目 ref 引用并通过 freeze 固化。用 `list` 查已有版本，升级时保留旧文件。
- 生成器默认值由 fields 提供，预设 params、子节点 override、外层调用 override、目标实例 edits 依次叠加。show 的 overridable 标记外观字段，instanceEdit 说明其他字段的占地复核条件。编辑同时核对路径和逻辑资产 ID。若保留同一 ID 却改变其语义，调用者须自行复核。
- 右手系、米制、Y 向上、前方 −Z。输入 yaw 和 pitch 使用度，先绕 X 再绕 Y。仅支持正的统一缩放。布局输出局部 XYZ、XYZW、XYZ，按缩放、旋转、平移再应用父变换。组合父节点也计入总数。顶层 parent 为 null。
- size 表示底面中心锚定的矩形体，radius 表示圆形占地。anchor 是模型坐标里的锚点，外部导入方先从模型顶点减去它再应用变换。组合子节点导出的位置已扣除父组合锚点。检查会提示子盒超出声明的组合盒。未接入实际游戏引擎。
- `forge-seed@1` 在 [registry.mbt](../registry.mbt) 中按 UTF-16 单元混合，按根种子、分支 ID 和分支种子派生，再按实例路径或候选点派生。铺地和墙按行列编号，散布按候选点编号。改变拓扑后应重新检查编辑目标。
- 铺地、墙、屋面仅保留放得下的完整单元，余量留空。错缝墙奇数行两端会有退进。缝宽可为零，瓦片实际步长至少 0.001 米。空区域允许空布局，空 OBJ 被拒绝。散布每分支目标最多 1,000，尝试最多为目标数的 12 倍，只检查本分支内部间距。
- 每个场景最多 20,000 个实例、500,000 个顶点、1,000,000 个三角形。组合深度最大 32。参数错误、悬空引用、循环、失效编辑和资源缺失返回非零退出码。无完整物理碰撞检查或跨平台浮点逐字节保证。
