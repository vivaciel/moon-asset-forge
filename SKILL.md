---
name: moon-asset-forge
description: 在 MoonAssetForge 中查找、编写和复用 MoonBit 部件与布局规则，精修实例，按分区导出布局、OBJ 和实时网格包。
---

## 从一个搜索词开始

进入仓库根目录，首次安装见 [README](README.md)。下面的 shell 变量只在当前终端有效。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
"$forge" list 双砖
"$forge" show weave:pair@1
"$forge" list 环形
"$forge" show forge/ring@1.0.0
```

目录读取当前工作目录的 project 和 examples 两个目录第一层的小写 .json 文件，另加显式登记的生成器和规则。用完整的「命名空间:名称@版本」区分同名资产。项目引用和新部件的 `show` 结果中，`example` 含 `format` 时可直接另存为配方。旧生成器或矩形规则返回的片段分别放进 `assets` 或 `scene`。

## 先试精修，再决定要不要写代码

```sh
mkdir -p out
"$forge" list 倒角
"$forge" show atelier:trunk@1
"$forge" show forge/rounded-box@1
"$forge" find examples/luggage.json /boss
"$forge" pack examples/luggage.json out/rt-case worlds/lacquer.json
```

[两个旅行箱](examples/luggage.json) 引用 [同一个预设](project/atelier.json)。改预设的 `bevel` 和 `segments` 可统一细化边缘。第二只箱子的红漆与锁扣颜色保存在 `edits`，锁扣的独立材质保存在 [样式表](worlds/lacquer.json) 的 `paths`。打开 `out/rt-case/pack.json` 检查实例使用的 `mesh` 和 `material`。下一步可看[新物体和新规则的写法](docs/authoring.md)。

## 在另一份配方引用已有路段

```sh
mkdir -p out
"$forge" show paths:panel@1
cat > out/my-walk.json <<'JSON'
{
  "format":1, "seed":42,
  "assets":[{"id":"slab","ref":"paths:panel@1"}],
  "scene":[{"id":"walk","asset":"slab","rule":"forge/pave@1.0.0","width":2.16,"depth":0.96}]
}
JSON
"$forge" find out/my-walk.json slab
"$forge" build out/my-walk.json out/walk-default
```

在根对象加 `"edits":[{"id":"walk/r0c1","asset":"slab","params":{"color":[195,104,55],"rules":{"floor":{"alternate":false}}}}]` 即可只改一段。组合的 rules 以直接子规则 ID 为键。要让所有引用一起变，改共享定义。只影响本配方的同名预设时，改 ref 旁的 params。

## 精修与交付

```sh
"$forge" find examples/orrery.json /planet
"$forge" show atlas:body@1
"$forge" check examples/orrery-edited.json
"$forge" freeze examples/orrery-edited.json > out/locked.json
"$forge" build out/locked.json out/clock
"$forge" layout examples/vegetation-external.json out/trees
```

用 `find` 返回的 `edit` 模板，保留 `id` 和 `asset`，填好 `params` 再加入根级 `edits`。已有同目标条目就修改它。查看 `show` 的 `instanceEdit`。默认批量槽位要求实例占地与锚点保持不变。若需要原地增宽，提前按 [三栋房屋](examples/houses.json) 的方式给规则指定 `reserve`。更换拓扑后复核目标。保留源配方、冻结快照和对应代码修订，分目录输出。

## 分区与实时宿主

```sh
"$forge" world worlds/avenue.json out/avenue
"$forge" world-find worlds/avenue.json b02 lights/mark1/shaft
"$forge" world-build worlds/avenue.json out/avenue b00
"$forge" world-pack worlds/avenue.json out/rt b00 worlds/style.json
```

看[分区与混排](docs/world.md)和[实时网格包](docs/pack.md)。`layout` 与 `world` 可跳过绘制。带外部模型的区域可以导出实时包，由宿主加载资源。完整 OBJ 需要每个可见模型都有本地几何。

需要从玩家视角检查造型时，用[本地检查页生成步骤](docs/game-review.md#本地复跑)加载实际 pack。可只重做需要检查的区。选择模型后复制精修模板，把局部路径放回对应区的 edits。共享造型改完要同时复核局部例外。

## 什么时候写代码

先查 [现有能力和示例](docs/workflow.md)。需要新的算法或结构联动时，按[作者指南](docs/authoring.md)在项目包新增普通 MoonBit 函数，用 [project/catalog.mbt](project/catalog.mbt) 登记，重新编译。CLI 和 SDK 都用 `@project.catalog()`。新代码跑 `moon test --target native` 和 `python3 scripts/acceptance.py`，核对原有场景与局部修改后的实际几何。
