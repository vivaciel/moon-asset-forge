# 装配与近远景核验

交互稿中先点一个部件，选「与另一件比较」，再点另一个。看不到后面的部件时可以转动镜头。结果取第二次点击时的机位，列出世界坐标各轴上包围盒分开的距离，以及一件挡住另一件的屏幕面积比例。切换机位后要重新比较。

这里只取两件静态网格，暂时忽略其他遮挡物。细线、贴面或出画会影响深度采样。包围盒相交也可能是管子穿过一个空洞，实际接触用下面的装配检查。需要算整组和其他遮挡物时用[观察器](observation.md)。

下面的两项检查可独立调用，输入是实际 [pack](pack.md)。根目录下构建 `moon build --target native --debug`，下文的 Python 使用[观察器环境](observation.md)。装配只需 NumPy，近远景存图另需 Pillow。

## 灯罩是否离座

```sh
f=_build/native/debug/build/cmd/forge/forge.exe
d=$(mktemp -d)
"$f" pack examples/lamp-row.json "$d/lamp"
cat > "$d/checks.json" <<'JSON'
{"checks":[{"base":"row/r0c1/socket","part":"row/r0c1/glass",
            "axis":[0,1,0],"minGap":-0.015,"maxGap":0}]}
JSON
python3 scripts/assembly.py "$d/lamp/pack.json" --checks "$d/checks.json"
```

- `base` 和 `part` 各指**一个网格实例**，从底座朝待装件量。分区用 `区键/路径`，可一次传多个分区包。轴在 base 局部坐标下给出，默认 +Y。先变换到世界坐标并归一化。尺寸和允许值均为世界米。
- `gap` 是沿轴的最小有向间隙。正数有空隙，负数表示轴向重叠。允许区间两端默认 0，容差为 1e-8 米。例中允许最多嵌入 15 毫米。改为 `"minGap":0.018,"maxGap":0.022` 可要求预留 18 至 22 毫米。
- 进程成功后还要检查 `ok` 和 `complete`。前者要求每对均通过，后者表示没有未知项。`tooFar`、`tooClose` 给出越界方向。`witness` 列最小间隙处两个世界点和各自从零起的三角面序号，`contactFaces` 另列查到相交的面序号。
- [计算方法](../scripts/assembly.py)复用观察器的原型读取、父链与分区变换。先筛投影包围框，再逐对求真实三角面在横截平面上的共同区域。面上轴坐标是线性函数，在共同区域的顶点求差值极值。只计有正面积的共同投影。负值或接触还要求有一对真实面在共同区域相交或在容差内相接。
- 适用于从给定方向装配的相向表面。此值并非最短欧氏距离、接触面积或实体穿透深度。只查显式配对，不推断朝向、受力、密合或整机碰撞。反向、包裹、空洞和多个不相连的表面请先分件。没有共同投影、仅棱点相接、无面交证据、退化三角形、外部资源缺失、选到空父件会报 `unknown`。每对最多处理 1600 万个非侧立面组合，或 20 万个投影框候选，超出也报未知。

## 从单件到游玩距离

```sh
python3 scripts/inspection_test.py --keep "$d/cases"
python3 scripts/inspect_detail.py --before "$d/cases/20/pack.json" --after "$d/cases/48/pack.json" \
  --watch pair/r0c1/boss --distance 4 -o "$d/review"
python3 scripts/inspect_detail.py --before "$d/cases/20/pack.json" --after "$d/cases/matte/pack.json" \
  --watch pair/r0c1/boss --views "$d/review/views.json" --no-image -o "$d/finish"
```

`--watch` 使用定位得到的 ID，分区时带区键。自动取原稿最顶层祖先为整件，可用 `--whole` 改为更近的祖先。按原稿真实顶点取全貌、细节和指定距离三机位，两稿相机固定，保留同场遮挡物。`--distance` 是从整件中心到眼睛的米数，`--direction X Y Z` 是世界中目标朝眼睛的方向。默认 360 × 240，可传 `--width`、`--height`。有实际玩家机位时，用 `--views` 传[具名透视相机](observation.md)，替代自动构图。可用 `--world` 指定两边共用的世界清单检查漏载。

先看三角面数、目标外变化数 `outsideWatch`、`materialChanges`、各机位可见像素和警告。前后顺序固定。`changedPixels10` 统计**整幅**快速图中任一 RGB 通道相差至少 10 级的像素数。`--no-image` 仍计算差异，仅省略 PNG。详情在 `report.json`，含变化实例、材质定义和逐机位观察。`complete` 仅指已载入包的网格齐全。像素数不代表帧率、美观或材质一致。

快速图使用顶点颜色、底色与固定光照。即使像素完全相同，仍单独比较材质定义，`appearanceVerified` 始终为假。需要核对高光时加 `--three PATH/three-0.174.0.tgz` 使用本地归档生成已有 WebGL 检查器的 before.html 和 after.html。使用同一视口和 +Y 朝上，按 H 隐藏面板。宿主支持粗糙度和金属度，阴影与光照也会受场景范围影响。其他引擎上的表现仍需在目标环境核验。

Python 可调用 `scripts.assembly.assembly(packs, spec)`、`scripts.inspect_detail.inspect_detail(before, after, watch, output, distance=4)`。传入路径列表或缓存的 `Scene`，换稿后重新加载。

## 复测

上面的 `inspection_test.py` 读取真实三灯、旅行箱配方。原灯套环高 0.075 米时量到嵌入 15 毫米。高 0.04 米时悬空 20 毫米，0.06 米时对齐。其余 14 行未改。旋转缩放分区后间隙为 32 毫米，穿过套环空孔的探针不会误判接触。

只把扣面从 20 段换到 48 段，另外 65 行不变。扣面从 280 增至 672 个三角形，近景有 1129 个像素变化，4 米处为 0。仅改玉面粗糙度和金属度时三张快速图都没有差异，材质变化 1 件。另有本地 Three.js 归档、Node、Playwright 和 Chromium 时，给测试脚本追加 `--three PATH/three-0.174.0.tgz`，需要时用 `CHROME` 指定浏览器路径。测试会自动核对相机、视口和资源，输出 `finish/host.json`、同机位截图及 `host-diffs.json`。Chrome 159 本机一次实测全貌、细节、4 米处分别有 143、15127、34 个像素变化。
