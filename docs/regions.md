# 同一份资产，在不同地方怎么摆

先给每个有独立美术要求的地方起一个稳定的摆位名。比如山坡、河岸和街道共用一份树资产，各自决定树冠颜色、基准高度和摆法。一个摆位可以跨多个加载区，一个加载区也可以同时包含不同摆位。最后再定加载区。

运行 `forge guide`，看 `placement` 的五个入口。以下命令在仓库根目录运行。

| 想控制到哪一步 | 用法 |
| --- | --- |
| 选块地，让工具散布 | `rule: "forge/field@1"`，给矩形范围即可，参数可全省 |
| 等距种在选中的格心 | `rule: "forge/mask@1"`，给 `params.grid`，用 255 和 0 标记种或留空 |
| 精确指定树池或用脚本自算 | 写 [slots](slots.md)，只提供允许的位置。任意高度、朝向、缩放可分别指定 |
| 只接管现有一批点位 | `forge slots FILE BATCH` 输出完整输入的副本，只有所选顶层规则改为点位 |
| 给以后多次使用 | [在项目登记 MoonBit 规则](authoring.md)，重新编译后与已有规则共用校验、查询和分区 |

若只想改一棵树的颜色或高度，保留分布规则，用 [单件精修](accept.md)。若要这片树一起改，在该条摆位的 `override` 中填写资产支持的参数，其他摆位继续引用原资产。改变占地时还要满足预留约束。

## 从默认值起步

以下是完整配方。编译后保存为 JSON 即可交给 `overview` 或 `build`。

```json
{
  "format": 1,
  "seed": 320,
  "assets": [{"id":"pine","source":"forge/tree@1.0.0"}],
  "scene": [{"id":"highland","asset":"pine","rule":"forge/field@1","width":24,"depth":24}]
}
```

`field` 也能放岩石、草、组合或有预留的混合资产。默认按占地估算行列，每格保留概率 0.75，随机偏航 ±180°，等比缩放 0.85–1.15。单格可能落空，概率不保证数量。要精确数量和位置就直接给点。

## 分开调风景，再接手一片

下面从内置的三批树开始。山坡和河岸都是 24 × 24 米，街道给三个树池。先导出原稿，只展开河岸，核对网格完全一致，再把河岸一棵抬高 0.45 米。其余地块的排布和引用继续生效。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
d=$(mktemp -d)
"$forge" search 野外
"$forge" show forge/field@1 --example > "$d/source.json"
"$forge" build "$d/source.json" "$d/before"
"$forge" slots "$d/source.json" riverside > "$d/editable.json"
"$forge" build "$d/editable.json" "$d/after"
cmp "$d/before/scene.obj" "$d/after/scene.obj"
python3 - "$d" <<'PY'
import json, sys
from pathlib import Path
d = Path(sys.argv[1])
doc = json.loads((d / "editable.json").read_text())
bank = next(row for row in doc["scene"] if row["id"] == "riverside")
tree = next(s for s in bank["slots"] if s["key"] == "r0c1")
tree["position"][1] += 0.45
doc["zones"] = {"width":48,"depth":32,"rows":2,"columns":4}
(d / "plan.json").write_text(json.dumps(doc))
PY
"$forge" world-plan "$d/plan.json" "$d/world"
"$forge" locate "$d/world/world.json" --id riverside/r0c1
"$forge" locate "$d/world/world.json" --batch avenue --near 12 28 0.1 --save "$d/pick.json"
```

最后一步只读 8 个加载区中的 1 个，选中 `avenue/library`。下一步按 [采用与重建](accept.md) 操作。保留原始规则文件和自写脚本，展开后的河岸点位已经包含空间变换，后续不会再跟着原矩形重新采样。MoonBit 可调用 `project.materialize_slots(input, "riverside", book)`，普通配方与全局计划共用这个接口。

## 改参数前先看哪些量要保持

- 用 `forge show forge/field@1` 查完整默认值。行列为 0 时按占地半径的 6 倍估算间距，向下取遮罩行列的整倍数，至少一整张遮罩。长方体按底面半对角线估算。单批最多 20,000 个候选格，过密时显式减少行列或拆开摆位。
- 遮罩行沿局部 +Z，列沿 +X。每格保留概率为 `density × 灰度 / 255`。山坡用 6 × 6 个候选格，遮罩中间一列为 0，给道路留出 8 米。城里没有树池的地方直接省略点位。
- 生成前校验格宽和格深至少为 `2 × (占地半径 × maxScale + jitter)`。自动偏移上限为半径的 1.5 倍，并受格内余量约束。显式设置过大就报错。普通配方只检查本批次。全局计划可选 [land](land.md)，让所有批次共用地表、道路与避让检查。
- 键以 `r行c列` 表示，从 0 开始。保留批次 ID、种子、范围、行列和偏移，调疏密只增删命中的键，大小与朝向独立采样。要在改最大缩放时也锁住位置，显式给足行列间距并固定 `jitter`。改网格分辨率可能使相同键移位，已有精修要回验。
- 自写算法只需把键和姿态交给 `slots`，可以直接替换整批，也可只动某些键。用固定业务键，不用筛选后的数组下标。输入点位仍检查重复键、有限值、预算、预留与分区边界。脚本自己决定点间距离和避让方式。多层共享同一批点用 [follow](layers.md)。

## 实测

`python3 scripts/field_test.py` 比较布局和实际 OBJ。示例中山坡 19 棵、河岸 17 棵、街道 3 棵。单改山坡颜色和缩放，另 20 棵所有字段相同。外部脚本整批改写河岸为 10 个弯道点位，另 22 棵不变。另一次先单改街道一棵，再展开河岸、调整山坡、从 8 区改成 4 区，按记录重建后街道精修仍在原树上。自动分区的切法和限制见[世界计划](world-plan.md)。

同一脚本还用四批、32,768 个候选格做规模测试。固定种子下共 24,648 棵树，分入 128 个加载区。取中间一条槽记录的坐标查找，只读 1 区，单区 OBJ 包含 193 棵树。这里验证离线排布、检索和按区导出，没有测游戏引擎帧率。
