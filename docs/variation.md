# 同一批资产沿路等距、在空地成团

[科考样箱](../project/survey.mbt)把漆面箱和普通圆角箱放进一条装运线与一片堆场。两层各排一次槽，先放装运线，后排的样箱避开前一层。项目登记和 CLI 使用同一套 MoonBit 函数。只需要点位时，直接用规则的 `Entry::plan`，参见[不创建模型的调用](../tests/variation_test.mbt)。

## 从目录借用

在仓库根目录执行。第一份配方只用通用成团规则和两个矩形资产。第二份使用整个样箱组合。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
d=$(mktemp -d out/survey.XXXXXX)
"$forge" list 成团
"$forge" show forge/cluster@1 | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)["example"]))' > "$d/cluster.json"
"$forge" build "$d/cluster.json" "$d/clusters"
"$forge" show studio/survey@1 | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)["example"]))' > "$d/site.json"
"$forge" build "$d/site.json" "$d/base"
"$forge" find "$d/site.json" --id sample/field/p9
```

样箱配方种子 42。装运线按 2.5 米间距摆 8 件。堆场目标 14 件，警告 `filtered 4 of 14 slots` 表示避让后保留了 10 件。含子件共 179 个节点、19,200 个三角形。继续改一只箱子，再统一改堆场颜色。

```sh
"$forge" focus "$d/site.json" sample/field/p9 "$d/one"
printf '%s\n' '{".":{"color":[13,55,69]}}' > "$d/one/edit.json"
"$forge" focus-preview "$d/one" .
"$forge" focus-apply "$d/one"
"$forge" build "$d/one/result.json" "$d/edited"
python3 - "$d" <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
doc = json.loads((d/"one/result.json").read_text())
doc["assets"][0]["params"] = {"primary":[88,150,200],"accent":[88,150,200]}
(d/"paint.json").write_text(json.dumps(doc, indent=2))
PY
"$forge" build "$d/paint.json" "$d/paint"
"$forge" find "$d/paint.json" --id sample/field/p9
moon test --target native tests/variation_test.mbt
```

最后一次查询仍应显示这只箱子的独立色 `[13,55,69]`。堆场的 `minScale` 和 `maxScale` 相等可固定缩放。单测同时重排堆场，比较装运线全部 104 条记录，包含已有例外。保留堆场编辑却把 `count` 设为 0 时会报 `stale target sample/field/p9`。旧键仍存在时也要核实位置，改变团的范围可能移动同一候选。

## 在自己的函数里替换一层

- **布局**　城内用 `studio/along@1` 沿折线按弧长取样，参考[分区说明](world.md)。野外用 [forge/cluster@1](../library/cluster.mbt)，在矩形内取 `groups` 个中心，各候选依次轮流从对应中心半径 `spread` 内按面积取样。不同团可能相交。所有团共用同一份占地检查，旋转的矩形按底面外接圆预留。边界放不下或与其它占地圆间距小于 `gap` 的候选会跳过。至多尝试 `count × 12` 次，最多请求 1,000 件。旧 `forge/scatter@1.0.0` 保持原有语义。
- **选型**　[Call::mix](../mix.mbt) 检查每个基础候选都能放进 `reserve`，默认按权重选择，或传 `pick` 自己选。所有候选须与预留同一占地类型、同一锚点。矩形与圆形可分层避让。候选键来自规则，过滤后不会重编号。
- **变化**　可选 `vary(slot, source, seed)` 返回正的统一缩放倍数与参数补丁。用 `sample(seed, "scale")`、`sample(seed, "paint")` 各取一次，改变配色不会重抽尺度和选型。也可以按 `source` 返回各生成器自己的参数键，或直接写常数。实例编辑最后生效。最终占地按缩放后的尺寸重新检查，超过预留会带路径报错。几何不要超出生成器声明的范围。
- **分层**　可选 `keep(pose, reserve)` 在选型前接收父坐标系中的槽位和待放的预留。示例传入 `@library.avoid(row.items, gap=0.25)`，按先前部件编辑和缩放后实际声明的占地，留出 25 厘米。该函数只看传入的直立部件，忽略高度，要求同一父坐标系。没有占地的组合应传入已换算坐标的子件或自定义检查。过滤后不会补位。弯道自身交叠、跨区关系、地形与全局碰撞需要另行处理。避让逐对检查，未测大规模性能。
