# 哪一部分由 MoonBit 实现

从 [命令分派](../cmd/forge/main.mbt) 到 [目录](../project/catalog.mbt)、[配方](../recipe/scene.mbt)、[规则](../library/rules.mbt)、[网格](../geometry.mbt) 与 [OBJ](../recipe/obj.mbt) 同在 native 可执行文件里。通过 `sh scripts/verify.sh core` 可以复跑这条链路。把 Python 从 PATH 移除后的实际对照见[验收记录](verification.md)。

## 统计口径

写实与门窗功能提交 [721845e](https://github.com/vivaciel/moon-asset-forge/tree/721845edf8923a79836f2e92e7b45735bea70f55) 用 `python3 scripts/source_stats.py 721845e` 统计，全部源码中 MoonBit 占 49.846%，去测试后占 63.420%。下述核心运行时口径中 153 份文件均为 MoonBit。WebGL 交互预览和 GLB 导出另外使用 JavaScript。

12 月 27 日按同一程序复核 0.1.1 的功能提交 `c502edf`。MoonBit 有 158 份源码、933,481 字节，占 52.414%，去测试后为 73.929%。核心运行时仍为 128 份 MoonBit 源文件。0.1.0 对应的公开提交 `41224bf` 为 52.257%。上述比例由本地脚本统计，GitHub 会单独计算。

以下保留 12 月 25 日的历史对照，基线为公开提交 `3cf9b25`，候选代码为 `3ba57ce`。表中每格按 **文件数 / 物理行 / 代码行 / 字节 / 字节占比** 排列。复核用完整 Git 历史和 Python 标准库，分母是同一行组内各语言的字节和。可直接把最后一个参数换成 HEAD。

```sh
python3 scripts/source_stats.py 3cf9b25
python3 scripts/source_stats.py 3ba57ce
```

| 范围 | 语言 | 公开基线 | 本地候选 |
| --- | --- | ---: | ---: |
| 全部源码 | MoonBit | 153 / 31420 / 29182 / 907033 / 51.996% | 157 / 31849 / 29578 / 919830 / 52.257% |
| | Python | 75 / 16243 / 14426 / 776541 / 44.515% | 76 / 16232 / 14411 / 776524 / 44.115% |
| | JavaScript | 6 / 1094 / 1061 / 46525 / 2.667% | 6 / 1094 / 1061 / 46525 / 2.643% |
| | HTML | 2 / 189 / 189 / 12162 / 0.697% | 2 / 189 / 189 / 12162 / 0.691% |
| | GLSL | 1 / 53 / 52 / 2182 / 0.125% | 1 / 53 / 52 / 2182 / 0.124% |
| | Shell | 0 / 0 / 0 / 0 / 0% | 1 / 91 / 87 / 2997 / 0.170% |
| 去测试 | MoonBit | 126 / 27066 / 25032 / 782557 / 73.596% | 128 / 27358 / 25297 / 791064 / 73.807% |
| | Python | 23 / 5164 / 4536 / 232298 / 21.847% | 24 / 5153 / 4521 / 232281 / 21.672% |
| | JavaScript | 3 / 826 / 799 / 34112 / 3.208% | 3 / 826 / 799 / 34112 / 3.183% |
| | HTML | 2 / 189 / 189 / 12162 / 1.144% | 2 / 189 / 189 / 12162 / 1.135% |
| | GLSL | 1 / 53 / 52 / 2182 / 0.205% | 1 / 53 / 52 / 2182 / 0.204% |
| 核心运行时 | MoonBit | 126 / 27066 / 25032 / 782557 / 100% | 128 / 27358 / 25297 / 791064 / 100% |

- [统计程序](../scripts/source_stats.py)读取 Git 提交对象。扩展名包括 .mbt、moon.pkg、moon.mod、.py、.mjs、.cjs、.html、.glsl、.sh。基线五种语言的字节数与当次 GitHub languages 接口逐项一致。生成接口 .mbti、扩展测试模板 caps.mbt.in、配方数据、图片、Markdown 和工作流 YAML 单独管理，未当作独立程序。未修改语言标记。候选数字是本地统计，待 GitHub 独立计算。
- 物理行含注释与空行。代码行按非空行估算，去掉整行注释前缀及 Python 独立说明字符串，含行内注释的代码仍计一行。去测试排除 tests 包、测试后缀、两个 test_ 前缀脚本、下列独立回归、浏览器探针和验证入口。保留性能、预览、分析、作者脚本和 Atlas。核心运行时进一步限定为源树中搭建库和 CLI 的包，排除 scripts、studies 和第三方依赖。没出现的语言为零。
- 76 个 Python 文件中 52 个是测试与复验，合计 544,243 字节。其他 24 个包括真实工具逻辑。60% 只是内部参考值，保留跨语言验证能发现同一实现自测容易漏掉的错误。

## Python 文件逐组清点

下表默认在 [scripts](../scripts/) 下，省略 .py。子目录单列。职责按主要用途归类，很多自动化脚本同时独立读取产物。

| 主要用途 | 文件 | 检查对象或保留原因 |
| --- | --- | --- |
| 端到端与独立验证 | acceptance、discovery、compare_legacy、inspector/extension、inspector/verify、scenes | 不调用内部断言，直接读 OBJ、布局、旧版本文件、外部扩展、共享网格 |
| 实例与作品回放 | focus、refinement、review、reuse_town、studies/tide/check、studies/transfer/check | 核对精修范围、跨项目重放与受保护物件 |
| 命令测试 | search_test、locate_test、guide_test、brief_test、edit_test、accept_test、child_keep_test、adopt_test、batch_test、handoff_test、reuse_test、shared_test、scope_test、world_keep_test | 检索分页、缩短回包、编辑与收录后再调用真实 CLI |
| 建模测试 | sweep_test、mount_test、surface_test、style_test、detail_test、creator_test、layers_test、slots_test、options_test | 检查几何、材质、层间联动、造型与多稿结果 |
| 规划测试 | world_plan_test、grid_test、field_test、land_test、intent_test、road_test、method_test、atlas_test、atlas_pack_test、delivery_test、tile_test、drift_test、preserve_test | 分区、路网、规划、实际打包一致性和损坏拒绝 |
| 独立图像与交互测试 | observation_test、inspection_test、journey/test_build、journey/test_notes | 从真实导出物复验遮挡、装配、页面和手记 |
| 地图业务与文件管理 | atlas、atlas_cache、atlas_pack | 分片查询、区域标注、差异归类、草稿编排、校验与复用，详见下节 |
| 独立观察与分析 | assembly、inspect_detail、observe、perspective、sightline、zone_coverage | 网格接触、机位、投影、深度缓冲、遮挡、跨区漏载。与 MoonBit 的空间计算保持独立 |
| 预览与辅助 | preview、board、references、inspector/preview_pack、journey/build、journey/check_notes | OBJ 独立渲染、候选拼板、本地参考取色、HTML 打包和保留请求核查 |
| 性能与计量 | edit_cost、set_cost、reuse、studies/tide/pack_bench、studies/tide/scale | 测量调用、文件、共享率和不同构建策略。保留进程外计时和对照 |
| 作者示例 | studies/market/propose、studies/tide/make、studies/transfer/scene | 作者确定候选、布局与题材，输出可编辑输入，几何由 Forge 构造 |
| 仓库维护 | source_stats | Git 文件与行数核验，未被建造链路引用 |

## 本轮迁移的边界

| 操作 | MoonBit | 保留的 Python |
| --- | --- | --- |
| 整图与分区 | [全局采样与重放](../recipe/world_plan.mbt)、[区界](../recipe/grid.mbt)、[邻区](../recipe/world.mbt)、[铺路接触](../library/land/contacts.mbt)、[批次依赖](../recipe/topology.mbt) | Atlas 读取 topology.json，加入项目方标注，建立磁盘分片与分页目录 |
| 局部更新 | [实例试改](../cmd/forge/atlas.mbt)、[约束](../recipe/zone_edit.mbt)、[差异](../recipe/placement_diff.mbt)、[审计](../recipe/audit.mbt)、[采用](../cmd/forge/accept.mbt) | Atlas 保管草稿链、预判影响、挑选需重算的区和汇总差异。全图更新仍要重算规划 |
| 资产处理 | [收录](../cmd/forge/shelf.mbt)、[复用](../recipe/reuse.mbt)、[原型编码](../recipe/pack.mbt)、[实包写入](../cmd/forge/pack.mbt) | atlas_pack 检查旧包与输入的等价性，复制可复用文件，其他区调用原生 world-pack |
| 场景编辑 | [选择](../recipe/locate.mbt)、[精修](../cmd/forge/focus.mbt)、[重套覆盖](../recipe/reapply.mbt) | 观察与手记程序只提供实物读数和候选复查，项目作者决定采用 |

过去 Atlas 在 Python 中从世界变换倒推矩形、再次遍历所有区对，用浮点坐标重建铺路格，并自行解析资产引用。现在分区校验时顺带记录邻区，土地表面按原格网计算接触，批次使用规划阶段解析的道路关系。见[无需 Python 的调用](atlas.md#无-python-读取规划结果)。普通构建不计算这张表。避免本轮连带替换缓存、文件复制、完整性检查和已有离线索引协议，这些逻辑有跨平台测试和独立失效场景。

[实测记录](verification.md)涵盖 128 区前后对照、局部稿重放、未改区及拒绝路径。旧索引跨工具版本继续编辑前须从所需原计划重新建索引。
