# 接手一件、试换实现、核对再写回

从 [仪表面板](../examples/console.json) 中找中间的旋钮。先看它为什么在这里、能占多少地方，再试一个 [MoonBit 旋钮函数](../project/dial.mbt)。保留旁边的红色特例。左图为原版，右图为第二稿，均从实际 OBJ 重建。

![同一块仪表面板，右侧仅中间的旋钮多了滚花握圈和橙色读数线](dial-pair.png)

## 取一件

从仓库根执行，后续命令沿用这些变量。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
d=$(mktemp -d out/dial.XXXXXX)
"$forge" find examples/console.json knobs
"$forge" find examples/console.json --id knobs/r0c1
"$forge" list 旋钮
"$forge" show studio/dial@1
"$forge" focus examples/console.json knobs/r0c1 "$d/work"
```

- 看 `source`、`params`、`edit.params`，区分当前算法、生效值和该件独有的覆盖。`trace.owner` 是能重放它的最近配方调用。`implementation` 和 `ownerImplementation` 优先给出组件登记的文件与函数。旧生成器提供精确检索词，静态组合看 `refs`、项目 `show` 及配方的 `assets`。
- `trace.placement` 是顶层摆位的原始调用。`draft` 为布局采用的资产，`using` 为当前显示的资产，`swapRoot` 给出能整件替换的 ID。`swapLimit` 指该摆位局部坐标下的预留上限，子件还受父件和装配关系约束。`overrideIds` 列出选区内已有编辑。分区用 `world-find` 和 `world-focus`，只构建目标区。
- 想保留实现时，直接改 [edit.json](focus.md)，跳过下文的 swap 文件。需要自己写函数时，按[作者指南](authoring.md)在项目登记独立版本并重编译。新旋钮复用了车削函数和方块。刻线高度跟随实际帽顶，握圈和顶帽的半径、刻线位置会重新检查。

## 试两稿

`swap.json` 是可选请求。`use` 填原配方内的名字，或在同一文件的 `assets` 数组中加入新名字。它可使用普通配方支持的 `source`、`ref` 或组合。下面的 `intent.json` 也是可选的，可以只写目标。多个参考可分别写来源、局部范围、想借的特征。这里的单轮命令只记录来源。需要取色、处理规划遮罩或同时看多稿时用[本地参考脚本](options.md)，不会下载链接或上传参考图。尺度、背面和光照的假设交由作者说明。

```sh
cat > "$d/work/swap.json" <<'JSON'
{"use":"newDial","assets":[{"id":"newDial","source":"studio/dial@1"}]}
JSON
cat > "$d/work/intent.json" <<'JSON'
{
  "goal":"只改中间旋钮，增加握圈和读数线",
  "references":[{"source":"docs/focus-pair.png","region":"左图锁扣外圈","borrow":"只借分面反光，不借颜色"}],
  "keep":["旋钮中心","面板刻度","右侧红旋钮"],
  "assumptions":["背面沿用旧轴心，尺寸按原槽，光照只用于检查"],
  "views":[{"scope":"selection","eye":[0.65,0.8,1]},{"scope":"context","eye":[0.22,1.5,1]},{"scope":"selection","eye":[0,1,0]}]
}
JSON
"$forge" focus-preview "$d/work" grip
"$forge" focus-review "$d/work" "$d/first"
printf '%s\n' '{".":{"angle":-60},"grip":{"sides":108}}' > "$d/work/edit.json"
"$forge" focus-review "$d/work" "$d/second"
```

`focus-preview` 只导出局部。有 swap 时需要从原项目验证整件替换，无 swap 的参数预览仍可离线重放。空模板键在换件时可以留空，非空键必须命中新件。改动始终相对原件累积，继续编辑时保留上次的改动。

`focus-review WORK ROUND` 用新目录保存一轮。看 `report.json` 的 `impact`，按 ID 列出增加、删除和变化，含原型内容、相对位置与参数等变化，`existingEdits` 对照已有覆盖。选区外核对 ID、父子、绑定、局部变换、种子、参数、占地、连接点等。局部重放会额外检查同一 SDK 调用中选区外的绘制。分区只比较该区，输出保留区内坐标，世界变换见 `context.json`。无关区不会全部加载。

| 实际 OBJ 三角形 | 原版 | 第一稿 | 第二稿 |
| --- | ---: | ---: | ---: |
| 单件，见 base 和 preview | 144 | 1,116 | 1,476 |
| 整场，见 before 和 after | 1,056 | 2,028 | 2,388 |

第二稿只在中间增加 3 个子件，另外 6 条布局记录相同。相比第一稿多 360 面。可先降低握圈分段再决定是否推广。统计包含每个实例的三角形，不能据此推算共享网格内存、绘制次数或帧率。周围有外部模型或只想核对布局时加 `--layout`，仍生成选中件 OBJ，场景三角形和差值为 null。选中件本身需要可绘制。

## 用同一机位比较

可选步骤，先装[预览依赖](verification.md#独立读取与预览)。直接读 OBJ，无需 GUI。

```sh
out/viewer/bin/python scripts/preview.py "$d/first"
out/viewer/bin/python scripts/preview.py "$d/second" --views "$d/first/views.json"
cmp "$d/first/views.json" "$d/second/views.json"
```

每张 PNG 左旧右新。默认各拍选区和上下文一次。`eye` 是指向观察者的向量。正交取景同时容纳前后两版，固定光照方向，保存实际 `center` 与水平视宽 `width`（米）。可直接填入这两项锁定局部。重用旧机位会裁掉取景范围外的部分。图意、相似度和是否保留特征由人或视觉模型判断。每轮保留意图和编辑请求，参考图本身及自写源码应随项目保留。

## 选一稿应用

```sh
"$forge" focus-apply "$d/second"
"$forge" build "$d/second/result.json" "$d/rebuilt"
cmp "$d/second/after/scene.obj" "$d/rebuilt/scene.obj"
```

从轮次目录应用，会重建并复核保存过的整场布局、可用的场景 OBJ 和局部清单。工作目录里后续试的参数不影响该稿。直接对 WORK 应用则采用当前编辑。两种方式均保留原件，拒绝覆盖。舍弃时继续用源文件。继续改时在 WORK 改请求并输出新一轮，或对已采用的副本重新 focus。分区换件会在世界副本旁给该区派生模板，其他区继续用旧模板。要复用到一批，显式改共享预设或类级 refine，复核单件例外。

- 替换只作用于顶层摆位。子件可直接精修，或选 `swapRoot` 改用另一个组合。旧编辑指向消失的子件或不同资产时拒绝，不猜迁移关系。冻结定义与新引用的同名依赖仅在内容一致时复用。
- 改握圈半径为 0.07 米会报告需要 0.14 米宽、可用 0.12 米。保留原位就缩小参数，改空间就另开配方调整 reserve、间距和区域后重排。检查声明范围，仍需核对实际顶点与邻件。没有全场碰撞求解。
- 失败后保留原配方。导出中断可能留下不完整目录，完整轮次以最后写出的 `report.json` 为准。按本地受信任项目使用，避免并发修改。

## 接回外部脚本重新生成的配方

**脚本生成的镜片改过颜色和半径**　精修前保留原稿。搜 `保留精修` 看参数顺序。在原有 `reapply` 命令末尾加 `--base 原稿.json`，就能从精修稿与原稿的差异中提取同名 `parts` 的改动。新生成稿里的镜片可以换位置，未改过的厚度和新加的零件仍取新稿的值。结果只写新副本，脚本本身保持原样。

同一字段两边改成了不同值、目标消失或换了来源时，先报告冲突，整份副本不写。点列等数组按一个字段比较。精修时增删整件或改变草稿外层结构，先在生成脚本里处理。改了共享原型或共用的路径，引用它的零件也会跟着变。单件 `edits` 仍按下方规则核对。

```sh
python3 scripts/review.py --keep "$d/check"
"$forge" reapply "$d/check/console.json" "$d/check/new.json" "$d/restored.json"
"$forge" find "$d/restored.json" --id knobs/r0c2
```

**六盏灯里保留一盏红灯**　用[灯的短稿](quick.md#从几笔轮廓到局部细化)排一圈，`locate 灯阵.json --id group/slot2/灯罩 --params '{"color":"#E03C43"}' --out 红灯.json` 只改单个灯罩。复制红灯稿后改 `parts.灯罩.color` 为蓝色，单件红色覆盖仍优先。脚本若直接从灯阵生成了没有例外的新稿，可用 `reapply 红灯.json 蓝灯.json 合稿.json`。若挂点变化，报错带原对象路径和变动字段，核对新稿里的对应灯罩，再决定是否给它同一处改色。

`reapply OLD NEW COPY.json` 仅迁移短稿和普通配方顶层显式 `edits`，按 ID 对齐，允许场景数组重排和共享配色变化。要求旧 refine 记录已在新版中，拒绝覆盖矛盾编辑。重建后核对编辑目标的资产、来源、父级、局部与场景变换、种子和显式覆盖。移动、更名、失效时人工复核。该命令只验证布局，不能验证同名同位置仍是同一个业务对象，也不会同步脚本、补齐旧资产或处理世界清单。

SDK 可从 `Scene::explain`、`swap`、`check_swap`、`impact` 分别借用查询、构造请求结果、验证和比较。swap 和 reapply 返回待验证数据，宿主须展开引用、按同一目录重建并分别调用 `check_swap` 或 `check_reapplied`。参见 [SDK 测试](../tests/review_test.mbt)、[CLI](../cmd/forge/review.mbt)和[独立读取产物的脚本](../scripts/review.py)。
