# 用自己的算法提供位置

一条 `scene` 摆位或组合里的一个 `children` 可以直接填写 `slots`。把外部脚本算出来的键和姿态放在这个数组里，照常用 `asset` 或带 `reserve` 的 `mix` 选型。多层共享位置用 [follow](layers.md)，顶层单资产批次也可以用 [adopt](adopt.md) 引入精修版本。

## 画一次，整组转动

```sh
forge search 百叶窗 --out 窗.json
forge locate 窗.json --id 窗/右 --params '{"yaw":-60}' --out 开窗.json
forge locate 开窗.json --id 窗/右/上 --params '{"color":"#FFD895"}' --out 点色.json
```

`parts` 是共用的窗框与叶片。改原型影响所有窗，改 `repeat.slots` 的某个 `key` 只转那扇窗。`pivot` 和 `slots` 写在同一层，指定相对原型锚点的局部偏移。多件原型以实测底面中心为原点，本例的 `[-0.45,0,0]` 是左侧铰链。旋转和缩放后，铰链留在该槽的 `position`。不写 `pivot` 沿用原来的摆位。

`locate` 可改显式点位的 `position`、角度或等比 `scale`，四元数点位用 `rotation`。精修草稿后用 `reapply 开窗.json 新生成稿.json 合稿.json --base 窗.json`，按组名和键合并改过的字段。新稿已改同一角度或换过基准时会提示冲突。规则生成的点位先按下节展开。

## 从现成规则接手

`forge slots FILE BATCH > NEW.json` 接受短稿、普通配方或带 zones 的源计划，保留原稿格式。只有一条可接管的规则时可省略批次名。只把指定顶层规则展开成带键点位，合并空间和批次的变换，保留选型、预留、跟随、种子和编辑。其他规则仍可改参数。输入已有 slots 时直接改数组，跟随层要改主层。请另存，避免重定向截断原稿。MoonBit 对应 `project.materialize_slots(input, batch, book)`。见[从默认散布到只动一棵](regions.md)。

## 同一朵花摆两片

单组仍写一个 `repeat` 对象，省略名字时用 `group`。需要多片就把它改成数组，给每片一个固定的 `id`。已有单件编辑时保留原名。下面的两片共用轮廓，分别调花的数量、颜色和位置。

```json
{
  "parts": {
    "花瓣": {
      "outline": [[0,0.36],[0.12,0.51],[0.23,0.36],[0.15,0.25],[0.23,0.13],[0.12,0],[0,0.13],[-0.12,0],[-0.23,0.13],[-0.15,0.25],[-0.23,0.36],[-0.12,0.51]],
      "smooth": true, "depth": 0.06
    },
    "花心": {"size":[0.11,0.11,0.04],"at":"花瓣.front"}
  },
  "repeat": [
    {"id":"东","rule":"forge/ring@1.0.0","width":4,"depth":4,"params":{"count":6},"override":{"color":"#EF9A99"}},
    {"id":"西","rule":"forge/ring@1.0.0","width":4,"depth":4,"position":[-5,0,0],"params":{"count":11},"override":{"color":"#8975BC"}}
  ]
}
```

- **改全部**　直接改 `parts.花瓣.outline`。摆放之前的 `repeat.edits` 属于原型，数组里写一次即可，各组共用。不同原型可分开写。
- **改一片**　改对应的 `params` 调规则，`override` 给这一组传共同支持的参数。示例中的颜色也会传到花心。实例编辑仍优先。
- **挪一朵**　将上面保存为 `花.json`。用 `forge slots 花.json 东 > 手调.json` 把东片换成点位，只改某个 `key` 的 `position`，保留这个键。西片仍按规则生成。重定向务必选新文件。
- **单改一瓣**　`locate 手调.json --id 东/slot2/花瓣 --params '{"color":"#DC344C"}' --out 红花.json` 把例外写进顶层 `edits`。要把旧例外带回脚本重新生成的稿子，用 [reapply](review.md)。挂点改绑或种子改变时先核对冲突对象。

**多份原稿拼装**　`forge show @花.json @灯.json @树.json --out 花园.json` 按顺序沿用 [拼入场景](reuse.md#把自己的物件加进现有场景)的命名和种子规则。第一份给出场景种子，各份位置按原坐标叠放，重名自动加后缀。要另指定一份的位置可用原来的 `--into` 和 `--at`。同一份形状和原型编辑拼在一起时优先保留 `parts` 和各组 `repeat`。不同形状合为普通配方，保留来源顺序见回执的 `sources`。这是独立副本，修改某一份原稿后按原顺序重拼。项目 `ref` 继续由索引解析。

点位只接管指定批次，读入时仍解析整份布局。拼装按添加顺序重新核对已有实例。想快速反复看一组，可单独改看那份原稿。需要按区构建的大地图沿用[分区](regions.md)。

## 从现有命令接入脚本

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
d=$(mktemp -d)
"$forge" slots --example > "$d/sample.json"
"$forge" overview "$d/sample.json"
python3 - "$d" <<'PY'
import json, sys
from pathlib import Path
d = Path(sys.argv[1])
doc = json.loads((d / "sample.json").read_text())
doc["scene"][0]["slots"].append(
    {"key": "c17", "position": [12, 1.2, 7], "yaw": 40, "scale": 0.8})
(d / "more.json").write_text(json.dumps(doc))
PY
"$forge" layout "$d/more.json" "$d/layout"
"$forge" locate "$d/more.json" --batch ridge --limit 1
"$forge" find "$d/more.json" --id edge/c17
```

示例先生成两个位置，每个位置一棵树和一丛草，`ridge/b9` 单独调过树高。脚本再加一个位置，两个批次一起变成 6 个实例。`overview`、`layout` 和定位无需网格。顶层点位及其跟随层的 `find --id` 在 `trace.placement` 只带所选输入 `slot` 和总数 `slotCount`。用 `locate --id … --save …` 转入[单件精修](discovery.md)。

## 输入约定

- 每项必填 `key` 与 `position`。键在同一个数组内唯一，非空且至多 256 个 UTF-16 码元，不能含斜杠、空字符或等于 `.`、`..`。建议用简短的固定业务键，让完整实例路径也在编辑命令的长度限制内。
- 右手系、米制、+Y 向上、默认前向 −Z。`position` 是相对于该批摆位的锚点坐标 `[x,y,z]`，允许负数和任意地表高度，每轴绝对值不超过 1e12。变换次序为等比缩放、旋转、平移，再套上整批摆位与父级变换。跟随层的偏移使用槽内坐标。
- `yaw` 和 `pitch` 用度，均在 −360 到 360，默认 0。先绕 X 俯仰再绕 Y 转向。也可单独给单位四元数 `"rotation":[x,y,z,w]`，模长平方与 1 的差不超过 1e-8。`scale` 是正数，默认 1，范围 1e-8 到 1e8，兼顾分区坐标变换后的值。整批摆位自身仍使用原有的角度和缩放限制。
- 键与批次 ID 组成实例路径。配方种子、所在父级、批次 ID 与摆位 `seed` 不变时，数组换序、删去别的键、追加新键均保留原成员的随机分支。普通世界还混入区种子。导出顺序会随输入变化。换位置仍沿用同一个键时，原编辑也会沿用。删掉带编辑的键会报错。
- `slots` 是内联数组。不能同时写 `rule`、`follow`、`space`、`width`、`depth` 或 `params`。跟随层必须写成后续同级摆位。空数组产生警告，仍校验候选资产与例外。单批至多 20,000 个点，单场景所有层与子件合计仍受 20,000 实例限制。声明的预留、组合和分区边界继续生效。地表采样、点间距离及避让由输入方决定。
- 脚本负责把位置写进配方，不需要在 forge 中注册脚本或读取额外的点文件。修改脚本后要重新生成数组。`freeze` 保存已有点位和依赖，保留原始脚本以便重新计算。

## MoonBit

已有 `Array[@forge.Placement]` 就调用 `@recipe.slots_json(items)`，把返回的 JSON 数组填入摆位的 `slots` 字段，再调用 `@recipe.build`。若从登记算法的 `Entry.plan` 获得 `Plan`，传入其 `placements`。两者共用 `Plan.validate` 的键、变换与预算检查。需要随配方求值的算法仍可[注册自己的规则](authoring.md)。见[公共 SDK 回归](../tests/slots_test.mbt)。

```moonbit
let pose = @forge.transform(@forge.vec(3, 2, 5), yaw=47, pitch=19, scale=1.25)
let items : Array[@forge.Placement] = [{ key: "s17", pose, }]
let slots = @recipe.slots_json(items)
```

运行 `python3 scripts/slots_test.py` 验证不连续键、地表高度、跟随、混排、实际网格和单件精修。加 `--keep 新目录` 保留输入与导出。实测 24 个键的三批物件及一个独立摆位共 73 个节点。逆序后按 ID 逐条相同，删去两个键再加一个，67 个未动节点和对应网格仍相同。另用有精修子件的餐椅验证新增位置与冻结重放。
