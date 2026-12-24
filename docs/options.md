# 从参考局部到可编辑的候选

同一段[市集街区](../examples/market.json)，后排店铺借自已有项目，街边使用[新摊位函数](../project/stall.mbt)。取旅行箱局部的朱红、旋钮局部的蓝绿，再用一张自己画的俯视规划图指定摊位。三稿共用原稿的实例种子，保留第二档的黄柜台。对照图的场景和选区均从各稿导出的 OBJ 重建。

![市集原稿与三稿。上排显示两个颜色来源及规划遮罩，下方两排分别为街区和摊位](market-options.png)

## 无图也能直接试

在仓库根运行。只有下文读图和渲染步骤需要可选依赖。目录变量 d 沿用到最后。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
d=$(mktemp -d out/options.XXXXXX)
"$forge" focus examples/console.json knobs/r0c1 "$d/knob"
cat > "$d/knobs.json" <<'JSON'
[
  {"id":"smooth","edit":{".":{"sides":40}}},
  {"id":"dial","swap":{"use":"new","assets":[{"id":"new","source":"studio/dial@1"}]},"edit":{".":{"angle":50}}},
  {"id":"bad","edit":{".":{"sides":-1}}}
]
JSON
"$forge" focus-options "$d/knob" "$d/knobs.json" "$d/knobs"
```

`focus-options WORK PLAN BATCH [--layout]` 使用现有 focus 或 world-focus 工作集。PLAN 是一个非空数组，BATCH 用新路径。每项有唯一的 id，可选 label、edit 和 swap。id 使用 1 至 80 位小写英文字母、数字、下划线或短横线。候选从同一 WORK 出发，互不继承。edit 按相对键和字段叠加，规则参数按直接子规则名和字段叠加。省略 swap 沿用 WORK 的换件请求，传 null 清除。已有配方上的 edits 仍由正常建造流程校验。

- `index.json` 和成功时的标准输出供程序选择。看 target、zone、seed 和 candidates。triangles 是选区三角形数，delta 是相对原件的差值，sceneTriangles 和 sceneDelta 对应整场或目标区。added、removed、changed 是节点计数。preserved 指内容相同的已有覆盖，revised 指内容有变的覆盖。**movedEdits 要另看**，旧键仍在但位置、旋转或缩放已变时会列出，不能据此认定语义仍相同。
- `rounds/ID/` 可直接交给 [focus-apply](review.md)。report.json 有实际差异 ID、尺寸与警告，edit.json 和可选 swap.json 是请求，preview/layout.json 是展开后的生效参数、变换和种子。base、preview 为单件，before、after 为上下文。加 --layout 只省略周围几何，场景成本为 null。两种模式都会在应用前重建选区，逐一比对 `base/scene.obj` 和 `preview/scene.obj`。文件缺失或内容不一致时会拒绝写入，请从原工作集重新生成该稿。
- 配方或参数校验失败的候选进入 rejected，不影响其余候选。全部被拒仍写 index.json，并返回失败。重复名、非法路径、损坏的工作集或 I/O 错误会终止批次。只采用 index.json 中成功列出的完整轮次。
- 选稿规则由调用方决定。下例在已满足需求的稿中只按选区面数取最小值。也可按目标通道、参考意图或自写评分筛选。原配方始终保留，无须人工确认。

```sh
picked=$(python3 - "$d/knobs/index.json" <<'PY'
import json, sys
from pathlib import Path
index = Path(sys.argv[1])
rows = json.loads(index.read_bytes())["candidates"]
print(index.parent / min(rows, key=lambda r: r["triangles"])["round"])
PY
)
"$forge" focus-apply "$picked"
```

## 从局部参考到三个街区方案

先按[预览依赖](verification.md#独立读取与预览)准备 Pillow、NumPy 和 Trimesh。图像路径相对运行目录，命令全在本机执行。

```sh
py=out/viewer/bin/python
"$forge" find examples/market.json --id market/row/r0c1/counter
"$forge" focus examples/market.json market "$d/work"
cp studies/market/intent.json "$d/work/intent.json"
"$py" scripts/references.py "$d/work/intent.json" "$d/refs"
python3 studies/market/propose.py "$d/refs/measurements.json" > "$d/plan.json"
"$forge" focus-options "$d/work" "$d/plan.json" "$d/first"
"$py" scripts/board.py "$d/first" "$d/display" --refs "$d/refs"
```

打开 `$d/display/board-1.png`。每页左边重列原稿，右边至多三稿。每行全部稿件共用正交视角、中心、视宽和光向。原尺寸渲染单独保存，board.json 将同一份批次数据、参考测量和图片文件名对应起来，round 路径相对其 batch 字段指向的目录。没有常用中文字体时图上用英文和 ID，中文意图仍在 JSON 中。未给 --refs 时按轮次意图读取本地参考。无参考也能出图。

对于 `--layout` 批次，board.py 自动跳过 intent.json 里的 `context` 机位，沿用其余选区机位。若意图中只有整场机位，会补一个默认选区机位。显式传入 `--views` 时请只保留 `selection` 机位，包含 `context` 会在创建输出目录前报错。

[propose.py](../studies/market/propose.py) 是普通示例函数，读测量值并生成可独立修改的请求数组。它用两张图局部的主色给棚布染色，用规划图、整排或自己算的稀疏布局替换规则参数。可完全换成自己的程序，跳过取色，手填 JSON，或按[作者指南](authoring.md)登记新算法后重编译。要更换布局算法可用 swap 试装另一种组合。只调整当前布局时用 `edit["."].rules`。没有定义配方里可执行的图片表达式。

## 继续改第二档

选择 court，因为这稿使用图上的六格，保留通往街屋的中央通道。直接拿该轮目录做下一次 WORK，保留先前的编辑和参考。两稿都只改第二档遮棚，沿用刚才的机位。

```sh
cat > "$d/adjust.json" <<'JSON'
[
  {"id":"shade","label":"第二档蓝篷","edit":{"row/r0c1":{"color":[35,86,95],"stripes":9}}},
  {"id":"light","label":"第二档蓝篷减面","edit":{"row/r0c1":{"color":[35,86,95],"stripes":3}}}
]
JSON
"$forge" focus-options "$d/first/rounds/court" "$d/adjust.json" "$d/second"
"$py" scripts/board.py "$d/second" "$d/detail" --refs "$d/refs" --views "$d/display/views.json"
cmp "$d/display/views.json" "$d/detail/views.json"
"$forge" focus-apply "$d/second/rounds/light"
"$forge" build "$d/second/rounds/light/result.json" "$d/adopted"
cmp "$d/second/rounds/light/after/scene.obj" "$d/adopted/scene.obj"
```

第二批仍相对最初原件报告影响。若要把某稿当成新基线，或精修新出现的子件，先应用该稿，再对副本重新 focus，按需带走 intent.json 和 views.json。可按原有 ref、预设或版本机制推广。分区副本遵守同目录规则。

## 独立借用图片辅助

[参考意图示例](../studies/market/intent.json)的 references 可为空。每条可指定以下内容。

| 字段 | 行为 |
| --- | --- |
| source、borrow | 本地静态图片路径及作者想借的特征。链接或纯文字说明设 `role:"note"`，只保存，不下载。 |
| region | 可省略。纠正 EXIF 朝向后从左上角量 `[x,y,宽,高]` 整数像素。越界拒绝。原有文字范围保留作说明，测量整图。 |
| role 默认 reference | 统计可见像素。每个 RGB 通道分 8 段，按像素数列前 5 组，每组返回平均 RGB 及占比。颜色包含原图光照。 |
| mask | 可给参考图配一张同尺寸对齐的灰度遮罩，取相同裁剪区域。灰度和透明度均至少 128 的可见像素参与统计。返回局部前景像素数、覆盖率、包围框及宽高比。 |
| role 为 silhouette | 直接测量给定的亮前景轮廓图，阈值 128。空轮廓没有宽高比。未自动分割照片。 |
| role 为 plan | 必须给 cells 为 `[列数,行数]`，各 1 至 128，不能多于来源像素数。灰度按 BOX 缩小，透明区域视为黑色。grid 保留中间灰度，轮廓统计使用阈值 128。 |

`forge/mask@1` 可以脱离图片直接吃 grid。图左上对应规则矩形的局部起点，列向 +X、行向 +Z。白格必放，黑格禁放，灰格按灰度除以 255 的概率稳定取样。位置在格中心，以 r行c列 为键。实际米数和坐标由配方空间给出，样例把 [5 × 2 规划图](../studies/market/court.pgm) 映射到 10 × 4 米，每格 2 × 2 米。矩形占地或圆直径超过格子会拒绝。改网格分辨率也会移动同名格子，注意检查例外。

比例只描述图像平面。**对照取景没有自动求解照片透视**。未知尺度、深度、背面、透视和遮挡由作者在 assumptions 说明。缩小的灰度图控制格中心分布，无法保证物体边缘贴合任意轮廓。重用旧视宽可能截断变化后的模型。批量导出逐稿保存几何，对照时加载同一视角的全部模型，建议按区、按选择范围控制内存和磁盘用量。
