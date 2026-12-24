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

`list` 查登记项，`locate` 仅从给定配方或指定分区实际生成的节点中检索。只解析布局，不生成网格。原有 find、world-find 及 show --brief 输出不变。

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

可选的 `--labels STORY` 读取 `{"labels":{"实例路径":"地点名称"}}`，用于世界时键写为 `区键/区内路径`。只使用存在的实例。`staleCount` 和最多五项 `staleLabels` 提示无对应实例的名称，包括排布规则名。与搜索词或范围名重合的过期标签会拦下唯一命中的保存。可核实实际路径后改用 `--id`。其他区或无区前缀的标签记入 `ignoredLabels`。工具无法验证仍存在的路径是否保持原来的业务含义。

项目可以在 [forge.labels.json](../forge.labels.json) 的 roles 下按组合完整登记 ID 给直接子件命名，例如 `{"roles":{"cafe:window@1":{"left":"左椅","right":"右椅"}}}`。这是项目提供的称呼，旋转相机不会改变它。实例标签优先，部件用途和别名可写入项目的 about 和 tags。不做自动翻译或方位推断。SDK 用 `project.locate(scene, raw, book, request)`，传原始配方及其展开后构建的布局。可选传入 `zone~`、`labels~` 和 `roles~` 两张映射表，示例见[SDK 测试](../tests/project_test.mbt)。运行 `python3 scripts/locate_test.py` 可复测。
