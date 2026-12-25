# 从玩家视角定位遮挡，改一件再看

[观察器](../scripts/observe.py)直接读取 [Forge pack](pack.md)。原作、别人的项目或自写生成器用同一接口。单机离线，数值检查只需 NumPy，保存图片另需 Pillow。使用[预览环境](verification.md#独立读取与预览)，以下命令在仓库根执行。

**先读短结果**　两条脚本都可以加 `--brief`。省略 `-o` 时只打印数值摘要。加 `--no-image -o NEW` 可把完整报告留给脚本，自己先查异常。见[短报告](#短报告)。

## 快速查看

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
py=out/viewer/bin/python
mkdir -p out
d=$(mktemp -d out/sight.XXXXXX)
"$forge" pack examples/market.json "$d/base"
cat > "$d/gate.json" <<'JSON'
{"eye":[-4,1.6,5.8],"target":[0,2.05,-1.4],"fov":52,"width":640,"height":360,"near":0.05}
JSON
"$py" scripts/observe.py "$d/base/pack.json" --camera "$d/gate.json" \
  --source examples/market.json --watch middle/front/shopSign --pick 320 180 -o "$d/gate"
```

打开 `$d/gate/view.png`。不加 `--brief` 时标准输出和 `report.json` 是同一份 JSON，`camera.json` 可带到下一轮。输出目录必须新建。没有目标名时先不加查询项，看画面与 largest 中可见像素最多的五件。用下面的命令追查招牌附近并复用原机位。

```sh
"$py" scripts/observe.py "$d/base/pack.json" --camera "$d/gate/camera.json" \
  --source examples/market.json --region 287 169 61 21 --no-image
"$forge" find examples/market.json --id market/row/r0c1
"$forge" focus examples/market.json market/row/r0c1 "$d/work"
```

- `--pick X Y` 返回 picks 中的 hit，背景为 null。区域用 `--region X Y W H`，regions 列出最多五个命中及背景数。从左上角按整数像素起算，第一格为 0 0。
- `--watch ID` 查询该实例及父链经过它的全部后代。按真实 parent 取子树。规则路径前缀不一定有对应实例。三种查询都可重复。加 `--no-image` 可只输出数值，此时省略 -o 就不落盘。
- `--source` 由调用者给出生成该包的配方或世界清单。目标、遮挡项及拾取结果附带 find 和 focus 参数数组。用 `subprocess.run([forge, *hit["find"]], check=True)` 查询，用 `[forge, *hit["focus"], work]` 建工作集。pack 没有原文件身份保证，先确认来源、版本与输出一致。变更后用同样的样式重新导出完整包。不要拿 focus 的局部原点版单件代替原场景。

## 自动试稿并选用副本

```sh
"$py" scripts/observation_test.py --keep "$d/run"
cat "$d/run/selection.json"
"$py" scripts/observe.py "$d/run/final/pack.json" --camera "$d/gate/camera.json" \
  --watch middle/front/shopSign --pick 320 180 --no-image
```

打开 `$d/run/compare.png`。左右两幅由所选轮次的整场 OBJ 重建，逐三角形核对 pack 的世界坐标和颜色。实际参与判断的是 `before/` 和 `after/` 内 pack 透视图与 report.json。机位同上。

[示例策略 entrance](../scripts/observation_test.py) 读取目标的第一项 occluders，调用返回的 find 查到 `studio/stall@1` 和柜台例外，用 focus 取出摊位。它给 [focus-options](options.md) 三个净高，让通过约束的每一稿用 focus-apply 各自生成试验副本，重新 pack 并在原机位测量。只比较模型完整、招牌投影数不变、黄柜台没移动或变色的结果。按可见比例选优，同分时选三角形较少的一稿。该策略可直接替换，观察器没有内置摊位或地标逻辑。

| 棚下净高 | 招牌可见像素 / 投影像素 | 中心命中 |
| --- | --- | --- |
| 原件 1.16 m | 65 / 1,177，5.5% | 摊位 |
| 1.38 m | 713 / 1,177，60.6% | 招牌 |
| 1.64 m | 896 / 1,177，76.1% | 招牌 |
| 1.90 m | 需要总高 3.04 m，预留只有 2.8 m | 拒绝 |

选中的配方在 `$d/run/selected.json`。可继续 focus 它，或用 `batch/rounds/high` 作为下一轮 WORK，再次叠加参数。原稿与副本都是 41,796 个三角形。400 条其他实例记录逐字段不变。仍有 190 个招牌像素被摊位挡住，其余遮挡来自招牌上的装饰。这里只评估这个机位的几何覆盖，没有判定文字可读性或其他位置的游玩效果。

## 短报告

以下复用上面的 `observation_test.py --keep "$d/run"`。两个命令都只计算一次。标准输出是短 JSON，`details` 指向完整 `report.json`，需要逐像素证据图时去掉 `--no-image` 并换新目录。省略 `-o` 时不保存文件，`details` 提示怎样读完整输出。

```sh
"$py" scripts/observe.py "$d/run/base/pack.json" --camera "$d/run/camera.json" \
  --source examples/market.json --watch middle/front/shopSign --pick 320 180 \
  --brief --no-image -o "$d/single"
"$py" scripts/sightline.py --before "$d/run/base/pack.json" --after "$d/run/final/pack.json" \
  --watch middle/front/shopSign --views "$d/run/views.json" --brief --no-image -o "$d/route-short"
```

- 单帧保留 `complete`、同深像素、全部查询和原有的前五命中。用 `zone` 和 `id` 定位。完整报告另有 `find` 和 `focus` 调用参数。本例招牌可见 65 / 1,177，中心命中 `market/row/r0c1`。
- 路线先查 `regressed`、`uncertain` 和 `issues`。每个机位的 `pixels` 按 `columns` 顺序给出两稿各自的可见、投影像素。台阶为 `[271,330,0,330]`，`mainOccluder` 给出退步机位新稿的首要遮挡者。裁切、同深和投影变化等原因逐项保留。8 个机位以内逐个列出。
- **超过 8 个机位**先看 `total`、`counts` 和 `omitted`。统计覆盖全程，四个分类的名称数组及像素只列样本。每类取首个机位，额外保留首次漏载、覆盖未知和同深的机位，去重后至多 7 个。`reasonCounts` 统计每种原因，单个机位可有多个原因。要取全体退步机位，读 `details` 指向的完整报告中的 `regressed`。一次 128 机位实测中，最后两处分属未知和退步，首屏列出这两处及 1 处不变，省略 125 处，输出从 5,381 降至 342 个 token。
- `complete` 只检查包内网格是否齐全。分区还要查 `coverage`。路线各侧、各机位的覆盖信息完全相同时共用一份，否则看 `coverageByView[机位名].before` 和 `.after`。长路线覆盖不同时，另有两侧全程的 `coverageCounts`。没传世界清单时即使 `unchanged`，也要留意 `worldNotProvided`。
- **可见数相同仍可能退色。** 一次 8 机位实测，两稿招牌颜色不同，8 处都判为 `unchanged`。按 o200k_base 计，完整输出 5,625 个 token，短输出含详情路径 227 个。计量只用于对照，运行脚本不需要分词库。要保护精修，还需核对真实参数、材质或同机位画面。
- Python 可对现有完整结果调用 `scripts.observe.brief_observation(report)` 和 `scripts.sightline.brief_sightline(result)`，无需再读取包。用 `compare(..., output=目录, image=False)` 只存报告。

## 同时读两个分区

```sh
"$forge" world-pack worlds/avenue.json "$d/rt" b01
"$forge" world-pack worlds/avenue.json "$d/rt" b02
"$py" scripts/observe.py "$d/rt/pack-b01.json" "$d/rt/pack-b02.json" \
  --camera "$d/run/zone-camera.json" --source worlds/avenue.json \
  --watch b02/lights/mark1 --watch b02/lights/mark1/shaft --watch b01/lights/mark1 \
  --pick 160 90 --region 158 88 4 4 -o "$d/street"
"$forge" world-find worlds/avenue.json b02 --id lights/mark1/shaft
```

多个输入要求不同区键。观察键为 `区键/区内路径`，结果拆成 zone 和 id，普通配方 zone 为 null。两区的灯编号相同，中心拾取的是旋转 180° 的 b02 区灯柱。整灯的内部遮挡不扣分，单看灯柱会列出挡住它的套环。复查时只需重建修改过的区，再同时传入原来的周边包。要预检是否漏载遮挡物，请检查下面的 coverage。

## 判断是否漏载了可能挡住目标的区

给分区包传入源世界清单 `--world WORLD.json` 和 `--watch 区键/路径`。已有 `--source WORLD.json` 若指向本地世界文件，也会自动做同样的检查。使用原始 world.json，不能用导出的 index.json 或某一个区的索引。以下接着上面的 observation_test.py 输出。

```sh
c="$d/run/coverage"
"$py" scripts/observe.py "$c/rt/pack-far.json" --source "$c/world.json" \
  --watch far/item --camera "$c/camera.json" --no-image
"$forge" world-pack "$c/world.json" "$d/extra" near
"$py" scripts/observe.py "$c/rt/pack-far.json" "$d/extra/pack-near.json" \
  --world "$c/world.json" --watch far/item --camera "$c/camera.json" --no-image
"$py" scripts/sightline.py --before "$c/rt/pack-far.json" --after "$c/rt/pack-far.json" \
  --world "$c/world.json" --watch far/item --views "$c/views.json"
"$py" scripts/sightline.py --before "$c/rt/pack-far.json" "$c/rt/pack-near.json" \
  --after "$c/rt/pack-far.json" "$c/off/pack-near.json" --watch far/item \
  --before-world "$c/world.json" --after-world "$c/clear.json" --views "$c/views.json"
```

| 同一机位 gate | complete | coverage.status | 可见 / 投影 |
| --- | --- | --- | --- |
| 只加载远区 | true | missing，缺 near | 5,886 / 5,886 |
| 补齐近区 | true | covered，遮挡者 near/item | 0 / 5,886 |
| 近区墙移到旁边，仍只载近远两区 | true | covered | 5,886 / 5,886 |

- `complete` 只表示已加载包的网格资源齐全。对分区目标，还要检查 `coverage.status`。missing 表示可能影响视线的分区未载入。missingCount 统计数量，missingZones 按名称列前五区，load 是首个区的 Forge 参数数组，替换 NEW 为输出目录，按需要追加与原包一致的样式与草稿选项。补出的包需和原包一起传入，复跑直到不再缺区。covered 只说明清单中的候选区都已提供，仍须核对资源和目标的裁切、同深等信息。
- unknown 时看 reason。未提供清单、未指定目标、目标没有有效投影、包的区名或空间描述与清单不符时不能确认。比如缺少清单时为 worldNotProvided。普通配方没有 coverage 字段。此检查只针对被 watch 的目标，不能把它当成整张画面、拾取或其他实例的完整性证明。
- [范围算法](../scripts/zone_coverage.py)复用实际渲染的目标子树像素外框。从近裁剪面到目标子树最远顶点的相机深度，取外框像素中心形成的视锥，投到 XZ 平面与各分区矩形相交。多个目标取并集。即使只有投影边缘经过窄区，也会提示。相交不代表真的有遮挡。该算法忽略分区高度，外框空隙和目标远端可能使提示偏多。区边界按世界清单和约定的占地计算，不处理任意越界绘制或清单之外的物体。
- 只读分区描述，不打开未加载的模板。核对已载包的区键、配方相对名、宽深和实际变换。此验证无法判断清单是否漏写了区、同路径配方内容或种子是否更新。使用前须保证世界清单、包和样式来自同一稿。
- 路线比较用 `--world` 指定共用清单，改区后用 `--before-world` 和 `--after-world` 分别指定。传清单后，任一侧 missing 或 unknown 都归入 uncertain。上例双方都缺 near，gate 的 reasons 同时列出 before:missingZones 和 after:missingZones。机位 past 的近裁剪面已越过近区，所以仍可比较。Python 接口用 `observe(..., world=path)` 或 `compare(..., world=path)`，清单不同时用 `before_world`、`after_world` 两个路径参数。路线中每份清单仅解析一次。

## 读数与边界

- 相机在世界空间，米制，默认上方向 +Y。垂直 fov 用度，范围 (0,180)，宽高必须给出，总像素不超过 2,097,152。near 默认 0.05 米。俯视或仰视请给不平行的 up，例如 `[0,0,-1]`。无远裁剪。与 OBJ 预览的正交相机分开使用。
- [栅格计算](../scripts/perspective.py)按本地缩放、四元数旋转、平移、祖先和分区变换还原三角形。在近面裁剪后透视投影，用像素中心采样、倒深度比较。图像和命中共享同一深度结果。双面、不透明、固定光照，无抗锯齿、阴影、材质特效或引擎后处理。
- projectedPixels 是目标子树单独在**当前画内**覆盖的像素中心并集，重叠只计一次。projectedBox 是这些样本的外接矩形。visiblePixels 是这些位置全场最前方仍属于它的数量。visibleRatio 为两者之比，分母为零时是 null。不能据此推断出画面积。比较时同时查看分辨率、绝对像素数和相机，避免把只露一角误当全部入镜。
- occluders 仅统计这些位置最前面的外部实例，按像素数列前五。共面或同深样本按稳定键顺序取一个实例，倒深度保留约 40 位有效二进制精度。tiedPixels 标出前沿有不同实例同深的像素数，目标项只统计该投影内的歧义。拾取的 tied 为真时应换机位或查重叠。
- visible、partial、occluded 分别表示采样范围内全可见、部分被挡、全部被挡。outside 表示近裁剪后还有几何但在屏幕外，clipped 表示全部在近面之前或相机背后。unsampled 表示投影触及画面却没覆盖有效采样点，可提高分辨率复查。empty 表示没有可绘制几何。
- **先看 complete**。有外部替代或原型文件缺失时为 false，missingCount 给总数，missing 只列前五。该子树或上级替代未解析时 status 为 unknown，比例为空。其他目标、拾取和图像也仅针对已加载的几何，即使显示 visible 仍可能有未知遮挡。提供世界清单时，另查 coverage 了解分区范围。损坏的原型、非法相机、重复区、找不到的目标或越界查询会失败。
- 自写 Python 策略可用 `from scripts.observe import observe`，调用 `report, rgb = observe([pack], camera, watch=[key], image=False)`。此时 rgb 为 None，无需写文件。每次调用读取选中的包，每个查询目标额外保留一张布尔掩码，建议先小图少量目标定位，再在关键机位复查。

## 沿短路线复查，保留退步的机位

只看入口会选中高棚。把上台阶后的视线也列为要保护的关系，就会发现该稿挡住了原来能看见的招牌。以下接着上文的 `$d/run`，也可把两边替换成自己的整场包。机位由作者给出，按数组顺序逐一观察，不在两点之间插帧。

```sh
cat > "$d/views.json" <<'JSON'
{"views":[
  {"name":"入口","eye":[-4,1.6,5.8],"target":[0,2.05,-1.4],"fov":52,"width":320,"height":180},
  {"name":"台阶","eye":[-3.8,3,5.35],"target":[0,2.05,-1.4],"fov":52,"width":320,"height":180},
  {"name":"通道","eye":[0,1.6,4],"target":[0,2.05,-1.4],"fov":52,"width":320,"height":180}
]}
JSON
"$py" scripts/sightline.py --before "$d/run/base/pack.json" --after "$d/run/final/pack.json" \
  --watch middle/front/shopSign --views "$d/views.json" > "$d/route.json"
"$py" scripts/sightline.py --before "$d/run/base/pack.json" --after "$d/run/final/pack.json" \
  --watch middle/front/shopSign --views "$d/views.json" -o "$d/frames"
```

| 机位 | 原稿可见 / 投影 | 高棚可见 / 投影 | change |
| --- | --- | --- | --- |
| 入口 | 13 / 300 | 227 / 300 | improved |
| 台阶 | 271 / 330 | 0 / 330 | regressed |
| 通道 | 678 / 728 | 678 / 728 | unchanged |

[路线脚本](../scripts/sightline.py)默认只输出 JSON，数值模式无需 Pillow。机位名应非空且唯一。加 `-o` 后在新目录保存 report.json 和各机位的 PNG，image 字段相对该目录。台阶的 `002-before.png` 和 `002-after.png` 对应同一相机。两边都可以传多个 pack，分区目标仍写成 `区键/实例路径`。

1. 先读 improved、regressed、unchanged、uncertain 四个机位名数组。若要求沿途不退步，本例应保留原稿，继续试其他方案。脚本不合并机位评分，也不写回配方。
2. 细看 `views[i].before` 和 `after` 里的 visiblePixels、projectedPixels、visibleRatio 及 occluders。台阶处挡住全部 330 个样本的是 `market/row/r0c1`。本轮入口用 320 × 180，不能与上方 640 × 360 的记录直接比较像素数。
3. 每个机位先检查 reasons。带 before 或 after 的原因只涉及该侧。包括出画、未采样、模型缺失、单侧缺目标、同深歧义、近面裁切 nearClipped 和画幅裁切 screenClipped。目标子树中任一网格顶点被裁到近面前，或近裁剪后的顶点落在画外，都会保守地标记。两侧都找不到目标则命令失败。
4. 两边区键集合不同会标记 zonesChanged。目标子树的网格实例键、世界变换、顶点坐标或三角索引变化会标记 targetGeometryChanged。逐像素比较目标单独投影的掩码，不一致时标记 projectionChanged，即使总面积相同。任一原因都归入 uncertain，原始读数仍保留供检查。未传世界清单时保留原有的局部比较，无法判断双方是否漏传了同一分区。
5. 证据足够时只按可见像素数量增减分类。unchanged 只表示数量相等，不能保证可见部位相同。微小变化可能受采样影响，重要机位应提高分辨率复查。颜色、可读性、视角之间的连续移动及审美由调用者判断。

Python 可从 `scripts.observe` 导入 Scene 和 observe，从 `scripts.sightline` 导入 compare。使用 `base = Scene([pack])` 缓存已读取的包与父链变换，再调用 `observe(base, views[0], watch=[key], image=False)` 或 `compare(base, candidate, key, views)`。views 传数组，candidate 可为另一个 Scene 或路径列表。替换文件后需重新加载。每个机位都调用同一个观察器。上述两份市集包、三个机位的无图命令在本机一次用时 0.58 秒，最大常驻 60,129,280 字节。
