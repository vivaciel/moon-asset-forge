# 交接可重算的方法

用 `forge method --help` 看短用法。复制 methods 中的单个版本文件到新项目同名目录。先用 `forge search 关键词`，再照 next 进入。查单个成品可用 [keep](handoff.md)。

## 普通配方

从 [挂接短卡](mount.md) 起步，forge 指工具仓库的 native 可执行文件。下面的命令使用全新文件名。

```sh
forge mount --example > a.json
forge method-save a.json rig@1 --about '{"tags":["沿线部件"]}'
forge search 沿线部件
forge method rig@1
forge method-use rig@1 b '{"scene":{"fin":{"at":0.7}}}'
forge locate b/result.json --id fin --save pick
forge try-edit pick '{"color":[170,50,20]}' work
forge accept work b/pack.json final
forge method-save final/result.json accent@1
forge method-use accent@1 accent '{"scene":{"post":{"override":{"color":[4,5,6]}}}}'
```

- construction 把整份配方和递归项目定义一起保存，按算法重算。每次输出新 result.json 和实包，按 build 数组把 NEW 换成新目录可导出 OBJ。orientation 给出挂接朝向的短帮助。用 `method KEY --inputs` 查全量资产名、扫掠和挂接，`--plan` 取源，`--batch ID` 取顶层行。改 assets.ID.params.path、profiles 或 steps，或用 assets.ID.source 和 params 换一整项。补丁可从 @文件读取。scene、assets、spaces 按 ID 匹配，复杂结构直接改副本。
- 只改另一件时，优先用 scene.ID.override 改顶层调用。若该调用是批次会影响整批。改嵌套件或已有单件精修用 locate 和 try-edit。显式 edits 优先，省略它时按原绑定和字段重放，允许同名挂件跟随曲线。同字段冲突、换绑或移位超出[随动范围](mount.md)会拒绝。只有确实要重新指定时才传 edits，传入会整表替换，空数组清除。
- `method KEY --deps` 查源 ref 和代码位置。须使用支持 forge-construction@1 的构建。代码依赖包括配方声明和本次解析出的 SDK 子件。自写算法由接手者审查后按精确版本在 project/catalog.mbt 登记并重新编译。不会携带、下载或执行外部脚本。实现路径和版本无法鉴别同名同路径下被改写的实现，未收录外部模型、材质文件和脚本环境。文件摘要检查意外改动，不能认证来源。
- 保存时完整重算两次并比较 layout、实包清单和网格。改用时仍须全量解析普通配方，已有精修时还要核验原稿。SDK 入口是 Project::save_construction 和 Project::use_construction，CLI 负责读写和摘要。复测用 `python3 scripts/mount_test.py` 和 tests/extension_test.mbt。

## 区域方法


在项目根目录运行。每个版本一个文件，复用全局计划的语法与校验。以下示例的输入有 route 道路、chairs 和 trees 批次，完整复验用 `python3 scripts/method_test.py`。

```sh
forge method-save plan.json lane@1 --about '{"purpose":"林间入口排布","tags":["路边双排"]}'
forge method-save plan.json lane@2 --freeze
```

复制 `methods/lane@1.json` 到空项目同名位置。只需这个版本文件和相应的编译实现。源配方里的项目 ref 已展开为独立定义，包含递归子件和所有候选。保留输入、seed、批次依赖、params、moves、edits 和限定条件。about 可提供 purpose、tags、note（适用条件）、parent（上个版本）。不覆盖同名版本。

```sh
forge search 路边双排
forge method lane@1
forge method lane@1 --batch trees
forge method-use lane@1 live
forge method-use lane@1 bend '{"roads":{"route":{"points":[[4,12],[25,12],[40,21],[58,21]]}}}'
forge method-use lane@1 custom '{"batches":{"trees":{"rule":"studio/along@1","params":{"spacing":5,"side":-4,"start":2}}},"assets":{"pine":{"source":"studio/marker@1"}}}'
```

- `guide` 给方法数量。卡片列出原引用、所需代码版本、当前缺失实现、批次参数名与保存时验证范围。通过 show RULE 查看完整参数。用 `method lane@1 --plan` 取独立计划，自写脚本可改任意步骤，仍走 world-plan。SDK 用 project.save_method 和 project.use_method，后者返回输入和分区结果。
- method-use 最后一个参数可为 `@patch.json`。roads、batches、spaces、assets 按 ID 合并，不能改 ID。params 与 override 按字段覆盖，换 rule 清旧 params，换成 slots 清原规则和变换。指定新 source、ref 或 children 时替换整个资产定义。land 和网格 zones 按字段覆盖，seed、moves、edits 整项替换。不会把替换内容写回方法。新 ref 由当前项目提供。
- 默认 live 会重算。--freeze 仅把顶层规则的采样结果变成 slots，后续贴地、筛选、混合选型、避让、精修和分区照常执行。要单独固定路线可先 land PLAN --expand。只接管一个批次用 slots PLAN BATCH。产物 NEW/plan.json 可继续编辑或收录新版本。
- 保存时以空 Project 回放，对比主槽、分区和配方。独立实现的版本号必须保留，未打包编译代码、外部资源或材质文件。摘要用于发现文件损坏，不证明外部算法实现没变。用法假设同版本实现兼容。method-use 有原始 edits 时返回 audit，发现移位等问题仍保留新副本供核对，只有 audit.ok 与 complete 均为真才算通过该检查。缺键或失效绑定拒绝生成。核对实物仍需 world-pack，跨轮保留用 [accept 和 rebuild](accept.md)。目录检索读取本地方法文件，宜只放所需版本。

search 与 guide 跳过损坏的单份方法，在 invalidMethods 中报告数量和最多三个文件。method 和 method-use 对指定版本仍严格校验。
