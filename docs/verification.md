# 验收记录

## 写实与画风

2026-12-31，GitHub main 源码版。在 macOS 上用 Moon 0.1.20261218、Node 24.24.0 和 Chrome 159 验证。[写实场景复现](../studies/real/README.md) · [画风图册](looks/README.md)

- 四层复测时，native 和默认测试各 155 项通过。[灯稿](accents.md)开启自动接头后从 324 面增至 708 面，关闭后 OBJ 和布局与原稿逐字节一致。另测了单件修改、旧稿重接、轻量包解压和离线重放。
- [木材、挂布与陶瓷](../studies/real/README.md#只改一只陶罐)共用 3 份几何。只改左罐开片后保存并撤销，画面复原。组合 GLB 经 glTF Validator 检查为 0 错误、0 警告。织物逆光在 GLB 中使用双面透明近似。
- 对 17 种写实表面逐一操作 53 个可见的整槽滑杆，从 15% 调到 85% 时预览和 GLB 均有变化，调回后预览复原。此项只验证响应和复现，未对第三方引擎的照明作比较。
- 江湾 9112 个实例，8995 个可绘制。网页里换时段、调透光和灯带、撤销并保存，另查[展品跟随和遮挡边界](glazing.md#实测范围)。江湾和橱窗的静态 GLB 用 glTF Validator 分别检查，均为 0 错误、0 警告。
- 三维预览依赖本地浏览器和 Three.js。GitHub 上的 `portable-20261231-5` 用于静帧，另在空目录用其 `forge.mjs` 实测了首页的灯和左右试色图。

## 0.2.2 复验与安装

2026-12-31，macOS 26.6 arm64，moon 0.1.20261218，Node.js 24.24.0，Python 3.9.6。使用独立目录，运行 [CI 同款入口](../.github/workflows/ci.yml)。图像依赖版本见[重建首页图片](#重建首页图片)。

| 本地检查 | 结果 |
| --- | --- |
| `sh scripts/verify.sh` | 格式、警告、两种默认测试入口、配方、导出、布局、编辑、分区与场景重放通过 |
| `sh scripts/verify.sh images` | 预览、机位、可见性、遮挡与候选比较通过 |
| `python3 -B scripts/portable/test.py` | 解压后用 Node 复验，含离线、按需取用、双面、精修和错误输入。网络用本地数据模拟 |
| `moon test --target all` 及加 `--release` | 两种模式各自通过 native 116、wasm 116、wasm-gc 115、JS 117。wasm-gc 只测库 |
| [三分钟演示](owner-guide.md) | 两版小院从 OBJ 重建的对照图与首页逐字节一致。只改门口树后，顶点坐标及三角面索引均未改变 |

首次回归发现 `search 原坐标` 漏掉了 `align:"drawing"` 的提示，修复后按原断言复跑。测试验证几何、数据和操作结果，造型偏好留给作者判断。

### 独立 CLI

从[首页](../README.md#只安装已发布的-cli)安装后，在空目录运行 `"$forge" search 自由起形`，应有带 `parts` 的 `example`。`search --in 渲染` 有三项，`search --in 画风` 在空项目为零。按[起稿步骤](quick.md#从几笔轮廓到局部细化)试光。切到完整项目再搜画风、松树和蓝砖。默认检索和旧脚本的差异见[迁移说明](search.md)。

用 `"$forge" search 贴在上面` 取带斜板和饰片的 `example`。改底板的 `roll` 后，饰片应跟着旋转。用完整配方的 `forge/sweep@1` 也可以直接填入 `outline`、`depth` 和 `rim`。带预览的构建会在有遮挡时返回 `occlusion`，同机位对照只检查新稿。

`scripts/guide_test.py` 会把单个可执行文件复制到新目录，核对分类、渲染卡、空目录覆盖和文档入口。`scripts/sections_test.py --images` 在旁边放一个会退出的同名脚本，对比安装形态和源码构建的 PNG 及预览记录。构建时由 MoonBit 从现有脚本和渲染卡生成嵌入文件。独立程序只在请求预览时临时写出所需文件。

## 0.1.x 历史记录

2026-12-27。先读[申报逐项对照](release-plan.md)，再按 [README](../README.md#第一次运行) 从新目录跑。原生 CLI 与库是主要入口。下表区分源码回归与注册表安装。

| 对象 | 证据及范围 |
| --- | --- |
| [公开 41224bf](https://github.com/vivaciel/moon-asset-forge/commit/41224bfbf7a53066300429d89d9a1b013d520aa1) | 独立匿名克隆与空包缓存复验。macOS 和 [Ubuntu verify](https://github.com/vivaciel/moon-asset-forge/actions/runs/51808261946/job/160167040361) 的 native 与默认后端各 95/95，标准库脚本 49 条、图像命令 5 条。CI 只跑 Ubuntu，旧日志含 Node 20 弃用提示 |
| [已发布 0.1.0](https://mooncakes.io/docs/vivaciel/moon_asset_forge@0.1.0) | 匿名 `moon add` 和 `moon install` 已验证。包 SHA-256 为 `0eeb091691c455d5be8ee6bd7117c82f0cbeea1b6a554e67a9e2fc4b9400edd1`。386 个文件对应公开版 388 个跟踪文件，少 .gitignore 和 CI 工作流。独立消费者调用库生成两种院宽，安装版 CLI 与源码 release 的 OBJ 和布局一致 |
| 0.1.1 的[功能快照 1d6f390](https://github.com/vivaciel/moon-asset-forge/tree/1d6f3907c0408a38f8b06b2606a49fcd45efe8c9) | [Ubuntu 26.04.1 verify](https://github.com/vivaciel/moon-asset-forge/actions/runs/52080581008) 和 macOS 26.6 arm64 干净归档均通过格式、严格检查、native 101/101、默认 101/101、50 条标准库脚本和 5 条图像命令。macOS 另测独立登记与冻结，17 个无关节点不变 |

0.1.1 在功能快照之上只更新模块号和使用说明。可对照[注册表](https://mooncakes.io/docs/vivaciel/moon_asset_forge@0.1.1)、[main 上各提交的 CI](https://github.com/vivaciel/moon-asset-forge/actions/workflows/ci.yml?query=branch%3Amain) 和[匿名安装命令](../README.md#只安装已发布的-cli)。用 `git diff --stat 41224bf HEAD` 审阅增量。工具链与下方 12 月 25 日记录相同，另用 Node 24.24.0 测 JS。模块号和配方内的生成器 ID 分别锁定。

## 后端与文件系统

0.1.0 在 `moon test --target all` 的 wasm-gc CLI 编译处失败，首错为 `cmd/forge/accept.mbt` 调用 `fs.identity`。当前 x 在该后端还缺失独占创建等 API。0.1.1 只在 [cmd/forge/moon.pkg](../cmd/forge/moon.pkg) 声明 `all-wasm-gc`，保留文件身份、同址和防覆盖检查。显式执行 `moon run cmd/forge --target wasm-gc -- list 双砖` **应报不支持**。这项限制不影响库。

```sh
moon check --target all --deny-warn
moon build --target all --debug
moon build --target all --release
moon test --target all
moon test --target all --release
moon test --target wasm-gc
```

| 目标 | 两轮 all 测试各自结果 | 0.1.1 CLI 实测 |
| --- | ---: | --- |
| native | 101/101 | 运行完整项目回归 |
| wasm（默认） | 101/101 | moonrun 下检索、两份实物导出及缺版本拒绝 |
| js | 102/102 | Node 下同样通过。新增一项回归检查 Node 的可执行文件、脚本路径双前缀，修复旧版真实调用误入帮助的问题 |
| wasm-gc | 100/100 | 限 SDK，未编译 CLI，也不含 CLI 的快照测试 |

本工具链的 all 未包含 LLVM，本机 LLVM 链接提示后端未启用。未验证 Windows、浏览器文件系统或 JS/Wasm 的所有编辑命令。另把 0.1.1 源码与独立消费者放入本地 MoonBit 工作区，四个后端各通过两项外部调用测试，覆盖两种院宽和新旧生成器。用 `moon info --target native` 生成的 8 份接口清单与 41224bf 一致。

## 12 月 25 日的源码核对

以下仅保留当时的克隆、CI 和工具链记录。

| 版本 | 实际环境 | 结果 |
| --- | --- | --- |
| [公开 3cf9b25](https://github.com/vivaciel/moon-asset-forge/commit/3cf9b25a04f1567c5146df18aef192579c10dda4) | GitHub 匿名完整克隆，macOS 26.6 arm64 | 首次更新索引至默认小院导出 49.084 秒。格式和严格检查通过，native 和默认后端各 91/91，原 CI 49 条标准库命令及 4 条图像命令通过。另跑带图选稿和浏览器检查 |
| 同一公开提交 | [Ubuntu 26.04.1，verify 作业](https://github.com/vivaciel/moon-asset-forge/actions/runs/51777656491/job/160069470328) | 日志显示同版 moon、moonc、x，格式、严格检查、native 91/91、标准库及图像回归成功。图像步骤用 CPython 3.12.16。未从该日志推断默认后端或本轮新脚本通过 |
| 候选代码 3ba57ce | 第二次匿名完整克隆，再用 Git bundle 导入两个本地提交，分离检出。另一套空 HOME 和缓存，macOS 26.6 arm64 | 首页准备至两次导出 42.804 秒，格式、严格检查、native 95/95、默认 95/95。49 条标准库和 5 条可选图像命令通过。额外复验见下文。运行后 git status 无变动 |
| 当时的 Linux 范围 | 3ba57ce 在本地复验 | 后续公开提交 41224bf 对应的 Ubuntu 作业见页首 |

两次均使用现有工具链的 bin、include、lib 和 share 副本，独立 HOME、包索引和依赖目录。未复制原开发目录的 `out`、`_build`、`.mooncakes`、未提交文件或私有输入。未验证从空白操作系统安装编译器。工具链为 moon / moonrun 0.1.20261218、moonc v1.0.0-rc3+59b6157b9、Apple clang 21.0.0、Git 2.50.1、moonbitlang/x 0.5.10。Python 3.9.6。计时含下载依赖，不含安装工具链、克隆或渲染，网络和硬件会影响结果。CI 安装通道会更新，复现时保存 `moon version --all`。

## 验证顺序

先运行 README 的小院流程，再按需求分层。下面的标准回归会重建 out/tide 和 out/transfer，请在测试副本中运行。脚本依赖 assert，勿开启 Python 优化模式。

```sh
sh scripts/verify.sh core
sh scripts/verify.sh
```

第二条已包含第一条。它们和 [CI](../.github/workflows/ci.yml) 共用[同一清单](../scripts/verify.sh)。标准流程含 15 组 [acceptance.py](../scripts/acceptance.py) 检查、跨配方、冻结、实包、规划和编辑。真实失败样例返回非零，包括 `show forge/brick@latest` 缺精确版本、`yard 3` 越界和 `build examples/vegetation-external.json out/no-mesh` 缺 game/pine。手记测试最后一条示例返回 blocked 是预期的保留冲突，以测试进程退出码为准。

**隔离 Python**　12 月 25 日先确认 NumPy、Pillow、Trimesh 均不可导入。完成标准流程后，以绝对路径运行已编译的 forge，可执行文件搜索路径只设为不存在的目录。独立生成八个最小配方并 check，执行两版小院 build、外部植被 layout、星盘 freeze 和 build、地形规划与分区快照。两院、星盘的 OBJ 和布局及植被布局与正常路径的对应文件逐字节一致。27 日用新版在同样的受限 PATH 下复跑两种院宽。编译与依赖下载仍需正常 PATH。

```sh
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
PATH=/nonexistent "$forge" build examples/courtyard.json out/no-python
cmp out/base/scene.obj out/no-python/scene.obj
cmp out/base/layout.json out/no-python/layout.json
```

## 重建首页图片

本节重建小院对照图。江湾和其他画风分别见[场景](../studies/real/README.md)与[图册](looks/README.md)。先用 README 导出两版 OBJ，在仓库根执行。已在新虚拟环境从发行包安装。图像层 CI 用 setup-python 安装到当前运行器，调用同一个 images 入口。

```sh
python3 -m venv out/viewer
out/viewer/bin/python -m pip install trimesh==4.12.2 numpy==2.0.2 pillow==11.3.0
out/viewer/bin/python scripts/preview.py out/base/scene.obj --compare out/wide/scene.obj --output out/compare.png
PATH="$PWD/out/viewer/bin:$PATH" sh scripts/verify.sh images
```

目标是让读者看清宽度和围墙数量的联动，保留入口、路面和棚顶。两稿共用 [preview.py](../scripts/preview.py) 默认视向 [0.39, 0.88, 1]、取景和光照。参考图直接采用 out/compare.png。旧文档单幅图使用早期渲染结果，不要求与现版 PNG 相同。Trimesh 对两份网格的顶点色、面绕序、三角形非零面积检查通过。标准库另查 OBJ 索引、坐标范围与布局。把宽院 gateTree 冠色从 [211,109,42] 改为 [45,120,90] 后，1,970 条实例记录中仅该树变化，OBJ 中 18 行改变。

| macOS native debug 文件 | SHA-256 |
| --- | --- |
| out/base/scene.obj | `8cf18bfed63fcfaef19409575e06acd99721ef5ec56eecfc1093e5e871d97382` |
| out/base/layout.json | `4fd3baf74e11de932b1bbc322664e2d0cd32f6484ca2f472fd7363fb5eab8f8d` |
| out/wide/scene.obj | `a52b8836601f53e3ed220929e2461b3ccc1b3d3b8b116357041a7a408c211feb` |
| out/wide/layout.json | `9aba56cb8a959dc32f2e1b4a89c9af77f78642ce580f7fd66b3889001983c889` |
| out/compare.png | `78a2b8b5bdee9b6e76e23b342a5c127405b369a1060ae5d3de65e43a838d093c` |

## 兼容基线与精度

从有完整 Git 历史的本地仓库运行，脚本会在临时目录编译所选历史源码，仅指定可信修订。

```sh
python3 scripts/compare_legacy.py
python3 scripts/compare_legacy.py --revision 41224bf
python3 scripts/compare_legacy.py --revision 41224bf --release
```

首条对照 e66ead0 的 11 份布局、9 份 OBJ。后两条分别以相同构建模式对照公开 41224bf 的 19 份布局和 17 份 OBJ。全部逐字节一致。两个外部资产示例只比布局。新版与 41224bf 的两版小院也逐一核对，debug 哈希见上表，release 的 OBJ 相同，布局哈希如下。

| native release | layout.json 的 SHA-256 |
| --- | --- |
| 6.24 米 | `583785b8dbcebc4186ce308012fc3a05226e53d3dd646366c33fcd5a49234711` |
| 7.20 米 | `ec420bed2e656151e5aa5b4e2d12d98b066936d20b0c4c24a2a9bb897e8909ff` |

两种院宽从 debug 切到 release 时，都只有 garden/p33、garden/p55 的 rotation[1] 末位变化，最大绝对差 1.11 × 10⁻¹⁶。另以原院和 seeded.json 比较 native、普通 Wasm、JS，面索引和 RGB 一致，XYZ 最大差约 8.88 × 10⁻¹⁶ 米。精确哈希要锁定工具链、依赖、构建模式与平台。跨构建比较只给浮点量留容差，仍需逐项核对实例、版本、种子和拓扑。

## 生成器实物对照

[用法与字段范围](guide.md#用种子改变形状) · [实测脚本](../scripts/seed_test.py) · [四条规则的最小组合](../examples/versions/seeded.json)

0.1.1 以 42、43、9999、20261227 四个种子分别生成单件。砖 1.2.0、瓦 1.1.0、草 1.0.0、树 1.1.0 各得到四组不同的局部顶点 XYZ，重复 42 得到相同布局和 OBJ。位置、旋转、缩放和参数均保持，计数不含颜色。少量样本不能保证任意两种种子都不同。单件变形可能增加实际包中的网格原型数。

以下每一对均由真实 OBJ 用同一取景和光照重建。先在仓库根执行，使用上文预览环境，`out/seed` 取未使用的目录名。

```sh
mkdir -p out
python3 scripts/seed_test.py --keep out/seed
out/viewer/bin/python scripts/preview.py out/seed/intact/scene.obj --compare out/seed/brick42/scene.obj --eye 0.7 0.75 -1 --output out/seed/chip.png
out/viewer/bin/python scripts/preview.py out/seed/arch0/scene.obj --compare out/seed/arch1/scene.obj --eye 0.06 0.08 1 --output out/seed/arch.png
out/viewer/bin/python scripts/preview.py out/seed/trees/scene.obj --compare out/seed/trees-upgraded/scene.obj --eye -0.37 0.21 1 --output out/seed/trees.png
```

**砖**　固定种子 42，概率从 0 改到 1。左侧整砖 8 顶点 12 面，右侧切去一个上角后 10 顶点 16 面，尺寸均为 0.24 × 0.06 × 0.12 米。[极端尺寸测试](../library/chip_test.mbt)检查棱边配对、面朝向、体积和占地。

![同一块砖只有右图的近侧上角被切去](seed-chip.png)

**瓦**　仅换种子 0 → 1，瓦宽 180 毫米，拱高 65 毫米，竖向厚度 14 毫米，archVariation 取 1。各有 36 顶点、68 面。距左边缘 22.5 毫米处的底面高度约从 13.36 变到 44.36 毫米，拱顶保持原位。

![换种子后的两条筒瓦剖面，拱高和两端不变](seed-arch.png)

**树**　左图三棵均为 1.0.0。右图只把共享版本切到 1.1.0，前两棵冠缘起伏不同，中间的橙色例外仍在。最右侧树保持原版。每稿均为 78 顶点、132 面。另在 pack 中核对资产材质绑定、顶点色、控制树网格与独立重放。

![同一组三棵树，升级两棵，保留第三棵作对照](seed-trees.png)

## 回归、性能与边界

本节为 2026-12-25 的历史对照，涉及当时的两个版本。

- 纯 MoonBit 新增四项测试。[邻区和依赖](../tests/topology_test.mbt)检查旋转、缩放、共边、角点、重叠拒绝、道路别名、跟随和嵌套资产。[路面接触](../library/land/contacts_test.mbt)检查跨行误连、宽路与稠密图超限。首次迁移发现 contacts 多一层数组、默认字符串排序不同、内部 terrain 混入作者批次，修复后重跑。
- 复用 [atlas_test.py](../scripts/atlas_test.py) 的 plan、layers、large、shift 数据分别交给两版。在 128 区、23,967 个根实例的 large 上，交替调用两版 Atlas index 各五次。命令内 ms 中位数为 1,303.08 → 1,292.12，区间 1,284–1,317 与 1,281–1,313，差异落在波动内。未单独计 Python 启动。首次小图新二进制启动曾达 1.33 秒，复跑约 19 毫秒。不可由此推断冷启动或通用加速。
- 排除各版运行时指纹、摘要清单、文件时间戳和新增 topology.json 后，large 与 shift 每套 521 份旧有数据语义相同，各有 520 份字节相同，catalog 的对象次序和数字写法可变。四套输入的 overview、普通查询、near 查询去除计时、读取统计及目录前缀后一致。独立回归确认单件试改复用 127 区，道路改线复用 96 区，全量与复用版已逐区比较 384 个包文件、24,127 个实例。详情见 [Atlas](atlas.md)。
- 小院两版、跨配方路段、精修星盘的布局和 OBJ、外部植被布局与公开版本字节相同。完整 Git 历史下运行 `python3 scripts/compare_legacy.py`，与 e66ead0 的 11 份旧布局及 9 份 OBJ 相同。[进阶指南](guide.md)和 [SKILL](../SKILL.md) 的 shell 示例分别在独立源码目录复跑。
- 加跑 [扩展与河港](game-review.md#本地复跑)、[离线回顾](../scripts/journey/README.md) 的构建与探针、`scenes.py --three` 和[装配检查](inspection.md)的 WebGL 对照。Three.js 0.174.0、Node 24.24.0、Playwright 1.58.2 和 Chrome 159.0.8154.108。四稿手记、漫游、窄屏模拟和同机位材质复查通过。未做手机实机、游戏引擎性能或全部历史成本研究。

## 常见问题

- 找不到 moon 时检查 PATH。旧工具链不认识 moon.mod 时，对照上面的版本和[安装页](https://www.moonbitlang.com/download)。首次访问包索引失败时，确认网络可用再执行 `moon update`。
- 输出目录上级须存在。build 重用目录会覆盖同名文件。layout 不清理旧 OBJ。精修和 Atlas 的工作目录用新名字。
- `missing exact version` 用 list 查登记的完整版本。`stale target` 重新 find 核对路径和资产。`missing mesh` 可先用 layout，或提供能实际绘制的模型。
- 用 `moon run cmd/forge --target native --` 加子命令，或按指南先设置 forge 路径。仓库不要求全局安装同名命令。

---

# 历史验收记录

以下按当时版本保留。11、18、43、46 等数量、README 脚本数和当时未跑的 CI 都是阶段快照。当前结果见[本页开头](#写实与画风)。

## 2026-12-25 玩家视角与实例归因

在仓库根运行。用下文预览环境中的 Python 3.9.6、NumPy 2.0.2 和 Pillow 11.3.0。保留结果时追加 `--keep 新目录`，具体用法和比例分母见[观察与改稿](observation.md)。本地通过格式检查、native 严格检查、46 项单测、README 七个标准库脚本、带图选稿与以下观察测试。该轮新增 Linux 步骤时尚无对应远端记录。

```sh
out/viewer/bin/python scripts/observation_test.py
```

- 用两块同色光闸验证遮挡。后板投影 1,600 像素，全被挡。近面切入前板后四侧与背面仍覆盖 1,296 像素，露出后板 304 像素。另测倒深度、出画、亚像素、同深歧义、相机背后、非法输入、父件偏转与缩放、整组外部替代和原型缺失。
- 两个真实分区逆序加载仍拾取同一灯柱。换到跨区机位后，b02 的整灯有 44 个投影像素，全被 b01 的灯罩挡住。只加载 b02 会得到不同结论。查询回到对应区键与实例。
- 市集入口试三档棚高，超高一稿被拒，按原机位测量另外两稿，保留黄柜台。除目标外的 400 条实例记录一致。用所选稿的前后 OBJ 核对 pack 三角形与颜色。二次复拍结果和 PNG 字节一致。

macOS arm64 本机单次 `/usr/bin/time -l` 测量。以下均含启动 Python、读取已有包、像素查询和写 PNG 与报告，不含导出 pack。完整验收脚本另测为 5.71 秒，复用已编译的 native debug CLI。耗时受机器、缓存、采样密度、视野覆盖和目标数量影响，不能推算实时帧率。

| 输入 | 分辨率 | 节点 | 三角形 | 墙钟时间 | 最大常驻字节 |
| --- | --- | ---: | ---: | ---: | ---: |
| 市集入口 | 640 × 360 | 401 | 41,796 | 0.36 秒 | 87,179,264 |
| 长街 b01 与 b02 | 320 × 180 | 4,546 | 74,520 | 0.28 秒 | 82,509,824 |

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

## 原型复跑方式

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

从 Git 导出源码到临时目录，未复制工作区的 `_build`、`.mooncakes` 或 `out`。第二次演练还使用了独立 HOME 和空的包索引、依赖缓存，复用已安装的编译器、标准库及头文件。实际重新下载依赖后，格式、编译、11 个 MoonBit 测试和三组 CLI 验收检查均通过。默认后端的 `moon test` 也通过。该次原型演练只覆盖本地源码，不含公开克隆、Linux CI 或 Mooncakes 发布。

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

## 轻量包

维护者在源码根运行 `python3 scripts/portable/build.py`，输出 `out/portable/MoonAssetForge-portable.zip`。用 `python3 -B scripts/portable/test.py` 复验解压后的 CLI。

使用者只需从 ZIP 中解压 `forge.mjs` 并用 Node 执行。无需运行源码构建、安装 npm 包或准备 Python。保留压缩包中的许可文件。短示例见[包内说明](../scripts/portable/README.md)。

- **同一套命令**　打包脚本编译现有 MoonBit CLI 的 JS 目标。检索和建模仍调用原来的 `Project`、`discover_short` 和 `build`。只有打包版提供 GitHub 数据读取与 Node 静帧。原生版和普通 MoonBit 构建保持原有本地数据边界。
- **数据**　目录覆盖 project、examples 下一级及 forge.index.json 登记的配方、scenes、shelf、styles 和 art。包内存检索字段和依赖关系，另带 `styles/` 下不超过 512 字节的参数卡，含兼容六版树的秋色卡。三种基础光影仍随 CLI 分发。文字浏览与检索不联网。看缩略图或选用版本化 ID、场景和画风时，按需获取该文件及使用的依赖。远端数据以 JSON 文件为单位，文件内部可能含多个素材。不会拉取整个仓库、执行下载的代码或发送配方和关键词。
- **浏览**　空目录只解压脚本，运行 `node forge.mjs search` 与 `node forge.mjs search 随便看看`，应无缓存目录。再运行 `node forge.mjs search 自然植被 --preview`，首次离线也能看到树、草地和岩石。确认 `preview` 指向的 PNG 有三格，顺序见 `leftToRight`。用 `node forge.mjs search 铺满草地 --out 草坪.json --preview` 验证能直接保存计划并生成静帧。
- **复用**　同名本地文件和同命名空间同版本的本地定义优先。首次取用需要允许访问 `raw.githubusercontent.com`。缓存放在当前工作目录下的 `.forge-cache/`，按 SHA-256 校验，损坏时会报错。设 `FORGE_OFFLINE=1` 可以禁用下载。跨目录传稿可带上缓存，或先用 `freeze` 展开引用。画风、灯光、机位随 `preview.json` 保存，用 `--like` 或 `--compare` 可离线沿用。
- **边界**　自动取用面向首次搜索、起稿、拼入、构建、定位、换色和收录件复用。复杂世界、多区工作流和交互预览请用完整项目。Node 静帧读取 Forge 带顶点色的三角形 OBJ，每模型上限 128 MiB、50 万顶点、100 万三角形。采用与原生版相同的正交取景和配色规则，采样、纹理和浮点末位有差异。只有从配方直接出图才报告遮挡，已有 OBJ 不猜实例 ID。
- **更新**　从当前 main 构建的脚本把远程数据锁在 [721845e](https://github.com/vivaciel/moon-asset-forge/tree/721845edf8923a79836f2e92e7b45735bea70f55)，含橱窗示例。已发布的轻量包 `portable-20261231-5` 仍使用 [881d66c](https://github.com/vivaciel/moon-asset-forge/tree/881d66ccd01c0d6785fb671f166f388a394f9980)。更新目录时先核对目标提交的资源和实际可下载内容，再同步调整 `scripts/portable/build.py` 的版本和摘要。测试脚本用本地文件模拟下载并检查请求清单、校验、断网及本地覆盖。发布前还应在空目录实际取用一套配方与画风。
