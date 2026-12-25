# 一组位置上放多层资产

在同一个 `scene` 或组合的 `children` 中，先写生成位置的规则，再给其他层写 `follow`，值是这条规则的摆位 ID。以下配方只改一次 `spacing` 就能改变两层间距。把终点的 4 改成 6，两层都从 3 件变 4 件。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
work=$(mktemp -d)
cat > "$work/row.json" <<'JSON'
{
  "format":1, "seed":21,
  "assets":[
    {"id":"tree","source":"forge/tree@1.0.0"},
    {"id":"post","source":"studio/marker@1"}
  ],
  "spaces":[{"id":"road","points":[[0,0,0],[4,0,0]]}],
  "scene":[
    {"id":"trees","asset":"tree","rule":"studio/along@1","space":"road","params":{"spacing":2},"reserve":1},
    {"id":"signs","asset":"post","follow":"trees","position":[0.75,0,0],"yaw":90,"scale":0.8}
  ],
  "edits":[{"id":"signs/mark1","asset":"post","params":{"color":[225,165,40]}}]
}
JSON
"$forge" layout "$work/row.json" "$work"
"$forge" find "$work/row.json" --id signs/mark1
```

## 坐标、选型与边界

- 一次规则调用产生键与姿态。每个跟随层使用相同的键，各自形成如 `trees/mark1` 和 `signs/mark1` 的兄弟实例。层名决定独立的随机分支。精修用完整 ID 和实际资产名。路线缩短后，失效的编辑会阻止构建。改路线时保留键的含义由规则作者决定。
- 跟随层的 `position`、`yaw`、`pitch`、`scale` 在源槽的**局部坐标**中应用。先用空间和规则的变换定位每个槽，再合成跟随层变换。例中的局部 +X 随路径转向，偏移 0.75 米。源层整体缩放也会缩放偏移。省略全部变换即可对齐中心和朝向。
- 跟随层可用自己的 `asset`、`seed`、`override`，或像规则一样用 `mix` 加 `reserve`。每个跟随层直接引用前面同级的 `rule` 或 [slots](slots.md) 摆位，不支持跨组、前向、链式引用或同时再写 `space`、`rule`、`params`。要不同节距，保留两条独立规则。组合的 `params.rules` 只覆盖源规则。
- 源规则使用自己的 `reserve`，缺省取源资产占地。跟随层的占地或自有预留加上偏移和缩放必须能放进该槽，生成后复查跟随层及其后代。半径槽水平限界，高度开放。缺少高度的圆形占地不能倾斜或放入矩形槽。组合仍检查父级边界。组合内直立的无高度圆形跟随件只检查底盘和锚点高度，无法保证顶部在组合内。检查基于声明的占地，不检查同槽物件之间的碰撞或转弯处重叠。槽数为零时各层无实例，CLI 会给出警告。所有层和子件合计仍受 20,000 实例限制。

## MoonBit

公共 `@recipe.build` 接受同样的配方。写部件函数时，在同一个 `Call` 内把 `Binding.arrange` 或 `Call.mix` 的返回值交给 `Binding.follow`。跟随的是经过 `keep` 筛选的槽，含源 `frame`，不继承 `vary` 对特定模型的缩放或改色。可重复用同一个返回值，也可直接调用自写规则的 `Entry.plan`。见[SDK 调用和失败测试](../tests/layers_test.mbt)。

```moonbit
let second = binding.follow("second", base, offset~)
let third = binding.follow("third", base)
c.part(@forge.footprint(), children=base.items + second.items + third.items)
```

## 在莓铃湾复验

```sh
python3 studies/tide/make.py
python3 scripts/layers_test.py
```

第一步重建 `out/tide` 样例，已有第四稿可以直接跑第二步。[回归脚本](../scripts/layers_test.py)在临时副本中把 `planters` 的 `rule`、`space`、`params` 换成 `"follow":"avenue"`，不改两层名称。3,533 个节点的布局、OBJ 和带样式的 pack.json 与原稿逐字节一致。间距从 3.2 改为 2.9 米，旧稿漏改第二处时最远差 0.6 米，共用后差 0 米。延长到四组再转向，保留第二棵树的树高及第三个花坛边沿的局部改色。另测了有偏移的三层组合、无模型布局及错误输入。加 `--keep 新目录` 可查看共用前后对照的配方、导出和批次选择。跟随层有自己的批次 ID，如 `locate FILE --batch planters`。
