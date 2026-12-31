# 许可、依赖和参考来源

仓库根 [LICENSE](../LICENSE) 与 [moon.mod](../moon.mod) 都采用 [MIT](https://opensource.org/license/mit)，版权行是 2026 vivaciel。范围为本项目提供的源码与示例。第三方依赖按其自身许可使用。本次核对的是源码交付，未将工具链、依赖安装目录或现成引擎打进仓库。

## 本项目实现了什么

- [登记和随机数](../registry.mbt)、[生成器与排列](../library/)、[配方、组合、实例覆盖及分区](../recipe/)、[命令行和导出](../cmd/forge/)均在项目内实现。小院来自[院宽派生函数](../courtyard/yard.mbt)与[示例配方](../examples/courtyard.json)。项目历史从[设计与验收清单](https://github.com/vivaciel/moon-asset-forge/commit/6e776eb3edd40dab36fe23cf1cd583b5af18e845)开始。
- 小院、咖啡馆、街道等示例用参数、规则和项目代码建造。首页小院对照是两份 OBJ 的[独立渲染](verification.md#重建首页图片)。[画风图册](looks/README.md)来自工具的模型和渲染器。[江湾和展柜](../studies/real/README.md)是本项目配方生成的网格包在 WebGL 交互稿中的截图。未在跟踪清单中发现第三方成品模型。示例中的 `game/pine` 等只是外部键，不包含对应游戏资产。用户提供的外部素材仍需自行确认使用权。
- 使用 Codex 辅助需求分析、编写与修改代码、生成案例、调试、回归及整理说明。在 0.1.1 中，AI 参与了缺角、树冠和瓦肩算法、CLI 后端排查、示例及验证工作。[三组对照图](verification.md#生成器实物对照)由本地程序读取生成的 OBJ 渲染。工具运行无需模型服务。参赛者本人核实申报内容、贡献范围和讲解，见[所有者讲稿](owner-guide.md)。

## 依赖核对

| 范围 | 版本与许可 | 实际用处 |
| --- | --- | --- |
| 必需 | [MoonBit 工具链](https://www.moonbitlang.com/download)附带的 [core](https://github.com/moonbitlang/core) 1.0.0-rc3+59b6157b9，Apache-2.0，另见上游 NOTICE | 标准库、数学、集合、JSON、环境与编码。编译器和系统 C 工具另行安装，未将工具链整体认作标准库许可 |
| 必需 | [moonbitlang/x](https://github.com/moonbitlang/x) 0.5.10，Apache-2.0 | [CLI 导入](../cmd/forge/moon.pkg)用 fs 读写、crypto 做快照和短指引的摘要核对。版本按干净安装的模块清单记录 |
| 可选 | Python 3.9.6 / 3.12.16，PSF 许可 | 独立读文件、进程回归、Atlas 分片与样例作者脚本。标准回归无 pip 包要求 |
| 可选 | [Trimesh](https://trimesh.org/) 4.12.2，MIT。NumPy 2.0.2，BSD-3-Clause。Pillow 11.3.0，MIT-CMU | OBJ 解析、光栅化、PNG。取自本轮安装的发行包元数据与许可证，NumPy 等二进制包的随附组件另有通知 |
| 可选 | [Three.js 0.174.0](https://registry.npmjs.org/three/-/three-0.174.0.tgz) 和 OrbitControls，MIT | [打包程序](../scripts/inspector/preview_pack.py)核对归档 SHA-256，离线 HTML 嵌入库及许可。源仓库未捆绑归档 |
| 仅额外验证 | Node.js 24.24.0，MIT 及随附声明。Playwright / playwright-core 1.58.2，Apache-2.0。Chrome 159，按厂商条款单独安装 | 浏览器探针。可选 edit_cost 使用 jq 1.6+，按其 MIT 和随附声明使用。上述工具均不参与网格生成 |

CI 引用 actions/checkout@v4 与 actions/setup-python@v5，在运行器上安装依赖。发布含第三方代码的二进制包或网页前，按实际打包内容复核各项目的 LICENSE、NOTICE 与随附组件，保留对应声明。

## 设计参考和独立验证

- [Anime Meadow](https://github.com/andrewtdiz/anime-meadow) 的树冠受光与叶簇、弯曲草叶和岩块削面提供了设计参考。本项目用 MoonBit 生成可导出的网格，以已有检查器补充表面明暗，没有引入对方的源码、纹理或运行时依赖。见[林缘对照](../studies/meadow/README.md)。

- [创作流程](creation.md#为什么保留现有架构)列出 SceneCraft 的场景复用实验、OpenUSD 的分层覆盖、Unreal 的分层生成。它们用于比较工作方式。
- [细节设计](detail.md)记录 Blender 的曲线转网格、点上实例与烘焙、Unreal 的层级细节等设计参考。[交换边界](design.md)记录 Unity、Unreal、Godot 与 Three.js 的格式资料。没有据此声称已接入这些引擎。
- 数据核验分别走 [Python 标准库读 OBJ](../scripts/acceptance.py)、[Trimesh 读网格](../scripts/preview.py)和[实包观察](observation.md)。[Three.js 拾取对照](creation-review.md)属于历史实验。这些依赖、资料与实测结果和项目原创的生成算法分开列示。

## 水面和高光的实现参考

[Three.js r174 的 Water](https://github.com/mrdoob/three.js/blob/r174/examples/jsm/objects/Water.js) 和 [Water2](https://github.com/mrdoob/three.js/blob/r174/examples/jsm/objects/Water2.js) 可对照镜面相机和折射开销。[Three.js 环境光预过滤](https://github.com/mrdoob/three.js/blob/r174/src/extras/PMREMGenerator.js) 可对照不同粗糙度的环境反射。[Cozywater 的岸线说明](https://github.com/LeanEntropy/cozywater/blob/v0.4.4/docs/shore.md) 说明了水深、岸距和沙滩湿痕的关系。MoonAssetForge 从 pack 的三角面直接计算水深和岸距，沙滩与水面共用同一段时间函数。[程序化水面示例](https://github.com/boona13/threejs-grass-water-shaders/blob/main/src/water/waterShader.glsl.ts) 用于比较岸边泡沫和解析天空。仓库里的材质实现为本项目编写，没有引入这些示例的代码、贴图或额外运行依赖。
