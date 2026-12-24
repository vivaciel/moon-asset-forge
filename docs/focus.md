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
