# 莓铃湾的四次建造

[按住对照、进入小镇和记录意见](../../scripts/journey/README.md) · [八机位看灯塔](lesson.md) · [用风车叶轮和木桥另建雪山观测站](../transfer/README.md)

在仓库根目录运行，需要原生调试版 CLI 和 Python 3.9+ 标准库。重复运行会重写 `out/tide/s1` 至 `s4` 的同名文件，编辑时保留副本。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
python3 studies/tide/make.py
python3 studies/tide/check.py
```

[生成脚本](make.py) 逐步增加配方定义和摆位。每稿都有独立的 `recipe.json` 和材质绑定 `style.json`。脚本用真实的 `forge build` 和 `forge pack` 写出 `scene.obj`、`layout.json`、`pack.json` 与 `meshes/`。四稿及五组机位在 `out/tide/story.json`。全景看街区，进镇看塔灯，露台看咖啡馆，港湾看码头，俯视查布置。

| 稿 | 可以改哪里 | 节点 | 网格原型 | 三角形 |
| --- | --- | ---: | ---: | ---: |
| s1 | `coast` 的岛屿表同时驱动浅滩、岸线和草地 | 402 | 50 | 15,520 |
| s2 | `streets` 的街巷折线、台阶和栈桥铺板 | 528 | 87 | 26,060 |
| s3 | `landmarks` 的灯塔与风车、`village` 的店铺摆位、`gardens` 的花木 | 2,991 | 217 | 260,272 |
| s4 | `coffeehouse` 的沿海露台，`harbor` 的小帆船、街灯和行李，`generate` 的单树精修 | 3,533 | 342 | 328,492 |

## 进镇时看不见塔灯

用同一机位切换 s3 和 s4。相机在 `[17, 2.85, 2]`，朝向 `[-15, 5.7, -4]`，垂直视角 51°。黄色透镜是 `beacon/lens`。行道树和花坛复用 `allee` 与 `studio/along@1`，间距 3.2 米。第四稿的 `edits` 仅将 `avenue/mark1` 树高从 5.1 米减为 2.34 米，收冠比例从 0.21 提到 0.59，占地半径仍为 1.24 米。

[回归脚本](check.py) 对比相邻稿的实例和绑定网格。前两次只增加对象，第三次保留 2,991 个旧节点，仅这株树换参数和网格。另测把它的半径改成 0.55 米会被原槽位拒绝。它还会冻结第四稿，重建后逐字节比较布局和 OBJ。画面仍需从机位检查，距离、构图与遮挡会随镜头变化。

## 单独取出露台双人桌

`gable` 把项目的店面和楼窗装入不同斜顶，`coffeehouse` 则复用现成咖啡杯招牌、菜单、盆栽和两种桌椅。先查 `cafe/seaTable` 的 `trace.refs`，再沿左椅路径定位坐垫。下面取出 48 个节点，把左椅坐垫改成海蓝色，再写回完整副本。每次使用新的工作目录。

```sh
forge=_build/native/debug/build/cmd/forge/forge.exe
recipe=out/tide/s4/recipe.json
"$forge" list 商铺
"$forge" show cafe:window@1 --brief
"$forge" find "$recipe" --id avenue/mark1
"$forge" find "$recipe" --id cafe/seaTable
"$forge" find "$recipe" --id cafe/seaTable/left/seat
work=$(mktemp -d out/tide/seat.XXXXXX)
"$forge" focus "$recipe" cafe/seaTable "$work" &&
printf '%s\n' '{"left/seat":{"color":[91,162,188]}}' > "$work/edit.json" &&
"$forge" focus-preview "$work" left/seat &&
"$forge" focus-apply "$work" &&
"$forge" build "$work/result.json" "$work/full"
```

回归脚本核对其余 3,532 个节点原样保留。需要把桌椅用于别的项目配方时，可直接引用 `cafe:window@1` 和 `cafe:table@1`。整间店和街屋是这份配方内的组合，尚未登记为全局项目资产。

实测为 macOS、MoonBit CLI 0.1.20261218、Python 3.9.6。地形用重叠的车削体组合，建筑以外观为主。相交处可能在极近视角看出接缝。模型未做室内通行、导航或全场碰撞验证。OBJ 带顶点色，漫画描边和材质效果由宿主提供。
