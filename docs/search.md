# 先找可复用的做法

在项目根运行。以下 `forge` 指[安装或构建](../README.md)后的 `"$forge"`。

## 还在构思

```sh
forge search "白墙黛瓦间悬挂着布匹，街角有咖啡杯，三渲二"
```

整句没直接命中时看 `suggestions`。`term` 是原文线索，`next` 是可以自己选的下一步。资产、工具、画风、渲染分开展示，总共最多五条。比如「黛瓦」能借筒瓦造型，「布匹」会拿到一张可以调卷边和弯度的薄曲面。可用 `search 布匹 --out 布.json` 取原稿。描述不会自动改写成场景，只有推荐时也不会替你保存第一项。

推荐从当前目录的标签、短语和已有示例中查找。只做本地文字匹配，可能漏掉同义词或误读否定语句。用短句和标点分开几件东西，想指定摆法仍可搜 `松树 林地`，已知 ID 或版本时直接查 ID。轻量版文字检索无需下载模型，也不会向外发送描述。

## 只看需要的一类

直接运行 `forge` 获得短提示。传 `search 关键词` 自动选一类，或显式指定 `search --in 类名 [关键词]`。不填关键词时浏览该类。手头有稿用 `guide --short 路径`。

**还没有关键词**　用 `search` 看四类概览。搜主题（如 `search 粗模细化`）看三条用法，搜其中的例词（如 `search 亮边`）拿示例。项目中的同名素材优先。用 `search 随便看看` 随机看几项，或用 `search 资产 随便看看` 限定一类。每次重新抽取，选中后按那一项的 `next` 继续。

**只想看图**　轻量包用 `node forge.mjs search 自然植被 --preview` 看本页小图，打开返回的 `preview`。画风和渲染分别用 `search 画风 --preview` 和 `search 渲染 --preview`，取同一座小院比较。缺文件或需要原稿的条目会标明 `skipped`。

**想直接拿一稿**　在完整项目或轻量包中运行 `search 松树 林地 --out 林.json --preview`。它取当前页第一项。可直接保存笔画、示例部件、摆放、占位和整套场景。先看候选就去掉 `--out` 及后续参数。画风、换色配方、收录件和建议仍按各自的 `next` 使用。轻量包在本地检索，只有选用缺失内容才访问 GitHub。独立安装的 0.2.2 也可用 `--out` 保存内置示例，例如 `search 双面 --out 牌.json`。

**旧脚本迁移**　从 0.2.0 起，默认结果改为每页最多三组，带关键词的 `search --short` 与默认相同。单独运行 `search --short` 仍给起步提示。要保持旧的五条分页、来源、命中依据与字段顺序，把 `search 关键词` 换为 `search --full 关键词`，后续的 `--offset N` 不变。SDK 的 `Project::discover` 保持旧行为。短指引中，静帧和交互包的 `next` 改用 `build` 和 `pack`。依赖原脚本参数顺序的调用方可继续直接调用[独立脚本](look.md)。旧的起步示例仍可用 `mount --example` 和 `land --example`。

| 想做什么 | 查询 | 会拿到什么 |
| --- | --- | --- |
| 建模、批量排布或精修 | `search --in 工具 砌墙` | 算法、规则、流程或精度策略 |
| 借用项目内容 | `search --in 资产 咖啡杯` | 单件、组合、预设、收录、做法或整份场景 |
| 选画风 | `search 画风 色块` | 按模型特征选配色、线条和明暗 |
| 决定如何画出来 | `search --in 渲染 三渲二` | 明暗分档、描边、阴影等实现 |

短检索先分组再分页。旧的 `style` 卡按外观配方归入资产。找松树、找松树换季配方、找松树的排布，依次用 `松树`、`松树 换色`、`松树 林地`。没单独起名、只用于组装的子件从浏览页收起，完整 ID 仍可查，命中会带 `part`。精确名称优先于说明中的偶然提及。可以按 `--offset N` 翻页。

### 选画风

`search 画风` 展开前三张，`otherLooks` 另列最多六个 ID 和名字。直接用 `--art ID` 即可，也可以按名称或关键词缩小范围。比如 `search 画风 古风` 比较雾谷和青绿山水，`search 画风 逆光` 比较晚霞和黑白。轻量包在查询末尾加 `--preview` 只取当前页的卡片。已有模型用 `build 初稿 试色 --compare 初稿 --art cel@1`，左边原稿，右边色块三渲二。[看适合的造型和机位](look.md#看画面选方向)。

### 只知道哪里看着不对

`search 提高完成度` 或 `search 优化粗模` 会根据当前项目给出可用方向，挑一条 `next` 即可。可以复用粗模试画风或光影，也可以只改一处再同机位看图。要直接拿一笔，搜 `亮边` 或 `暗缝`。也可搜 `太平`、`太碎`、`上色` 或 `出图`。工具不会读取图像、替你改稿或指定审美。

只在自动短检索遇到对应说法时给建议，每次至多三项。项目已有同名内容或精确标签时优先展示匹配项。带 `--with`、`--in` 或 `--full` 的查询沿用各自检索。画风决定想画成什么样，渲染可以单独换。

**给自己的项目登记内容**　在项目根的 [scenes](../scenes/cafe@1.json)、[art](../art/dusk@1.json)、[render](../render/ink@1.json) 分目录放 `名称@版本.json`，每份沿用示例的 format、id、purpose 和 tags。场景只指向项目内的配方路径，画风写 shape、focus 与 palette，渲染写 effect 和 settings。目录索引只核对身份、元数据和基本结构，颜色或数值由实际预览时校验。无效条目计入 `invalidCards`。显式查画风或渲染时不扫描项目物件。查看[实际使用](quick.md#同一份稿的四个选择)。

## 先拿一份能改的草稿

[草稿示例](quick.md#从几笔轮廓到局部细化)可直接改。`search 自由起形` 返回一份可直接构建的 `example`。旧的 `连续起形` 也到这里。单独搜 `剪影`、`弯线`、`旋转剖面` 或 `画曲面` 可拿一笔。想借位置搜 `相对摆放`，一起复用搜 `成组`。项目的精确名称仍然优先。

从仓库根目录执行以下命令，输出路径选未使用的名字。第一条给候选，第二条是把首项的 `next` 逐个参数传回 CLI，第三条导出模型与布局。

```sh
forge search 松树 林地
forge show forge/field@1 --example --with vegetation:pine@1 > grove.json
forge build grove.json grove
```

在这个项目中会用同一份松树预设排出 41 棵，地块为 24 × 24 米。只要点位可改用 `forge layout grove.json grove-poses`。换工作目录后，预设、别名和画风卡跟随项目。仅在项目没有 `render/` 时，CLI 才借用工具自带的渲染卡，见[出图](look.md#出图和复用机位)。

搜“咖啡馆 草稿”优先取整份场景。搜“改色”先按名称定位要改的部位，搜“批量改色”取修改示例，带物件名的“松树 换色”优先找适用的外观配方。只想试画面用色则搜“配色”。

| 手里已有 | 试着搜 | 下一步 |
| --- | --- | --- |
| 先定构图 | `forge search 旅行箱 占位` | [同一份稿看白盒、换件和手改](quick.md#先占位再换成选好的物件) |
| 物件名和做法 | `forge search 蓝砖 砌墙` | `forge show forge/wall@1.0.0 --example --with paving:blue@1 --size 2.4 1.2` |
| 一盏灯的确定版本 | `forge search 沿路 --with harbor:boulevard@1` | 取示例后改 `spaces[].points` |
| 只想找能变形的树 | `forge search 树 种子` | 查 `forge/tree@1.1.0`，这个版本改变树冠起伏 |
| 同一排布逐株长不同的枝条 | `forge search 树枝规则` | [用一份规则生成分枝近景](branches.md)，原包保留 |
| 分区想法 | `forge search 大地图 分区` | 将 `land --example` 存为 PLAN，用 `land PLAN --preflight` 验证 |
| 一片松林想换季 | `forge search 给树林换个颜色` | 按 `next` 查卡，确认适用的源版本，再从自己的原稿派生[新副本](style.md) |

用 `--with @灯.json` 可以直接排整份 [parts 草稿](quick.md#把自己的物件加进现有场景)。只取一个定义用 `--asset`，完整场景选几件组合见[成组用法](reuse.md#把自己的物件加进现有场景)。

已有外部模型时，`--with @FILE` 也可读取一个 JSON 对象。比如从[外部植被](../examples/vegetation-external.json)的 `assets` 中取出松树那一项，保留 `id`。只交占地和锚点就能取布局。

```json
{"id":"unit","external":"game/pine","version":"1","radius":0.52,"anchor":[0,0,0]}
```

把对象保存到 `pine.json`，在同一目录执行。

```sh
forge search 森林 --with @pine.json
forge show forge/field@1 --example --with @pine.json > external.json
forge layout external.json positions
```

### 怎样读命中

- 每页最多三组，按 `nextOffset` 追加 `--offset N`。同一个代码项的版本和同源的原样引用可折在 `also`，`otherCount` 若存在表示该组其他命中的总数。带参数的引用保留为单独的 `variantOf`。同名独立素材分开显示。明确指定的版本必须匹配。
- 项目预设沿用自身与引用链上的名称、用途和标签。底层生成器的标签只进入完整检索。新素材把易用的短名写在 [about.tags](discovery.md)，即可参与组合和短语匹配。
- 搜单词、带空格的两个词，或已知词能完整拆开的短句。可以试 `用蓝砖砌墙`。只有明确的排布动作和物件才会组合，存在多种物件时 `otherAssets` 给出复查命令。用 `--with` 指定确切资产。长句含未知词时，`trySeparately` 仅提供可单搜的线索。`full` 可回到原文字面检索。
- 检索读目录元数据，`show RULE --example --with ...` 才校验资产、占地和实际布局。默认空间放不下时，矩形按单件占地与默认数量再估算一次。显式 `--size` 不会自动放大。墙用宽和高，其他矩形用宽和深，单位为米。路径改折线。与规则不兼容时会报错，例如松树缺少砌墙要求的堆叠尺寸。出稿后检查 `warnings`。外部网格留给宿主加载。
- SDK 使用 `project.discover_short(query, book, terms=@project.creator_terms(), tools=@project.creator_tools(), section="工具")` 和 `project.example_with(rule, asset, book, size=(2.4, 1.2))`。后者接受 ID、单件对象或 `parts` 草稿，尺寸可省。草稿排布仍返回短稿，需完整配方可用 `project.sketch(短稿, book)`。SDK 由调用方显式传入场景、画风和渲染的 JSON 数组 `profiles`。省略 section 则自动判断。要显示主题可传 `topics=@project.creator_topics()`，随机浏览可传整数 `sample` 复现同一组。项目可传自己的 `SearchTerms`，内含同义词、排布动作、代码物件名与连接词。示例见[检索测试](../tests/short_search_test.mbt)和[组合测试](../tests/example_with_test.mbt)。原检索与默认示例独立保留。

## 查看旧版完整目录

```sh
forge search --full 草
forge search --full 草 --offset 5
forge search --full 海蓝坐垫
forge shelf sea-seat@1
forge search --full 沿路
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

旧版完整目录搜“曲面”“画风”“远景”能找到[三项组合用法](creator-upgrades.md)。technique 的 next 分别取配方、风格卡或精度策略。遇到 style 和 detail 条目先按 next 检查定义、所需版本和下一步，用法与生成器的 `show` 有别。检索同时扫描当前项目的 `styles/` 和 `policies/`，文件名使用 `名称@版本.json`，可单独带走。无效卡片见 `invalidCards` 的总数和前 3 个路径。SDK 可通过 `discover(cards~)` 传入这些元数据。

## 复跑

用 `python3 scripts/entry_test.py` 检查短检索、实际导出、外部点位和换色重放。用 `python3 scripts/search_test.py` 检查完整检索。以下为基线 e72cf8b 与完整检索在相同登记文件上的首包字节数，含行末换行。旧 list 无分页，列全量。规则和生成器的登记标签本轮增加了沿路、草地等别名。

| 词 | 旧 list | 旧 shelf | search --full | 首屏 |
| --- | ---: | ---: | ---: | --- |
| 草 | 5783 | 1184 | 940 | 生成器、散布规则及三个预设 |
| 海蓝坐垫 | 0 | 425 | 257 | sea-seat@1 |
| 沿路 | 0 | 86 | 257 | studio/along@1 |
| 成团 | 679 | 86 | 527 | 成团规则与使用它的部件 |
| 草地 | 0 | 86 | 942 | 草与散布 |
| 散布 | 456 | 86 | 467 | 成团和区域散布规则 |

旧 list 搜草的前五项全是白盒草稿。新首屏 0 项草稿，全量保留 6 条精确命中和 22 条带“草稿”的子串命中。脚本还会逐条检查当前代码登记表的完整示例，并用临时项目验证新标签、同名、过期索引和重复登记。
