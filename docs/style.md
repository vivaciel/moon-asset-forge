# 风格卡同时改造型和材质

从项目根运行。先看已有风格的用途、默认参数和实现位置。输出目录用新名字，父目录须已存在。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
"$forge" style --list
"$forge" style soft-edge@1
"$forge" style examples/luggage.json soft-edge@1 out/edge --base worlds/lacquer.json
"$forge" style --explain out/edge/report.json pair/r0c1
"$forge" style --explain out/edge/report.json pair/r0c1/body
"$forge" build out/edge/result.json out/edge-model
"$forge" pack out/edge/result.json out/edge-pack out/edge/style.json
```

[圆角卡](../styles/soft-edge@1.json)用项目登记的 `studio/edge-scale@1` 缩放两只旅行箱的倒角。规则默认倍率为 0.5，卡内指定 0.35，实际从 45 毫米改到 15.75 毫米。右箱保留原精修的红漆，箱身采用 `enamel`，锁扣沿用[底表](../worlds/lacquer.json)的 `jade`。OBJ 反映几何和顶点色，粗糙度、金属度和材质底色保存在[实时包](pack.md)。只想换树冠颜色可用 `"$forge" style examples/vegetation.json autumn@1 out/leaves`。

### 看哪些参数保住了

单区输出摘要的 `changed` 和 `sampleChanged` 给出实际变化的实例数和前三个 ID。`protectedEdits` 和 `sampleProtected` 只数风格层尝试修改、被已有 `edits` 拦下的实例。多层碰到同一实例只计一次。另一字段仍可能变化，所以两份名单可以重叠。整支 `keep` 和底表材质另看 `report.json` 中的实例记录。报告的 `changed` 和 `protectedEdits` 保存完整 ID 列表。

要另试一种风格，运行 `forge guide --short 风格输出目录`。按 `restyle` 把 CARD 和 NEW 换成新卡和新目录，从保存的 `input.json` 及 `base.json` 重放。这样上次的批量改色不会变成这次的手改锁定。单独区目录缺少底表时 `restyle` 为 null，可回到风格输出的世界根目录操作。

## 改一层或自己生成 JSON

用 `"$forge" style --example > out/sample-card.json` 取最小卡，指定 `--example soft-edge@1` 可取项目版。改副本的 `layers`，把命令里的卡名换成文件路径。要被项目发现，把定义另存为 `styles/名称@版本.json`，文件名与 `id` 一致。升级另取版本。也可从外部程序生成同格式的 JSON 文件，直接用路径，不依赖索引。需要已有绑定时加 `--base` 指向原 pack 样式表。

下面这张卡只改西区的竖梃，保留第二扇整窗。输入由[两区回归](../scripts/style_test.py)生成。

```json
{
  "format": "forge-style@1",
  "id": "copper@1",
  "purpose": "窗框与铜漆",
  "materials": {"copper": {"baseColor": [1, 0.68, 0.37], "roughness": 0.31, "metallic": 0.74}},
  "layers": [
    {"zone": "west", "asset": "cafe:jamb@1", "params": {"bevel": 0.037}, "material": "copper"},
    {"zone": "west", "id": "windows/r0c1", "keep": true}
  ]
}
```

`format`、`id`、`purpose` 和 1 至 128 条 `layers` 必填。可附 `tags` 和最小输入文件名 `example`。每层按应用完 `refine` 和原精修后的真实对象筛选，多个条件须同时满足。`source` 对应 `find --id` 的实际算法版本，可用于任何一层。单个字符串只匹配指定版本。像 [秋色卡](../styles/autumn@1.json) 这样列出多个精确 ID 时，匹配其中任意一个即可。空列表和非字符串成员会被拒绝。

| 从低到高 | 选择方式 |
| --- | --- |
| 世界或普通配方 | 省略范围，可用 `source` 限一类算法 |
| 区 | `zone` 使用分区 ID |
| 资产或槽位 | `asset` 对应实际资产名，`slot` 对应部件材质槽 |
| 局部 | `under` 匹配完整路径段及其后代，可指定一个批次名 |
| 单件 | `id` 要求全输入唯一命中。两区同名时加 `zone`，敏感目标可加 `asset` 与 `source` 防错绑 |

- 同级中带区名的层优先。相同范围级别按数组顺序逐字段覆盖，后者优先。先执行 `rule` 和 `args`，再由同层显式 `params`、`material` 覆盖计算值。自定义规则能读取当前实例经前层处理的参数。最终统一重建，父件读取生效的子件参数和连接点。
- 共享定义、摆放 `override` 和 `childDefaults` 提供起始值。模板和区内原有的 `edits` 按字段优先。颜色例外只锁该字段，`keep:true` 则保护该件和全部后代，包括世界姿态、连接、局部几何和材质。其他改动间接移动受保护支时会拒绝。
- 绑定沿用 pack 的继承和优先级。风格在命中实例生成 `paths`，原底表具体路径上已有的 `material` 优先。给父件绑定后，后代自己的槽位等绑定仍可覆盖继承值。材质名须存在于卡或底表，也可用 `default`。卡不能重定义默认材质，已有同名不同定义需另取名。
- `report.json` 按 ID 记录最终参数、`paramsFrom` 和 `materialFrom`。`layers[i]` 指卡片原数组下标，`edits` 指已有单件字段。`input` 为原有效值，`generated` 为重建时派生的变化，可沿 `parent` 或 `mount` 追溯。任意作者函数内部的字段依赖无法自动推断。空组没有可绘制材质时为 null。`changed` 统计参数或绑定变化，`moved` 单列世界姿态变化，均不代表三角形数量。

## 分区应用、重放和检查

```sh
python3 scripts/style_test.py --keep out/style-final
"$forge" style out/style-final/world.json out/style-final/copper.json out/bays --base out/style-final/base.json
"$forge" style --explain out/bays/west/report.json windows/r0c0/upright0
"$forge" world-build out/bays/world.json out/bays-model west
"$forge" world-pack out/bays/world.json out/bays-pack west out/bays/west/style.json
"$forge" style out/bays/input.json out/bays/card.json out/bays-replay --base out/bays/base.json
```

普通输入得到 `result.json`、`style.json` 和 `report.json`。世界得到 `world.json`，每区目录各有三份相应文件。风格阶段读取整个输入世界，共享模板只读一次。区内种子、精修、替换已合入独立的普通配方，`seedScope:shared` 防止重复派生。单区可直接使用 `build` 和 `pack`，外层分区变换由 `world.json` 保存。

换另一版卡时从原稿或输出中的 `input.json` 重新生成，沿用 `base.json`。`input.json` 已展开项目引用，原稿仍保留活动引用。`result.json` 把风格写成普通 `edits`，再次作为输入时这些字段会按手工精修保护。保留 `card.json`、源配方和对应代码版本。`requires` 列出卡片使用的规则实现和默认值，区报告的 `sources` 列出现场部件来源。

实测两区各 183 个实例、11,916 个 OBJ 顶点。西区首窗 7 根竖梃的倒角从 9 毫米改至 37 毫米，材质由 `wood` 变为 `copper`，672 个顶点移动，最大位移约 39.60 毫米。蓝窗和东区不变。另从原稿应用[秋色卡](../styles/autumn@1.json)，每区仅一棵树的 18 个冠部顶点变色，位置、索引、红树和建筑保持原样。独立区包除 `zone` 外与世界分区包相同。以上按导出数据核对，未评价渲染观感。

## 失败保护和边界

- 配方和所有分区先验证再新建目录。一层没有命中、精修目标消失、同 ID 的资产或来源变化都会拒绝。当前要求前后实例身份集合一致，需要增删实例时先改源配方。挂件可随宿主更新姿态，已有挂点声明和单件精修须保留。
- 造型走正常布局，检查原槽位、`reserve`、父级范围和区界。另比较独立顶层件变换后的 XZ 轴对齐占地，原来分离而现在重叠时报两个 ID。曾复现两个宽 1 米、间隙 0.2 米的自由摆放件，首件增宽至 2 米后产生 0.3 米重叠。回归现已拒绝。贴边和原本已交叠的物件允许保留。
- 该检查依赖声明的占地，忽略高度分离，旋转物件可能保守报冲突。排除命名挂件，不对网格作碰撞求解。每区最多检查 400 万对候选。确认有意交叠时可在卡根写 `"allowOverlap":true`，仅跳过这项新增重叠检查，区界、预留与父级检查仍然生效。实际可见几何和外部资源仍须分别验证。

## 登记 MoonBit 算法

在 [project/style.mbt](../project/style.mbt) 的 `style_rules()` 登记 `StyleRule`，提供精确版本、实现位置、参数默认值和 `apply`，再重编译。回调取得区名、实例 ID、资产、算法、槽位、种子和当前参数，返回只含 `params` 或 `material` 的增量。默认值决定可用参数名，自定义规则负责参数取值范围，返回字段仍由原资产和 pack 校验。[可编译的扩展示例](../tests/style_test.mbt)覆盖自定义规则、同层显式值、保留字段、越界和未登记版本。

SDK 用 `@project.style_rules()` 或 `@recipe.StyleRules::new()`。普通配方调用 `rules.apply(card, expanded, book, base~)`，分区调用 `rules.apply_world(card, world, book, load, base~)`。宿主负责读取文件并展开项目引用。返回结果继续交给 `@recipe.build(result.recipe, book)` 和 `scene.pack(style=result.style)`。
