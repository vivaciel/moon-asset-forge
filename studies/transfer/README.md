# 冬至岭 · 把海湾的零件带上雪山

这是一次从空场景开始的跨题材试用。没有导入小镇的地形、镜头、灯光或摆位。项目里已经登记了[莓铃湾选件](../../project/tide.json)，不需要先运行海湾的生成脚本。最先试用时目录里还没有风车，作者临时挂载了配方。正式示例只查项目目录。

## 独立建造

在仓库根目录运行，准备 Python 3.9+。可选的最后一行需要[本地 Three.js 归档](../../docs/game-review.md#本地复跑)。场景输出在 `out/transfer`，再次运行会更新同名文件。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
"$forge" list 风车
"$forge" list 木桥
"$forge" show tide:wheel@1 --brief
python3 studies/transfer/scene.py
python3 studies/transfer/check.py
python3 scripts/reuse.py out/transfer/recipe.json
python3 scripts/journey/build.py out/transfer/story.json --three out/review/three-0.174.0.tgz -o out/transfer/station.html
```

打开 `out/transfer/station.html`。从“过桥”看墙上的钟，再从“观星”看望远镜。模型以静态外观为主，未做机械联动、室内、碰撞、通行和真实天文测量。

| 找到的东西 | 新用途 | 需要重新做的部分 |
| --- | --- | --- |
| `tide:bridgeDeck@1` | 跨谷步桥 | 原来短桩贴近海面，搬上雪山后悬空。补横梁和两侧桁架 |
| `tide:wheel@1` | 测风塔叶轮 | 只取叶片组合，配新的立柱与轴 |
| `atlas:plate@1` | 穹顶转台、太阳仪底座、墙上钟面 | 三处各自决定大小、朝向和搭配 |
| `atlas:sun@1`、`atlas:body@1` | 太阳仪、穹顶星饰 | 新的摆位，星饰改颜色 |
| 旋转成型、环排、沿线布局 | 山体、观测厅、窗框和小路 | 作者写轮廓、尺寸、点位和取景。环排过密会被拒绝 |

[复测脚本](check.py)冻结配方、到空目录重建、比较 OBJ 和布局。再通过 `find` 的模板改变 `wind/tip1` 颜色，另外 669 条布局不变。检查层级时用父链，内部自动编号从当前命中结果取得。

## 让下一个作者也搜得到

按[海湾步骤](../tide/README.md)生成四稿后，可以另取一次选件作比较。下例写到新的文件，不会改登记项。

```sh
d=$(mktemp -d out/kit.XXXXXX)
"$forge" collect out/tide/s4/recipe.json savedBay wheel bridgeDeck windmill beaconTower coffee > "$d/parts.json"
python3 studies/transfer/check.py --with-town
```

`collect` 按原始配方局部名称带走组合及它们依赖的定义。项目引用保持活的，原来的实例摆位、单棵树例外和独立材质表不会跟着搬去。登记要明确选择命名空间，添加用途和标签，再放到 `project` 或[索引](../../docs/discovery.md)。默认没有扫描输出目录。发布了版本的选件应保留旧定义并显式更新版本。若要完全独立带走场景，使用 `freeze` 并保留实现和工具链。

[这次的测量口径与耗时](../../docs/creation-review.md)区分了旧资产、实例共享与实际投入。
