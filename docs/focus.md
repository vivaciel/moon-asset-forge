# 单件隔离精修

从场景中取出一件模型，用相对键改子件。可反复检查这一件的实际几何，满意后再生成场景副本。以下命令在仓库根目录执行，工作目录用新路径或空目录，父目录须存在。

[换一件实现、保留参考和原场景对照](review.md)可用同一工作集。下文演示原有参数精修。

## 只改第二个旅行箱

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
"$forge" find examples/luggage.json /boss
"$forge" focus examples/luggage.json pair/r0c1 out/one-case
cat out/one-case/edit.json
"$forge" focus-preview out/one-case boss
```

两只箱子都有锁扣。选择第二只的根 `pair/r0c1`，就可以一起改箱体和锁扣。如果只想看锁扣，直接选 `pair/r0c1/boss`，此时它的键是 `.`。用 `focus-preview WORK [KEY]` 重建当前预览，加键就只打印该件的详情。看 `instance.params` 了解生效值，`instance.edit.params` 是已合并的显式覆盖，`source` 是生成器或组合类型。可用 `show forge/rounded-box@1` 查允许的参数。

只改 `edit.json`，值是要覆盖的参数。空对象或省略的键都会沿用原值。下面一行用于**首次**填写，继续调整时保留已有改动。

```sh
printf '%s\n' '{"body":{"color":[28,100,140],"segments":3},"boss":{"sides":24}}' > out/one-case/edit.json
"$forge" focus-preview out/one-case body
```

![隔离出的第二只箱子。左为原件，右为蓝色箱体和细分后的青色锁扣](focus-pair.png)

两版均为 33 个节点。箱体倒角细分和锁扣边数改变后，三角形从 7,092 增至 7,452。原有红色箱盖和锁扣的青色覆盖都保留。图由下方的 OBJ 命令重建。

## 只看模型

`base/` 存放原件，`preview/` 存放最近一次成功导出的预览。每版都有带顶点色的 `scene.obj`、`layout.json`、`pack.json` 和共享原型目录 `meshes/`。以当前清单为准，重复预览会复用已生成的原型。原始 ID 不变，根的父级清空，位置、旋转、缩放归一，子件保留局部变换。原摆放、区键、世界变换、依赖和种子在 `context.json`。

在支持 WebGL 2 的浏览器中查看四个角度，需要[准备 Three.js 归档](game-review.md#本地复跑)。每次改完重新生成相应 HTML。

```sh
for stage in base preview; do
  python3 scripts/inspector/preview_pack.py --model --three out/review/three-0.174.0.tgz \
    -o "out/one-case/$stage.html" "out/one-case/$stage/pack.json"
done
```

打开 `out/one-case/base.html` 和 `preview.html`。切换立体、正面、背侧和俯视，可旋转、缩放、看线框。尺寸按实际顶点外框 X、Y、Z 显示。点击子件可复制对应键的空模板，合并到 `edit.json`。模型模式一次接收一个包，与 `--views` 互斥。也可安装[可选预览依赖](verification.md#独立读取与预览)后直接比较 OBJ。

```sh
out/viewer/bin/python scripts/preview.py out/one-case/base/scene.obj --compare out/one-case/preview/scene.obj --eye 0.65 0.52 1 --output out/one-case/pair.png
```

## 确认后生成副本

```sh
"$forge" focus-apply out/one-case
"$forge" build out/one-case/result.json out/one-case/full
"$forge" freeze out/one-case/result.json > out/one-case/frozen.json
"$forge" build out/one-case/frozen.json out/one-case/replay
cmp out/one-case/full/scene.obj out/one-case/replay/scene.obj
```

`focus-apply WORK [COPY.json]` 重新验证**当前** `edit.json`，不会读取预览 OBJ 作为输入。配方默认生成 `WORK/result.json`，保留 `ref`、共享定义和其他条目。命中旧编辑时只合并给出的字段。副本必须是新文件，请放在自动索引的 project、examples 第一层之外。要跨项目带走配方用 `freeze`，同时保留对应的生成器版本。

## 旋转街区里的一杯咖啡

这里先把世界清单和模板放到 out 下，方便查看默认生成的同目录副本。对自己的项目可直接从 `world-focus` 开始。

```sh
mkdir -p out/street-test
cp worlds/district/world.json worlds/district/block.json out/street-test/
"$forge" world-find out/street-test/world.json west0 --id tables/r0c1/first
"$forge" world-focus out/street-test/world.json west0 tables/r0c1/first out/one-cup
printf '%s\n' '{"cup":{"sides":32,"color":[217,13,61]}}' > out/one-cup/edit.json
"$forge" focus-preview out/one-cup cup
"$forge" focus-apply out/one-cup
"$forge" world-build out/street-test/world.focus.json out/street-test/built west0
```

西区旋转 180°，选中 6 个节点，预览从 680 变为 848 个三角形。区内 946 个节点只改到一件杯身。查看时把上述检查页命令的 `out/one-case` 改为 `out/one-cup`。

- 世界副本与原清单放在同一目录，默认 `world.json` 对应 `world.focus.json`，保证相对路径有效。普通编辑只进入目标区。
- 如果模板已对同一 ID 写过 `edits`，会为该区派生 `world.focus.zone.json`，把冲突项合入新模板。报告中的 `templateCopy` 给出路径。原模板、其他区和目标区原有编辑保留。任一目标文件已存在就停止。原来已有重复 ID 的输入仍会被拒绝。
- 初次选择与最终应用会解析清单、所选区布局及所需项目索引。登记为项目资产库的文件会按目录规则读取。不会逐区加载其他模板或构建整图。无换件请求时，预览只需当前编译的 CLI、`context.json` 和 `edit.json`。SDK 生成的子件要重放所属部件调用，输出仍然只有选中子树。

## 失败时怎么处理

| 提示或情况 | 做法 |
| --- | --- |
| `stale`、`missing instance` 或 `target changed` | 用原工作目录和项目索引运行应用命令。重新查找 ID，确认资产、位置、种子和已有覆盖，另建工作集。保留原来的 `context.json` 和 `base/pack.json` 供校验。 |
| `outside selection` | 按 `edit.json` 的相对键填写，只能操作准备工作集时已在选中子树内的节点。若灯柱带动了选区外的灯罩，选择整灯并检查占地。 |
| `slot`、`reservation`、`exceeds parent` 或 `outside zone` | 缩小改动。选中根默认锁定锚点和占地，显式预留允许在原范围内变化。预览能检查调用内部的限制，最终应用还会核对外层组合、原摆位和区界。 |
| `missing mesh` | 外部资源由宿主提供，无法隔离生成本地 OBJ。选有真实网格的子件，或在原宿主中检查。 |

工作集用于本地受信任的项目。edit.json 只改已有参数，整件替换另用 swap.json。不能借此改路径、摆位、共享定义或样式表。应用时核对工作集和源文件，请避免并发修改。检查基于登记占地、布局限制与局部几何，不提供任意物体间的碰撞检测。需要新造型时按[作者指南](authoring.md)扩展。要让多处复用变体，显式建立项目预设并通过 `ref` 或顶层 `refine` 引用。局部预览使用原生顶点色，独立样式仍由常规 `pack` 或 `world-pack` 绑定。

运行 `python3 scripts/focus.py` 可复验离线预览、OBJ 和原型对齐、覆盖合并、冻结重建、共享模板派生、23 个无关区的布局及拒绝路径。

## 修改前检查联动

`focus-scope WORK` 只读。回到创建 WORK 的项目根，用当前配方、原工作集和 `edit.json` 检查一次具体的参数改动。以下先单独改色，再试升高同一根柱子。第二次的普通预览应拒绝，原有改色预览会保留。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
d=$(mktemp -d out/shaft.XXXXXX)
"$forge" focus examples/lamp-row.json row/r0c1/shaft "$d/leaf"
echo '{".":{"color":[217,13,61]}}' > "$d/leaf/edit.json"
"$forge" focus-scope "$d/leaf"
"$forge" focus-preview "$d/leaf"
echo '{".":{"height":0.49}}' > "$d/leaf/edit.json"
"$forge" focus-preview "$d/leaf" || "$forge" focus-scope "$d/leaf"
```

改色时得到 `keep`，原高度仍为 0.32 米。升高时得到 `expand`。检查了两层，建议一起看 `row/r0c1`。整灯高度 1.43 → 1.60 米，套环底 0.42 → 0.59 米，灯罩底 0.48 → 0.65 米。底座与另外两盏灯都保持原样。决定试这个范围时，使用返回的 `next` 参数数组，将 NEW 换成新目录。也可以直接调用 retry 让脚本自行选择第一个通过的范围。

```sh
"$forge" focus-retry "$d/leaf" "$d/whole"
"$forge" focus-review "$d/whole" "$d/round"
"$forge" focus-apply "$d/round"
```

`focus-retry` 会重新试算当前输入，保留原工作集，把 `{"shaft":{"height":0.49}}`、已有意图和新范围的原件、预览放入新工作集。写回意图只有柱高。选取和重试之间如改过参数，以重试时的输入为准。原版预览和应用仍会执行各自的检查。不能将重试目录放在原工作集内。已有 swap 或已保存的轮次请用原流程。

- 看 `status` 决定下一步。只读命令会把错误也作为 JSON 返回。`invalid` 表示候选无法通过校验，如高度 1.8 米要求整灯高 2.91 米，超过 2.55 米预留。`stale` 表示保存的选区和当前项目不符。`unknown` 可能是源文件不可用、所属调用含外部资源等，见 `error`。重试失败退出非零。
- `zone` 和 `target` 标识原件，`scope` 是试算通过的最小检查范围，`edit` 是相对该范围的非空增量。`changes` 中 `direct` 标记显式写入目标，其他记录是这次重算测到的跟随变化。`fields` 和 `values` 给出变化字段与部分前后值。`mesh` 对照实际局部原型字节，`relative` 是所属调用内的变换。默认最多列出六条，`omitted` 为省略数，`--all` 补全记录和其余变化值，网格字节不内嵌。
- 试算重建当前配方或指定区的布局，`nodes` 为原布局节点数。沿真实父链查到负责重放的配方调用 `owner` 为止。`compared` 是该调用原有节点数。仅在调用内比较实际网格，调用外核对布局契约。`complete` 只适用于此范围。不会验证外部文件所代表的几何、相邻区、独立样式或整区 OBJ 预算。`--layout` 不绘制，不核对旧包，`geometry` 和 `complete` 都为 false，建议仍要经过完整检查。
- SDK 从已校验的 `scene.focus_scope(expanded, id, delta, book)` 取得同类报告，分区还需传入构建该场景时的 `zone~`。宿主负责旧稿核对、处理抛出的非法输入和保存工作集。

在同一份已填好柱高的叶级工作集上，旧流程要失败一次、手填父 ID 和相对键、复制参数，再预览，共三次 CLI。新流程一次只读试算、一次明确重试，无需重填目标或补丁。短路径实测旧流程标准输出共 524 字节，还需自行比较两份共 17,979 字节的局部布局才能看到具体跟随关系。新流程两次输出共 1,081 字节。两种方式都只额外写出整灯原版和预览，各 1,280 面。试算会在内存中绘制局部，重试也会重验，不能据此推断计算更快。

运行 `python3 scripts/scope_test.py` 复测。追加 `--keep 新目录` 可保留 JSON、原始工作集、重试预览和复核副本。覆盖旋转分区同名灯具、旅行箱 24 条变化和失败前的旧预览。
