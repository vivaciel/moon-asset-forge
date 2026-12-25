# 带走一份可重算的区域方法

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
