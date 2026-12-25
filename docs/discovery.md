# 从“商铺”找到能放进草稿的部件

在项目根目录运行。先选用途，再核对占地。下面只提取构建所需的示例，完整定义仍可通过 `show` 查看。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
"$forge" list 商铺
mkdir -p out/discovery
"$forge" show harbor:mint@1 --brief
"$forge" show harbor:mint@1 --example > out/discovery/store.json
"$forge" build out/discovery/store.json out/discovery/base
"$forge" list 招牌
"$forge" find out/discovery/store.json harbor:shopSign@1
```

三栋商铺的锚点都是 `[0,0,0]`，宽 4 米、深 3.4 米。单层的 `harbor:ochre@1` 声明高 4 米，两层的 `harbor:mint@1` 和高楼层的 `harbor:ivory@1` 都声明高 6.5 米。严格槽位也会核对高度。若要在这三种之间选择，可像[双岸街区](../worlds/harbor/shore.json)那样预留 `[4,6.5,3.4]`。

- `footprint` 来自示例根实例。矩形看 `size` 的宽、高、深，圆形看 `radius`。有圆柱高度时另给 `cylinderHeight`。锚点 `anchor` 按 XYZ 排列，单位都是米。这些值用于排布。模型实际外沿另看 `build` 的 `bounds`。
- 在新配方的 `assets` 里放 `{"id":"store","ref":"harbor:mint@1"}`，场景中用本地名 `store`。引入组合时会解析它用到的门面、窗、招牌等子件。原街区的道路和其他场景摆放不会跟进来。
- 示例的 `find` 命中 `sample/front/shopSign`。复制返回的 `edit`，只改 `params`，再放入根级 `edits` 数组。下面把这一块招牌改成红色。

```sh
python3 - <<'PY'
import json
from pathlib import Path
out = Path("out/discovery")
doc = json.loads((out / "store.json").read_bytes())
doc["edits"] = [{"id":"sample/front/shopSign","asset":"harbor:shopSign@1","params":{"color":[183,35,92]}}]
(out / "red.json").write_text(json.dumps(doc))
PY
"$forge" build out/discovery/red.json out/discovery/red
"$forge" freeze out/discovery/red.json > out/discovery/locked.json
"$forge" build out/discovery/locked.json out/discovery/replay
cmp out/discovery/red/layout.json out/discovery/replay/layout.json
cmp out/discovery/red/scene.obj out/discovery/replay/scene.obj
```

同版本定义原地修改后，带 `ref` 的配方会跟着变。交付时连同快照保存对应实现和工具链。外部模型只提供布局和资源键，仍需宿主加载。

## 登记自己的库

在运行 CLI 的工作目录添加可选的 [forge.index.json](../forge.index.json)。例如只额外登记一份配方时可写成下面这样。

```json
{"recipes":["worlds/harbor/shore.json"]}
```

1. `project/*.json` 和 `examples/*.json` 第一层照旧自动读取，再按数组顺序读取额外文件。无需把同一文件再放进默认目录。没有索引也能使用原来的项目。
2. 只列含 `assets` 的配方相对路径。使用正斜线和小写 `.json` 后缀。不能有空路径段、`.`、`..`、绝对路径、符号链接或重复路径。不扫描世界目录、输出目录或临近文件。不要列入世界清单、样式表和布局。
3. 配方里的 `namespace` 默认取文件名去掉后缀，`version` 默认字符串 `"1"`。按本地资产名在 `about` 写 `purpose` 和 `tags`。完整 ID 必须唯一。用 `list 商铺`、`list 店铺` 或 `list harbor:mint` 做文本检索，精确版本缺失时不会自动改选其他版本。
4. 全局 `list` 和项目 `show` 会报告失效的登记路径。解析带引用的配方时，允许未用到的登记文件缺失，以便单独生成一个区。引用无法解析时会同时报告引用位置和缺少的文件。所有存在的登记文件仍会读取，格式错误或重名会影响目录。只将确实要共享的配方列入索引。

独立复测运行 `python3 scripts/discovery.py`。脚本先用两栋店铺验证一块招牌的颜色变化，再从无索引的临时项目开始登记实验台面，检查版本、跨库别名、未选区缺失和错误路径。

## 从已有配方只带走一组定义

`forge collect FILE NAMESPACE ASSET [ASSET ...]` 读取原始配方或项目库，向标准输出写一份可登记的 JSON。用 `find FILE --id 实例路径` 查目标的 asset，或看 trace.placement 和 owner 找到本地组合。命令行填写 FILE 内 `assets[].id`，可以一次列多个。生成器内部的零件路径不能直接当成本地资产名。

下面从双砖示例取出组合和它用到的一种砖，放到独立的临时项目。命令在仓库根执行，不动当前项目的登记目录。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
mkdir -p out
d=$(mktemp -d out/collect-demo.XXXXXX)
"$forge" find examples/weave.json --id path/r0c0
"$forge" collect examples/weave.json saved pair > "$d/parts.json"
"$forge" collect examples/promenade.json savedPath slab > "$d/alias.json"
mkdir "$d/demo"
cp "$d/parts.json" "$d/demo/parts.json"
(
  cd "$d/demo"
  printf '%s\n' '{"recipes":["parts.json"]}' > forge.index.json
  "$forge" list 双砖
  "$forge" show saved:pair@1 --brief > detail.json
  python3 -c 'import json; print(json.dumps(json.load(open("detail.json"))["example"]))' > use.json
  "$forge" build use.json live
  "$forge" freeze use.json > ../locked.json
)
(
  cd "$d"
  "$forge" build locked.json replay
  cmp demo/live/layout.json replay/layout.json
  cmp demo/live/scene.obj replay/scene.obj
)
```

- `parts.json` 保留 pair 的说明和标签、子件相对摆放及 blue 的原始参数。子组合、内部空间、规则和 mix 的全部候选跟随定义，同一依赖只取一次，顺序与原文件一致。外层场景、空间、refine 和实例 edits 不带走。输出使用空 scene 和占位 seed 42，实际摆放与随机分支由新配方决定。
- `alias.json` 只保留 slab 对 `paths:panel@1` 的引用及参数，不带 walk/r0c1 的特例。要继续跟随项目库更新，保留原来的 ref 及依赖库。要在没有这些库的目录复建，用 `freeze` 固定使用方的配方。自写算法代码、外部模型和运行环境仍需另外提供。
- 目的命名空间由调用者指定，版本沿用原库的字符串 version，缺省为 `"1"`。若原组合没有中文说明，可在导出的 about 中补上用途和标签，如 `"wheel":{"purpose":"四叶风轮","tags":["风车"]}`。随后将审过的文件放入目标项目的 project 目录或通过索引登记。**先输出到未登记目录并确认退出成功**，直接重定向到已扫描目录会让 shell 提前创建或截断文件。
- collect 按现有登记规则读取目录，在临时索引里对每个选中的根执行 show 校验，不修改原库。缺少依赖、引用循环、非法参数或与已登记的完整 ID 重名会失败。使用新命名空间可避免重名。只验证所选定义的默认调用，原场景中其他摆放和实例修改需另行验证。
- SDK 入口为 `index.collect(raw, "saved", ["pair"], book)`，需要时再调用 Project.add。完整调用和失败样例见[项目测试](../tests/project_test.mbt)与[跨库试验](../scripts/discovery.py)。

## 先查现场

`list` 查登记项，`locate` 查普通配方或世界实际生成的节点。世界未指定分区时按清单顺序逐区检索，默认返回前 5 项和总数。跨区分页、定位和计划追溯见[接手速查](quick.md)。只解析布局，不生成网格。原有 find、world-find 及 show --brief 输出不变。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
"$forge" help
"$forge" locate examples/cafe.json 坐垫 --in 靠窗双人桌 --in 左椅
"$forge" locate examples/cafe.json --children tables/r1c0
"$forge" locate examples/cafe.json 杯 --under tables/r1c0 --limit 2
"$forge" locate worlds/district/world.json 招牌 --zone east0
"$forge" locate worlds/district/world.json --zone east0 --id shops/r0c1/front/shopSign
```

- 在 FILE 后写可选关键词。按名称、用途、标签、实例路径、资产名或算法 ID 做不分大小写的子串查询。每个 `--in` 用名称、用途或标签选择当前范围中的唯一实例，再查其后代。给 `--under ID` 时从该实例的后代开始。单独用 `--children ID` 限定直接子件。两种 ID 都取真实父链，规则生成的 ID 中间可能有多个斜线。精确查询用 `--id ID` 替代关键词。
- `zone` 和 `id` 一起确定分区实例，`position` 是世界坐标。`trail`、`scope` 和 `match` 给出搜索范围和命中原因。默认返回 5 项，按 `nextOffset` 传 `--offset N` 续查，同一输入可取齐全部 `total` 项。可用 `--limit 1..100` 改每页条数。分页之间请保持项目不变。
- `edited` 表示存在独立 edits 条目。唯一命中附 `params` 生效值、`edit` 实例覆盖、可选 `placement` 摆位覆盖和 `source`。例如东区 4 块招牌中只有一块有独立配色 [31,88,80]。还需查看源码、路径或替换范围时，用原有 `find FILE --id ID` 或 `world-find WORLD ZONE --id ID`。
- 仅 `status=unique` 可用 `--save PICK.json` 新建选择记录。无命中 none、多项 multiple、范围歧义 ambiguous、过期同名 stale、翻页越界 past-end 均不写。检查 `unresolved` 确认停在哪一级。失效的精确父件会报错。使用新路径，避免误读上次的选择。

可选的 `--labels STORY` 读取 `{"labels":{"实例路径":"地点名称","规则摆位路径":"批次名称"}}`。世界中键写为 `区键/区内路径`。其他区或无区前缀的标签记入 `ignoredLabels`。没有对应实例或当前未生成任何成员的标签列入 `staleCount`，最多展示五项 `staleLabels`。过期标签与搜索词或范围名重合时不会保存。工具无法验证仍存在的路径是否保持原来的业务含义。

项目可以在 [forge.labels.json](../forge.labels.json) 的 roles 下按组合完整登记 ID 给直接子件命名，例如 `{"roles":{"cafe:window@1":{"left":"左椅","right":"右椅"}}}`。这是项目提供的称呼，旋转相机不会改变它。实例标签优先，部件用途和别名可写入项目的 about 和 tags。不做自动翻译或方位推断。SDK 用 `project.locate(scene, raw, book, request)`，传原始配方及其展开后构建的布局。可选传入 `zone~`、`labels~` 和 `roles~` 两张映射表，示例见[SDK 测试](../tests/project_test.mbt)。运行 `python3 scripts/locate_test.py` 可复测。

### 按摆位名称查一批

手记 `{"labels":{"planters":"路口花坛","planters/mark1":"转角那盆"}}` 可同时命名一批与其中一件。配方执行布局规则时记下每个根的实际来源。查“路口花坛”会找到这条摆位直接生成的成员，根下的装饰不会继承批次名。回包 `batch` 是规则摆位路径，`batchName` 是批次名，`name` 保留更具体的单件名。需要在单件内继续查后代时用 `--under 实例ID`。

以下用现有莓铃湾第四稿。尚未生成时运行 `python3 studies/tide/make.py`，会更新 out/tide。先按上文构建原生 CLI。

```sh
d=$(mktemp -d out/batch.XXXXXX)
"$forge" locate out/tide/s4/recipe.json 路口花坛 --labels out/tide/story.json --limit 1 --save-set "$d/beds.json"
"$forge" locate out/tide/s4/recipe.json --check-set "$d/beds.json"
"$forge" locate out/tide/s4/recipe.json --batch planters
"$forge" locate out/tide/s4/recipe.json --id planters/mark1 --save "$d/one.json"
"$forge" locate worlds/district/world.json --zone east0 --batch lights/mark1/light
```

- 在 `e72cf8b` 搜“路口花坛”命中 0，按路径子串搜 planters 命中 252 个节点。现在按名返回 3 个根，默认一页共 687 字节（UTF-8，含换行）。`--limit 1` 仅缩短显示，[集合](sets.md)仍保存三个根。含后代的作用范围为 252 个节点。分区继续支持单选，`--save-set` 只用于独立配方。
- 名称查询也匹配其他字段。批次名与其他来源混中时返回 `ambiguous`，不会保存。用 `--batch` 精确过滤摆位，无需手记。组合内的规则路径包含实际父实例，例如 `lights/mark1/light`。SDK 的 `Project::locate` 传 `{"batch":"planters"}`。只有配方调用的规则记录来源，部件算法内部自行生成的子件继续按实例查。
- 旧手记格式照用。选择仍会重新校验。若升级后查询结果、命中依据或单件记录变化，请重新选择。运行 `python3 scripts/batch_test.py --tide out/tide` 可复测。省略 `--tide out/tide` 只测独立样例和分区。

## 四步改色

已知莓铃湾第四稿的配方、回顾标签、原包与样式，只想把看海的双人桌左椅坐垫改成蓝色。先在项目根执行上文的构建命令。需要重建示例输入时运行 `python3 studies/tide/make.py`，会更新 out/tide。以下在新目录操作。

```sh
forge=_build/native/debug/build/cmd/forge/forge.exe
d=$(mktemp -d out/blue.XXXXXX)
"$forge" locate out/tide/s4/recipe.json 坐垫 --labels out/tide/story.json --in 看海的双人桌 --in 左椅 --save "$d/pick.json"
"$forge" try-edit "$d/pick.json" '{"color":[24,105,166]}' "$d/work"
```

第一步由 AI 把名称拆成地点、子件和要找的物体。看 `trail` 核实地点和左右，命中餐椅坐垫。原色 [223,74,48] 来自摆位，`edit` 为空。查靠背把关键词换成“靠背”。第二步会重查原选区、匹配依据、有效值、已有例外和父链。选择过期时重新定位。参数非法时只需用原选择改小增量再试，失败不会采用候选。

`try-edit` 接收一个目标的参数对象。读取 `changes` 的 direct、fields 和 `omitted`，以及 `preview` 的 OBJ 和包路径。工作集包含 base 和 preview。若会带动其他物体，自动检查较小的可行父范围，只有原目标进入 edit.json。检查按[单件联动](focus.md#修改前检查联动)执行。周围布局已核对，实际网格只比较所属调用。查看 `unchecked`，需要遮挡证据时用[相机观察](observation.md)。要审查整场，可另运行 `focus-review WORK ROUND`，后续用 ROUND 代替 WORK；要换实现或继续编辑也可沿用原工作集。

只有决定采用时才继续。

```sh
"$forge" focus-apply "$d/work"
"$forge" check-edit "$d/work" out/tide/s4/pack.json out/tide/s4/style.json
```

- 第三步重放当前工作集生成副本，仍保留原件。选择记录只在试改时读取。后续编辑 edit.json 会改变待采用的稿，锁定已审查的版本请使用独立 ROUND。选择记录与工作集用于本地受信任项目，保留原项目目录、标签文件、版本和登记环境。
- 第四步以原包清单和同一份可选样式为依据，核对采用的副本与当下按原流程计算的结果一致。会在内存重建原包，对照原清单与每个实际原型文件，再打包候选，按稳定 ID 比较整份包的实例行、核对共用原型内容，拒绝超出检查范围的变化。选区外只读，不改原包。首次生成 WORK/verified，重复调用时核对已有文件，不覆盖。输出最多列六条变化，剩余数量见 `omitted`，全量清单见 `pack`。若改变了外部模型或材质绑定，需要宿主检查实际外观。
- 已知分区时 locate 传 `--zone KEY`，后续用该区的原包。若采用时手选副本名，核对时追加 `--copy COPY.json`。只检查指定区及预期的世界与派生模板变更，其他区未逐区重建。可运行 `python3 scripts/edit_test.py` 验证东区招牌改段数后保留原独立配色、另外 23 区布局字节相同，同时测试旧选择、错资产、越界、混区、旧稿和损坏网格。

### 同题操作成本

本地 macOS arm64、MoonBit 0.1.20261218、Python 3.9.6、jq 1.7.1。用 5097a4f 的旧 CLI 和当前 CLI 复演同一个左椅坐面任务，开始时都有已生成的第四稿、回顾标签、原包和样式。旧流程先取桌子标签，展开真实列表后识别 left/seat。熟练路径假设知道命令和 jq 写法，用三处过滤缩短输出。新入口使用项目给出的左右称呼和坐垫用途。操作分组表示每次需要读结果做下一步决定的安排，未计入一次性的帮助查询。

| 路径 | 操作命令 / 判断分组 | 重试 | 说明字节 | 操作返回字节 | 命令文本字节 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 旧宽查 | 10 / 6 | 0 | 2020 | 12669 | 781 |
| 旧熟练 | 10 / 6 | 0 | 0 | 2276 | 959 |
| 新入口 | 4 / 4 | 0 | 407 | 1796 | 338 |

计 UTF-8 字节，受路径长度影响。旧宽查读取单件指南片段，熟练路径免读，新入口读取 `forge help`。旧路径先采用、再打包核对，两组也可合并。每个带过滤的管道按一条操作计。脚本固定回放决策，不衡量陌生作者的用时、模型 token 或成功率。

三路最终配方、清单和 343 个网格逐字节相同，3,532 条实例行未变。坐面原型只改了顶点色。都写出两份 300 面局部 OBJ 和一个完整带样式的场景包。新入口另写选择记录，实测总写入多 6,249 字节。定位不绘制，试改和采用会重新验证并绘制局部。旧路径通过 jq 比较清单，新入口额外重建原包并核实两版实际网格，未在磁盘多生成整景模型。

可选[成本复演脚本](../scripts/edit_cost.py)需要 jq。准备上面的第四稿和当前原生 CLI 后，在有本地 Git 历史的项目根用新输出目录执行。省略 `--old` 可在同一 CLI 上对照兼容入口。各步命令、返回文本、文件和字节数分别在 steps.json 和 scores.json。

```sh
base=$(mktemp -d out/old.XXXXXX)
git archive 5097a4f | tar -x -C "$base"
(cd "$base" && moon build --target native --debug)
python3 scripts/edit_cost.py out/cost --old "$base/_build/native/debug/build/cmd/forge/forge.exe"
```
