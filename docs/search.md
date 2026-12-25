# 先找可复用的做法

在项目根运行 `moon build --target native --debug`。以下 `forge` 指 `_build/native/debug/build/cmd/forge/forge.exe`。

```sh
forge search 草
forge search 草 --offset 5
forge search 海蓝坐垫
forge shelf sea-seat@1
forge search 沿路
forge show studio/along@1 --example > out/along.json
forge check out/along.json
forge locate examples/vegetation.json 草 --limit 1
```

写入示例前先准备空的输出路径和目录。检索只读元数据。每页最多五条，按 `nextOffset` 继续，直到它为 null。每条结果说明版本、种类、来源和用途，`next` 是直接传给 forge 的参数数组。精修版本看 [shelf](handoff.md)，项目预设、组合及代码项可取配方。要改场景中的一件或一批，把 `locate` 提示中的 FILE 换成真实路径，按现场名称查找。项目名称与实例名可能不同。上述沿路示例生成 3 个航标、648 个三角形。草地场景首条为 lawn/p0，共 155 件。

- 大小写不敏感，多个词放在同一对引号内，以空格分隔，须全部命中。优先完整 ID，再按名称、标签和用途整词匹配，随后是子串、收录材质和作者备注等线索。`match` 对应 id、exact、partial。同档依次列收录、代码与项目，按 ID 和来源稳定排序。不会合并同名项。分页期间若更新了目录，请从头查。
- 登记新同义词用代码项的 tags、[项目 about](discovery.md) 的 tags 或收录时的 `--about`。无自动分词、模糊推断或相似度评分。用途最多展示 48 个字符。旧代码项的来源标为 catalog，带实现路径的显示具体位置。可用 `show ID` 查完整契约。`list` 和 `shelf` 保留原有检索范围。
- `show ID --example` 对代码项输出经过布局验证的完整配方。部件和空间规则使用登记用例，生成器包成单件，旧式区域规则按登记顺序尝试默认生成器，要求能实际排出至少一件。若无兼容默认值会报错，按 `show ID` 的契约自选单元和空间。普通 `show` 中的旧式 example 仍可能是片段。项目用例仍引用项目登记项，跨项目带走时见 [freeze](discovery.md)。缺失索引文件会在检索中列出总数和最多三个路径，使用前需修复。返回命中不代表依赖、网格和样式已经通过检查。
- MoonBit 宿主可用 `Project::discover`，传入目录、关键词、代码登记表、可选的收录 info 数组和 offset。代码项用 `@recipe.code_example(id, book)`。文件扫描和现场 locate 提示由 CLI 提供。

搜“挂件”或“悬挂”得到 technique 时，help 给 [mount 短卡](mount.md)，next 取机器可读配方。method 的 construction 是作者可重算的构造做法，live 和 slots 是区域方法，见[交接方法](methods.md)。零命中表示当前目录未找到，不能据此判断自写算法能否实现。

搜“曲面”“画风”“远景”能找到[三项组合用法](creator-upgrades.md)。technique 的 next 分别取配方、风格卡或精度策略。遇到 style 和 detail 条目先按 next 检查定义、所需版本和下一步，用法与生成器的 `show` 有别。检索同时扫描当前项目的 `styles/` 和 `policies/`，文件名使用 `名称@版本.json`，可单独带走。无效卡片见 `invalidCards` 的总数和前 3 个路径。SDK 可通过 `discover(cards~)` 传入这些元数据。

## 复跑

运行 `python3 scripts/search_test.py`。以下为基线 e72cf8b 与本次检索在相同登记文件上的首包字节数，含行末换行。旧 list 无分页，列全量。规则和生成器的登记标签本轮增加了沿路、草地等别名。

| 词 | 旧 list | 旧 shelf | search | 首屏 |
| --- | ---: | ---: | ---: | --- |
| 草 | 5783 | 1184 | 940 | 生成器、散布规则及三个预设 |
| 海蓝坐垫 | 0 | 425 | 257 | sea-seat@1 |
| 沿路 | 0 | 86 | 257 | studio/along@1 |
| 成团 | 679 | 86 | 527 | 成团规则与使用它的部件 |
| 草地 | 0 | 86 | 942 | 草与散布 |
| 散布 | 456 | 86 | 467 | 成团和区域散布规则 |

旧 list 搜草的前五项全是白盒草稿。新首屏 0 项草稿，全量保留 6 条精确命中和 22 条带“草稿”的子串命中。脚本还会逐条检查当前代码登记表的完整示例，并用临时项目验证新标签、同名、过期索引和重复登记。
