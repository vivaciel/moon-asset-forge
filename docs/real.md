# 给已有模型试写实材质

在完整源码版中，用已有的 `pack` 生成可离线打开的三维稿。在项目根运行，需要 Python 3、[Three.js r174 归档](look.md#打开交互稿) 和支持 WebGL 2 的浏览器。归档默认放在 `out/review/three-0.174.0.tgz`，也可用 `--three` 指定。请使用新输出目录。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
"$forge" search 画风 写实
"$forge" pack examples/weave.json out/试材质 --art real@1
```

打开 `out/试材质/preview.html`，点一块砖，或点「调材质」从列表找。选「default · 整槽」，看清会影响的件数，在「表面」选剥落旧漆，先把斑点拉到零，再调到一半。试水泥和雨后水泥，切到黄昏看反光。「看原稿」和「恢复选择」保持机位。按 H 隐藏操作栏。

## 先找漏掉的表面

在「调材质」中展开「检查材质」。例如一排窗框和水泥墙共用一个槽，选「窗框」检查组，试镀锌钢。检查只按名字提示仍用默认表面或可能混用的部件，点组名不会改稿。保留有意简化的项目即可。

- **仅此件** 用于一个可绘制部件。即便复用同一模型，其他副本也会保留原样。
- **同名** 只包含同分区、同材质槽、末级名称去掉编号后相同的部件。`face` 和 `rim` 带上父件名分组。检查组只列还没单独指定表面的部分，同名组则会覆盖已有的单件选择。动手前先看件数。
- **整槽** 影响所有共用这个槽名的部件，包含同页其他分区。单件或组的选择优先级更高。想去掉局部例外，在局部范围选「随整槽」。单件和组只换表面，颜色、新旧和斑点仍跟原槽。要独立做旧，给它[单独的材质槽](pack.md)。
- 检查跳过植被、地形、岩石、灯罩、发光窗和显式指定的特殊表面。单独叠加 `--render` 时先将光影选择切回默认再试材质。

编辑器将例外写到 `views.json` 的 `finishPaths`，键取 pack 中可绘制实例的完整 ID，分区包要加上 `区键/`。例如下面只给第一块砖换喷漆金属，其余用水泥。`base` 表示强制使用基础材质。路径精确匹配，重命名后需要更新。给同一批副本选多种表面会增加绘制次数。

```json
{"finishes":{"default":"concrete"},"finishPaths":{"path/r0c0/a":"paintedMetal"},"weathering":{"age":0.45,"spots":0.12}}
```

AI 可直接从原始 pack 读取同一份检查结果。已有机位设置时，把 `views.finishes` 同时传给两个函数的第二个参数，`views.finishPaths` 传给 `reviewFinishes` 的第三个参数。

```sh
node --input-type=module - out/试材质/pack.json <<'JS'
import {readFileSync} from 'node:fs';
import {forgeSurfaces} from './scripts/inspector/pbr.mjs';
import {finishGroups,reviewFinishes} from './scripts/inspector/finish_options.mjs';
const pack=JSON.parse(readFileSync(process.argv[2],'utf8'));
const groups=finishGroups([pack],{},forgeSurfaces);
for(const {name,current,suggested,paths} of reviewFinishes(groups))
  console.log(name, paths.length,current,suggested??'待看',paths[0]);
JS
```

## 给一个槽调，也可以一次调整场

- **做旧程度** 从全新到陈旧。漆面会褪色，镀锌钢的高光逐渐散开，织物和橡胶也有各自的磨损表现。
- **斑点多少** 控制局部痕迹。旧漆上是露底，钢材上是锈斑，玻璃上是水迹。可以做褪色但不掉漆的表面，也能让较新的漆面局部破损。百分数是效果强度，50% 不代表覆盖一半面积。
- 在「范围」里选「整场默认」可一起调十二种写实材质。单独调过的数值会保留，未调整的另一项仍跟着整场变。「跟随整场」取消本槽的独立设置。「撤销」按编辑顺序退回，最多 30 步，一次拖动算一步。
- 「保存时段与材质」下载 `views.json`。在另一份写实交互稿中点「读入材质」选该文件，合并同名的普通表面绑定和路径匹配的部件例外，跳过未匹配的路径。如果文件带了做旧参数或楼间差异，会替换对应设置。保留当前机位、时段和灯具。不同项目命名不同时，先在目标稿选好表面，或把文件中的材质名换成目标槽名。要连机位一起重用，走下面的 `--views`。

**AI 起稿。** `"$forge" search 调材质`，再用 `"$forge" guide --short art/real@1.json` 取 `viewsExample`。下面这份文件给双砖用旧漆。也可以把编辑器保存的 `views.json` 直接传给下一版或[导出 GLB](glb.md)。预设机位会保留，临时拖动视角不会改写它们。

```json
{"lighting":"dusk","finishes":{"default":"chippedPaint"},"weathering":{"age":0.65,"spots":0.18}}
```

```sh
"$forge" pack out/试材质/pack.json out/复看 --art real@1 --views out/views.json
node scripts/glb/export.mjs out/试材质/pack.json --views out/views.json -o out/双砖.glb
```

例如一套[旅行箱绑定](../worlds/lacquer.json)可以让两只箱子少量掉漆、扣件更旧，其他部分统一按整场处理。

```json
{
  "finishes": {"paint":"chippedPaint", "gold":"steel", "hide":"fabric", "jade":"glass"},
  "weathering": {"age":0.45, "spots":0.25, "slots":{"paint":{"spots":0.12}, "gold":{"age":0.82}}}
}
```

`age` 和 `spots` 都在 0 到 1 之间。`"weathering":{}` 用默认值 0.4 和 0.35。`slots` 用 pack 的材质名，如 `paint`，同名槽可以跨区。只写本槽的差异即可。材质按实例 ID 从 16 组纹理偏移中取样，移动或重排不会改变已有物件的取样。大批重复件仍可能同纹。雨后水泥保持水坑位置，住宅和塔楼保持窗格对齐。每种表面与做旧参数的组合共用一套贴图。

**旧稿。** 省略 `weathering` 或使用数字时沿用初版。只改一个槽，编辑器会保留原来的数字，例如 `"weathering":{"legacy":0.54,"slots":{"paint":{"spots":0.3}}}`。未改的槽继续用原版。改整场后切换到新版，`legacy` 不能与整场 `age` 或 `spots` 同时填写。已生成的离线 HTML 需要用原 pack 重新生成一次才能显示新控件。

## 从一开始就知道用什么材料

建模以米为单位。材质槽名直接用下表的英文名，选自然写实或导出 GLB 时自动匹配。已有槽名可用 `finishes` 映射，填 `base` 可关闭匹配。原来的底色保留，用来决定油漆、布料等的颜色。默认槽不会猜材质。

| 英文名 | 适用位置 | 一次重复的宽度 |
| --- | --- | --- |
| `concrete` | 干水泥、墙面和台阶 | 4 米 |
| `wetConcrete` | 湿水泥、低处积水 | 4 米 |
| `chippedPaint` | 掉漆的屋檐、露底的护栏 | 64 厘米 |
| `steel` | 镀锌管、法兰 | 50 厘米 |
| `sheetMetal` | 拉丝薄板、机箱和风道 | 48 厘米 |
| `paintedMetal` | 喷漆金属外壳，漆下露铁 | 64 厘米 |
| `oxidizedSteel` | 有氧化层和锈斑的钢件 | 80 厘米 |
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
  "facadeVariation":0.65,
  "hazeDistance":1750
}
```

- 上例的 `weathering` 数字沿用旧版，仅影响水泥、旧漆和钢材。换成 `{"age":0.54,"spots":0.35}` 可启用整场新设置。局部收边参考模型包围盒，凹面和有旋转的子件需要近看确认。雨后水泥保留积水核心，实际反光也受周围物件和光源影响。
- `windowDensity` 控制开灯疏密。楼群在暗处也要有完整的暗楼层。可以在页面试几档再保存。
- 在住宅外墙或玻璃塔楼上调「楼间差异」会一起影响全场这两种外墙。对应的 `facadeVariation` 从 0 到 1，改变墙色、玻璃反光、窗帘和成组亮窗，远处减少细碎的明暗重复。省略或设 0 沿用旧稿。只影响实时预览，不写入 GLB。
- `hazeDistance` 是正数，单位米，适合窗口外有数百米甚至几公里远景的场景。数值增大，远处更清楚。主画面保留前 15 米，之后随视距逐渐混入空气色，在这个距离附近约混入一半。启用时写实稿还会细化天空、灯光晕染和 `water` 的远岸倒影。反射限画面内，遮挡或移出屏幕会缺失。较大场景用 [shadowFocus](skylight.md) 留住近处的影子。

## 编辑回归

在源码根用 `node scripts/inspector/finish_options_test.mjs` 核对配置、继承和非法输入，`node scripts/inspector/pbr_test.mjs` 核对贴图，`node scripts/glb/export_test.mjs` 核对导出。上面的双砖预览还可以用 `node scripts/inspector/real_probe.cjs out/试材质/preview.html` 检查十二种材质、三时段、撤销、导入导出和窄屏布局。`node scripts/inspector/part_probe.cjs` 检查[两件比较](inspection.md)、单件换材质、检查组和保存重开。`node scripts/inspector/facade_variation_test.cjs` 检查楼间差异、亮窗密度和绘制批次。浏览器探针需要本机的 playwright-core 和指向 Chrome 的 CHROME。

以下是 macOS 上的本地检查，使用 moon 0.1.20261218、Node.js 24.24、Chrome 159 和 Three.js r174。目标是改一个槽不用重建模型，重复件避免同一位置掉漆，保留原配方和水面核心。

- 旅行箱共 64 个可绘制实例。试调、撤销后重开，最初有 20 个包边像素不同。按原始材质顺序稳定绘制后，保存再用同机位重开逐像素一致。整槽调旧漆时锁扣、织带的设置独立，原包不变。
- 外部城市测试包有 3,938 个可绘制实例。默认机位 1520 × 855，原数字稿的白天、黄昏、入夜截图与改动前逐字节一致。整场启用可调材质后，三种时段的绘制次数与三角形数量分别保持原值。白天两对相邻漆面的红绿通道差值相关系数从 0.93、0.93 降到 0.22、0.04，只说明相同间距的纹理重复减弱。原稿与可调稿均保留积水反射区的贴图数值。
- 整场导入后撤销时，局部反射探针曾受当前镜头下的植被细节影响。新版整场探针改为采集原始植被，恢复后旅行箱和城市默认机位都与导入前逐像素一致。大面积林地的探针耗时、真机触控与游戏内光照未验。
- 同样的旧城市稿不填 `facadeVariation` 和 `finishPaths`，白天、黄昏、入夜三张主机位截图仍与改动前逐字节一致。另在两窗框和墙共用同一批实例的用例上，单独换面、只改剩下的检查组、撤销两次、保存重开均通过。单件有表面而原槽未指定表面时，原槽也能调做旧。
- 在外部城市副本验证[管道和风道](sweep.md#直管弯头和风道)时，第一轮风道与机箱之间留有空隙。调整落位后，两侧法兰、风道落地、风道接机箱、管墩落地五对网格按给定轴检查均为 0 米。调整了机箱尺寸和管线位置，原主机位 1520 × 855 下，管组挡住百叶口的像素从 4402 / 18534 降到 0 / 17100。这个比例用观察器计算整组，编辑器的两件比较只测点选的两个部件。设备和管线范围外 3880 条实例记录保持原样，表面例外另存于机位文件。
