# 实时宿主接口 v1

在仓库根目录执行，详见[分区流程](world.md)。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
"$forge" pack examples/lamp-row.json out/rt
"$forge" world-pack worlds/avenue.json out/rt b00
"$forge" world-pack worlds/avenue.json out/rt b00 worlds/style.json
"$forge" pack examples/luggage.json out/rt-case worlds/lacquer.json
```

普通配方输出 `out/rt/pack.json`，分区输出 `out/rt/pack-b00.json`。两种命令末尾均可加独立样式绑定表路径。清单可直接按 JSON 读取。

- 顶层继承 layout.json 的 format 1、assets、instances、米制右手 +Y 向上、前方 −Z、四元数 XYZW，新增 packVersion 1、zone、meshes、materials。普通配方 zone 为 null，分区 zone 有 id、position、rotation、scale、seed。场景根节点挂到分区变换下。跨区键用 zone.id 加斜线和实例 id。
- instances 每行原有 id、asset、parent、position、rotation、scale、seed、params 均保留。先按父子关系建变换树。mesh 为原型 ID 时绘制网格，material 为材质键。缺失 mesh 且有 external 和 version 时按宿主资源加载，模型先减去 resourceAnchor 数组再应用节点变换。二者都没有时只建空节点。用外部模型替换整组时仍保留后代路径，但后代不再提供 mesh 或 external。按节点字段绘制，不要从资产表重复实例化。
- meshes 为原型 ID 到相对清单目录的文件路径，如 `{"m123":"meshes/m123.json"}`。网格 JSON 的 positions、normals、colors 是平铺 XYZ 或 RGB 数组，每顶点各三个数，indices 是从零起算的三角形索引，外侧逆时针。原型已扣除自身锚点，宿主无需再次减 anchor。颜色为 0–1 sRGB，转线性后乘材质底色。不同区可共用同一个输出目录。
- materials 为键到对象，字段 baseColor 为 0–1 sRGB 三元组，roughness、metallic 为 0–1 数值。默认键 default，白色、0.8、0。键也可用于查找宿主自有材质。按网格和材质共同分批。

绑定表示意

```json
{
  "materials":{"clay":{"baseColor":[1,0.84,0.68],"roughness":0.65,"metallic":0}},
  "sources":{"forge/brick@1.0.0":{"material":"clay"}},
  "assets":{"pine":{"external":"forest/pine","version":"2","anchor":[0,0,0]}},
  "paths":{"lights/mark1/glass":{"material":"clay"}}
}
```

材质从父件继承，再按算法完整 ID（sources）、命名材质槽（slots）、本地资产名（assets）、区内实例路径（paths）依次匹配，后者覆盖前者。每项可指定 material，或 external 与 version，也可两者都给。替换时可传模型原生 anchor，默认零。绑定表可复用于多个区，未命中键不影响其他区。

## 带着部件名交给外部脚本

```sh
"$forge" search 百叶窗 --out 窗.json
"$forge" pack 窗.json 窗包
python3 scripts/portable/read_pack.py 窗包/pack.json 84
```

[Python 标准库示例](../scripts/portable/read_pack.py)把同一原型的不同实例变换到世界坐标，合并带色三角形，追加一片外部几何，并行保留 `owner`。这扇窗的第 84 号面从零起算，查回 `窗/右/上`。换过网格或合并顺序后用新表。外部三角形的归属是 `None`。本例限普通配方，颜色为原始顶点色，分区或自定义材质可参考 [observe.py](../scripts/observe.py)。

## 一次精修应用到整组物体

![固定视角，左为窄边，右为加大圆角的两只旅行箱](luggage-pair.png)

图由两份导出的 OBJ 重建。左图将共享预设改为 0.002 米、1 段，右图为 0.045 米、2 段，薄件会自动缩小半径。预览脚本采用面法线。连续法线、金属度和粗糙度只在实时包中提供给宿主。

- 搜索倒角，查看 `forge/rounded-box@1`。可用 [library.rounded_box](../library/bevel.mbt) 直接生成底面中心锚定的盒体，或调用已登记部件并设置 bevel、segments、smooth。圆角仅适用于盒体。默认连续法线，smooth 设为 false 可看分面。自定义模型可在 c.part 传 normal 回调，输入为模型空间顶点，返回方向。未提供时按面生成法线。
- [旅行箱](../project/case.mbt) 给不同子件调用 with_slot。每个可绘制节点有一个材质槽，分材质时将几何拆为具名子件。[样式](../worlds/lacquer.json) 把槽指向可复用材质，并给右箱锁扣单独指定玉石。修改 [共享定义](../project/atelier.json) 中的 segments 或 bevel，再构建[行李配方](../examples/luggage.json)，两个箱子的边缘一起变化，右箱红漆和锁扣覆盖仍保留。改变算法时可登记新版本，显式更新共享定义的 source。子件改名后必须复核旧路径。
- SDK 在 [测试](../tests/parts_test.mbt) 调用 scene.pack(style~)。返回 manifest 和以原型 ID 为键的 meshes 字符串表。按 manifest.meshes 指定路径保存。CLI 已实现写盘与已有原型内容核对。
- 原型按最终的局部位置、法线、颜色、索引序列确定。种子不同但实际输出一样可以复用。颜色变化也会产生新原型。匹配时比较完整内容，冲突报错。共用目录能复用文件，生成阶段仍逐个执行绘制。每区按实例累计原始网格至多 50 万顶点和 100 万三角形，分面可能拆点，去重后的原型 JSON 合计至多 128 MiB。
- 通用 pack 不含纹理、UV、切线、蒙皮、LOD 网格组或引擎插件。[自动植被 LOD](look.md#林地里的风) 由交互检查器在打开时建立。外部资源绑定只给逻辑键和版本，宿主负责加载、验证尺寸并报告缺失项。替换不会重算原配方占地，尺寸改变时先改资产定义再布局。

## 重复几何的成本

原命令、配方和自定义登记无需改动。以四处精修为例，`pack` 摘要有 1,220 个实例，其中 1,120 个实际提供本地网格。读这几项可区分省掉的工作。

- `encoded: 85` 表示 85 次网格 JSON 编码。`reused: 1035` 表示直接取回已有原型键的次数。两者之和等于本地网格实例数。分区、focus 局部输出和 SDK 的 `scene.pack()` 也提供这两个计数。它们只统计本次打包，清单格式不变。
- `prototypes: 85` 表示最终去重后有 85 个原型。`created` 表示本次写入的新网格文件数。用空目录运行时这里为 85，已有全部匹配文件时为 0。仍会逐个核对已有文件的内容。
- 每个本地网格仍会执行绘制、累计原始顶点和三角形、验证网格、计算法线并拆点。每个顶点首次遇到的法线可直接查索引，其他方向再查表。局部预览检查选择外的几何时，数值完全相同也可省去序列化。生成 OBJ 和布局的流程不变。

[打包实现](../recipe/pack.mbt)在一次调用内保存拆点后的独立数组。抽样哈希只用来定位候选，锚点扣除后的位置、颜色、法线逐项按浮点位比较，索引也必须全部一致。这样即使作者的函数读取路径、种子或重用可变缓冲区，后续实例的真实输出仍能被检查。材质和外部绑定按原路径分别解析。缓存最多收 2,048 项、合计 8 MiB 数值内容，数组余量与表另计。桶冲突或容量不足时走原来的编码和完整字节比较，所以 `encoded` 可能大于 `prototypes`。跨区和下次运行仅能共用磁盘文件。

### 本地复测

在有本地提交 `545e135` 的仓库根运行。下面的[测量脚本](../studies/tide/pack_bench.py)只用标准库，沿用[范围精修回归](../studies/tide/scale.py)的配方。省略子目录里的两个 Python 生成步骤和 `--studies` 参数，可只测前六组。

```sh
mkdir -p out
d=$(mktemp -d out/pack.XXXXXX)
mkdir "$d/base"
git archive 545e135 | tar -x -C "$d/base"
(cd "$d/base" && moon build --target native --debug && python3 studies/tide/make.py && python3 studies/transfer/scene.py)
moon build --target native --debug
python3 studies/tide/pack_bench.py "$d/base/_build/native/debug/build/cmd/forge/forge.exe" --studies "$d/base/out" --keep "$d/report"
python3 studies/tide/scale.py
```

每组先预跑两版，接着每版每种条件各跑六次，逐轮交换先后。下表为 macOS arm64、moon 0.1.20261218、moonc v1.0.0-rc3+59b6157b9 的 native debug 实测，单位为毫秒，箭头两侧分别是基线和改动后的中位数。每次新起进程，新建独立目录，计时覆盖启动到写盘。热目录在计时外预放匹配的 meshes 文件，系统文件缓存未清空。局部预览还包括重放、OBJ 和布局导出。

| 已有输入与操作 | 本地网格实例 | 编码 | 复用 | 空目录 ms | 已有网格 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| 四处精修 pack | 1120 | 85 | 1035 | 373.14 → 121.92 | 365.43 → 113.71 |
| 店内单座改色 focus-preview | 265 | 85 | 180 | 138.71 → 95.13 | 130.77 → 86.57 |
| 大道 b00 world-pack | 2152 | 76 | 2076 | 144.75 → 64.93 | 138.79 → 58.83 |
| 旅行箱 pack | 64 | 17 | 47 | 38.37 → 21.93 | 37.65 → 20.64 |
| 小院 pack | 1771 | 355 | 1416 | 122.04 → 70.12 | 99.34 → 47.48 |
| 植被 pack | 158 | 156 | 2 | 25.22 → 25.10 | 14.53 → 14.06 |
| 小镇第四稿 pack | 3325 | 342 | 2983 | 1048.73 → 368.75 | 1016.89 → 330.53 |
| 冬至岭 pack | 652 | 119 | 533 | 203.05 → 126.19 | 190.58 → 112.54 |

植被只有两次复用，差距不足 1 毫秒，难以排除计时噪声。另用 macOS `/usr/bin/time -l` 各跑一次空目录打包，四处精修峰值常驻内存约 20.8 → 21.5 MiB，小镇约 48.2 → 55.0 MiB。实际内存和用时会受数据与系统负载影响。以上只衡量本机 CLI，无法推算游戏帧率或整次创作时间。

`report/results.json` 保留每轮耗时和几何量。每组的 `reference` 与 `check` 保留两版输出。测量脚本每轮都核对文件集合与全部文件字节，另在计时外应用 `district/r3c3/seaTable/left/seat` 的单件改色，检查其余 1,219 个实例和原有 85 个网格，再用两版从冻结副本独立打包核对。`scale.py` 对照范围和逐条指定的布局、OBJ 与包，64 处全精修在单区必须触发预算，原有四区拆分通过。更多失败与扩展边界见[复用测试](../tests/pack_reuse_test.mbt)。
