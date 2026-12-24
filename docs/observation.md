# 从玩家视角定位遮挡，改一件再看

[观察器](../scripts/observe.py)直接读取 [Forge pack](pack.md)。原作、别人的项目或自写生成器用同一接口。单机离线，数值检查只需 NumPy，保存图片另需 Pillow。使用[预览环境](verification.md#独立读取与预览)，以下命令在仓库根执行。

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

打开 `$d/gate/view.png`。标准输出和 `report.json` 是同一份 JSON，`camera.json` 可带到下一轮。输出目录必须新建。没有目标名时先不加查询项，看画面与 largest 中可见像素最多的五件。用下面的命令追查招牌附近并复用原机位。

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

多个输入要求不同区键。观察键为 `区键/区内路径`，结果拆成 zone 和 id，普通配方 zone 为 null。两区的灯编号相同，中心拾取的是旋转 180° 的 b02 区灯柱。整灯的内部遮挡不扣分，单看灯柱会列出挡住它的套环。复查时只需重建修改过的区，再同时传入原来的周边包。调用方负责选择影响视线的所有分区。

## 读数与边界

- 相机在世界空间，米制，默认上方向 +Y。垂直 fov 用度，范围 (0,180)，宽高必须给出，总像素不超过 2,097,152。near 默认 0.05 米。俯视或仰视请给不平行的 up，例如 `[0,0,-1]`。无远裁剪。与 OBJ 预览的正交相机分开使用。
- [栅格计算](../scripts/perspective.py)按本地缩放、四元数旋转、平移、祖先和分区变换还原三角形。在近面裁剪后透视投影，用像素中心采样、倒深度比较。图像和命中共享同一深度结果。双面、不透明、固定光照，无抗锯齿、阴影、材质特效或引擎后处理。
- projectedPixels 是目标子树单独在**当前画内**覆盖的像素中心并集，重叠只计一次。projectedBox 是这些样本的外接矩形。visiblePixels 是这些位置全场最前方仍属于它的数量。visibleRatio 为两者之比，分母为零时是 null。不能据此推断出画面积。比较时同时查看分辨率、绝对像素数和相机，避免把只露一角误当全部入镜。
- occluders 仅统计这些位置最前面的外部实例，按像素数列前五。共面或同深样本按稳定键顺序取一个实例，倒深度保留约 40 位有效二进制精度。tiedPixels 标出前沿有不同实例同深的像素数，目标项只统计该投影内的歧义。拾取的 tied 为真时应换机位或查重叠。
- visible、partial、occluded 分别表示采样范围内全可见、部分被挡、全部被挡。outside 表示近裁剪后还有几何但在屏幕外，clipped 表示全部在近面之前或相机背后。unsampled 表示投影触及画面却没覆盖有效采样点，可提高分辨率复查。empty 表示没有可绘制几何。
- **先看 complete**。有外部替代或原型文件缺失时为 false，missingCount 给总数，missing 只列前五。该子树或上级替代未解析时 status 为 unknown，比例为空。其他目标、拾取和图像也仅针对已加载的几何，即使显示 visible 仍可能有未知遮挡。未传入的区无法自动发现。损坏的原型、非法相机、重复区、找不到的目标或越界查询会失败。
- 自写 Python 策略可用 `from scripts.observe import observe`，调用 `report, rgb = observe([pack], camera, watch=[key], image=False)`。此时 rgb 为 None，无需写文件。每次调用读取选中的包，每个查询目标额外保留一张布尔掩码，建议先小图少量目标定位，再在关键机位复查。
