# 给已有模型试写实材质

在完整源码版中，用已有的 `pack` 生成可离线打开的三维稿。在项目根运行，需要 Python 3、[Three.js r174 归档](look.md#打开交互稿) 和支持 WebGL 2 的浏览器。归档默认放在 `out/review/three-0.174.0.tgz`，也可用 `--three` 指定。请使用新输出目录。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
"$forge" search 画风 写实
"$forge" pack examples/weave.json out/试材质 --art real@1
```

打开 `out/试材质/preview.html`，点一块砖。看清「整槽」会影响的件数，再试水泥和雨后水泥。切到黄昏，贴地看反光，切到入夜检查轮廓。「看原稿」和「恢复选择」保持机位。按 H 隐藏操作栏。

**只想换一件**时，先在[原来的绑定表](pack.md)里给它独立材质槽。整槽改动覆盖所有共用该名字的部件，包括同页其他分区。灯罩、发光窗和显式指定的特殊表面保留原有用途。单独叠加 `--render` 时先将光影选择切回默认再试材质。

**复用选择。** 点击「保存时段与材质」，把下载的 `views.json` 用在下一版的 `--views` 或[导出 GLB](glb.md)。保留输入文件中的预设机位，临时拖动视角不会改写它们。也可以自己给机位文件加两项。

```json
{"lighting":"dusk","finishes":{"default":"wetConcrete"}}
```

```sh
"$forge" pack out/试材质/pack.json out/复看 --art real@1 --views out/views.json
node scripts/glb/export.mjs out/试材质/pack.json --views out/views.json -o out/双砖.glb
```

## 从一开始就知道用什么材料

建模以米为单位。材质槽名直接用下表的英文名，选自然写实或导出 GLB 时自动匹配。已有槽名可用 `finishes` 映射，填 `base` 可关闭匹配。原来的底色保留，用来决定油漆、布料等的颜色。默认槽不会猜材质。

| 英文名 | 适用位置 | 一次重复的宽度 |
| --- | --- | --- |
| `concrete` | 干水泥、墙面和台阶 | 4 米 |
| `wetConcrete` | 湿水泥、低处积水 | 4 米 |
| `chippedPaint` | 掉漆的屋檐、露底的护栏 | 64 厘米 |
| `steel` | 镀锌管、通风设备 | 50 厘米 |
| `glass` | 不透明的反光幕墙 | 2 米 |
| `fabric` | 斜纹布和袖口 | 6.4 厘米 |
| `rubber` | 密封圈、手套护垫 | 16 厘米 |

这些纹理按模型局部坐标投射，实例缩放会改变纹理尺度。颜色、法线、遮蔽、粗糙度和金属度来自[同一个程序](../scripts/inspector/pbr.mjs)。掠射角和曲面可能露出拼缝。积水反射只追踪画面内可见的物体，视野外沿用环境反射。较大的城市可以用 [shadowFocus 和 reflectionProbe](skylight.md) 把精度留给近景，用 `windowLight` 和 `lamp` 区分窗户与灯罩。

交互稿支持三个独立时段。静帧 `build` 只看配色和形体。GLB 带模型和贴图，游戏内的环境、光照和动态效果由引擎布置。

## 一栋远楼只用一个体块

楼板、窗框和暗窗可以用两种材质画在外墙上。给一个底面居中、局部 Y 向上的方块指定材质即可。已有成排单独窗片时继续用 [windowLight](skylight.md)，避免在窗后再画一层窗。

| 材质槽名 | 一层高 | 一格宽 | 适用距离和外观 |
| --- | --- | --- | --- |
| `apartments` | 3 米 | 3 米 | 住宅，窗台、窗框、空调外机与墙面雨痕 |
| `curtainWall` | 3.6 米 | 1.8 米 | 写字楼，玻璃、竖框和各层遮光帘 |

例如 12 × 30 × 12 米的住宅可看到 10 层。每四层重复一次基础纹理。楼高优先取层高的整数倍，宽和深取偶数格，避免边界切到窗中间。水平屋顶不画窗。用局部尺寸建模后再摆放，实例缩放会连窗格一起缩放。靠近玩家的阳台、栏杆和凸出的窗框仍需要实际几何。

机位文件可选以下参数。只用需要的字段即可。

```json
{
  "lighting":"dusk",
  "finishes":{"街屋":"apartments","塔楼":"curtainWall","江面":"water"},
  "weathering":0.54,
  "windowDensity":0.16,
  "hazeDistance":1750
}
```

- `weathering` 从 0 到 1，默认 0。水泥加雨痕和底部积垢，旧漆加强边缘露底，钢材增加锈斑和划痕。局部收边参考模型包围盒，凹面和有旋转的子件需要近看确认。湿水泥用原有纹理。
- `windowDensity` 控制开灯疏密。楼群在暗处也要有完整的暗楼层。可以在页面试几档再保存。
- `hazeDistance` 是正数，单位米，适合窗口外有数百米甚至几公里远景的场景。数值增大，远处更清楚。主画面保留前 15 米，之后随视距逐渐混入空气色，在这个距离附近约混入一半。启用时写实稿还会细化天空、灯光晕染和 `water` 的远岸倒影。反射限画面内，遮挡或移出屏幕会缺失。较大场景用 [shadowFocus](skylight.md) 留住近处的影子。
