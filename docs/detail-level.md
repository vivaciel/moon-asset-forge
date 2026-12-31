# 同一份配方出远近两档实包

想省掉重复装饰和细分，先试 `detail FILE NEW --level far`。默认保留全部构件，把圆角盒的 `segments` 限到 1。目录里有 `forge/surface@1` 时，曲面的 `stepsU`、`stepsV` 上限分别为 16、8。选 `near` 或省略档位，使用完整精修。

## 两只旅行箱

先保护主锁扣、右箱的单件漆色和挂点，远处省去铆钉。以右箱主锁扣为目标，固定全貌、近景和 4 米三个机位。以下命令在仓库根运行。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
d=$(mktemp -d out/detail.XXXXXX)
"$forge" detail --help
"$forge" detail --example > "$d/luggage.json"
"$forge" detail examples/luggage.json "$d/near" --policy @"$d/luggage.json" --style worlds/lacquer.json
"$forge" detail examples/luggage.json "$d/far" --level far --policy @"$d/luggage.json" --style worlds/lacquer.json
"$forge" detail examples/luggage.json "$d/restored" --level near --style worlds/lacquer.json
diff -rq "$d/near/meshes" "$d/restored/meshes"
cmp "$d/near/pack.json" "$d/restored/pack.json"
```

`--example` 输出旅行箱专用策略，`--help` 中的 `defaultPolicy` 给出当前通用策略。已有风格稿时，FILE 传普通 `result.json`，`--style` 传配套的 `style.json`。每次使用新目录，校验和预算通过后才写出 [pack.json 与 meshes/](pack.md) 和报告。改源、风格或算法版本后要重新比较。

原来的 `pack --draft` 适合看白盒摆位。这两只箱子没有 `refine` 替换，白盒和完整包字节相同。精度档位始终先解析真实替换和实例编辑。在带 `refine` 的回归中，白盒取到 proxy，远档仍用替换后的 skin、原有单件颜色和材质。

## 让外部脚本或另一个项目选细节

`--policy` 接受内联 JSON、`@文件` 或已收录的 `名称@版本`，整份替换默认策略。将自定义策略保存为项目内的 `policies/名称@版本.json`，用 `detail 名称@版本` 查策略原文、所需算法和 `missingCode`。文件名和 `id` 必须一致。保留输入配方、风格表、策略及对应的 MoonBit 代码修订。带走冻结配方后仍要登记依赖的生成器并重新编译。

- `id` 必填，形如 `held@1`，不能含路径。可选的 `format` 固定为 `forge-detail@1`，`purpose` 写用途，`tags` 填检索词数组。
- 远档对每个节点依次查 `sources` 的算法完整 ID、`assets` 的资产 ID、`paths` 的完整实例 ID。同一字段以后者为准。未知代码版本、失效路径或未命中的资产会报错。已登记但场景没用到的算法列在 `unusedSources`。
- `params` 可限制已登记的正整数计数，也可限制已登记为 0 到 1 且允许修改外观的 `detail`。例如 `"assets":{"oak":{"params":{"detail":0.14}}}` 能复用树的远景设置。可选的 `shapeSeed` 固定造型，不能作为细分上限。用 `show` 查类型与范围。作者负责选择细分字段。原值更小就沿用原值，已有 `edits` 指定的同名字段优先。
- `hide:true` 在绘制前跳过本节点的本地网格，保留实例行、参数、材质绑定、挂点和子节点。纯组合及外部替换不能作为隐藏目标。批量隐藏会保留有单件编辑、路径材质或实际替换的节点，见 `protected`。明确按完整路径或 SDK 回调隐藏这些例外时，报告另列 `hiddenEdits`。用 `hide:false` 只取消隐藏。
- `keep:true` 单独使用，清除本件的低精度规则。父组件把同名细分参数传给子件时，工具从已解析的子件取回原值。需要保留整个分支时，逐项选择应保留的绘制节点。

下面统一降低旅行箱组件的细分，单独保留右箱箱身。早期试验只阻止直接改箱身，重建时父件仍传入低值，触发保护拒绝。现从子件实际值恢复，右箱箱身仍为 2 段，左箱箱身降到 1 段。

```sh
"$forge" detail examples/luggage.json "$d/held" --level far --style worlds/lacquer.json \
  --policy '{"id":"held@1","assets":{"box":{"params":{"segments":1}}},"paths":{"pair/r0c1/body":{"keep":true}}}'
```

带凹槽的车削体还要满足每道槽至少两段。试用统一的 12 段上限时，三灯、咖啡馆和星盘都被原有校验拒绝。24 道槽需要至少 48 段，因此通用档保留车削细分。对已核对的场景显式设车削上限 32、圆角上限 1 时，咖啡馆从 58,660 降至 52,932 面，已精修的星盘从 29,736 降至 23,528 面。单独使用下方策略可把三灯从 3,840 降到 1,920 面。

```sh
"$forge" detail examples/lamp-row.json "$d/lamps" --level far \
  --policy '{"id":"flutes@1","sources":{"forge/lathe@1.0.0":{"params":{"sides":16}}}}'
```

## 设置预算

`budget` 任填以下非负整数限额。按实例累计原始 `vertices` 和 `triangles`，按去重后的真实网格计 `prototypes`。`bytes` 是 UTF-8 的紧凑清单和所引用网格文件的字节总数。报告、文件系统开销和宿主外部模型另计。[打包器的硬上限](pack.md)仍有效。

超限默认拒绝并给出原因。只有显式 `onExceed:"far"` 才会从近档重试一次，远档仍超限就拒绝。下例近档 14,184 面超过 10,000，回落到 6,120 面。读 `requested`、`level`、`downgraded` 和 `reason` 确认实际档位。失效编辑、无效网格、挂点变化等错误不能触发降档。

```sh
"$forge" detail examples/luggage.json "$d/retry" --style worlds/lacquer.json \
  --policy '{"id":"cap@1","assets":{"box":{"params":{"segments":1}}},"budget":{"triangles":10000},"onExceed":"far"}'
```

`report.json` 保存策略、临时编辑 `changes`、隐藏的完整 ID、例外和实际成本。临时编辑数只统计直接写入重建的条目，父件转传会影响更多子件。控制台显示各项数量。还原时继续用原稿加同一份风格，去掉降档授权或提高预算，指定近档。

## MoonBit 自定义规则

[可编译测试](../tests/detail_test.mbt)把同一盒体用到四处。把规则函数与策略 ID 一起版本化，在项目入口将函数传给 `choose`。它在远档的三个选择器之后调用，可读实例路径、资产、算法、材质槽、世界变换、种子、占地、计数字段和显式编辑的字段名。返回空对象沿用原方案，其他返回值走和 JSON 相同的动作校验。

```moonbit
fn lens_detail_v1(item : @recipe.DetailTarget) -> Json raise {
  if item.source != "forge/rounded-box@1" || item.world.position.x > 2 {
    return {}
  }
  { "params": { "segments": 2 } }
}
```

对已展开的配方调用 `@recipe.detail_pack(data, book, policy, level="far", choose=lens_detail_v1)`，可另传 `style~`。返回 `pack` 和 `report`。脚本只需输出策略 JSON 即可用 CLI。报告的 `custom:true` 表示还需 SDK 规则源码，JSON 不携带可执行代码。

[实现](../recipe/detail.mbt)通过稀疏编辑重建，再逐件核对身份、父子关系、局部与世界变换、种子、占地、挂点、材质槽及未授权参数。允许同名计数字段传给后代。会移动挂点、改掉子件、改变其他参数的计数会被拒绝。声明不变仍可能有轮廓偏差，尤其是改变取样点后。实际接缝、投影和遮挡要用 [同机位检查](inspection.md) 单独核对。

## 成本复测

[脚本](../scripts/detail_test.py)默认只需 Python 3.9+ 标准库。以下运行使用[观察器环境](verification.md#独立读取与预览)，附加 `--observe` 会保留机位和逐视图读数。输出目录需尚未使用。

```sh
out/viewer/bin/python scripts/detail_test.py --keep out/detail-final --repeat 6 --observe
```

macOS arm64、moon 0.1.20261218、moonc v1.0.0-rc3+59b6157b9、native debug。每档先预跑一次，六轮交替先后，各起新进程、写新目录，计时含 CLI 启动、解析、绘制、验证、打包和写盘。未清空系统文件缓存。单次耗时见 `cost.json`。64 件沿用相同旅行箱和间距，按键保留每只主锁扣，放宽整批预算。

| 旅行箱 | 档位 | 实例行 | 本地绘制 | 三角形 | 独立网格 | 直接复用 | 包字节 | 毫秒中位数 |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | 近 | 66 | 64 | 14,184 | 17 | 47 | 615,779 | 20.936 |
| 2 | 远 | 66 | 44 | 4,680 | 15 | 29 | 277,341 | 13.395 |
| 64 | 近 | 2,112 | 2,048 | 453,888 | 17 | 2,031 | 1,612,425 | 292.828 |
| 64 | 远 | 2,112 | 1,408 | 149,760 | 15 | 1,393 | 1,257,929 | 147.039 |

逐行核对除所选细分参数和网格键外的全部字段。两箱实包的世界坐标包围盒与原始 OBJ 一致，容差十亿分之一米。64 件各档最常用的原型都被 384 个实例引用，640 个铆钉在远处暂时隐藏。每轮恢复近档后对照普通 `pack` 的清单与所有网格字节。

两组在 360 × 240 的全貌、近景和 4 米机位上，右箱主锁扣可见像素均保持 132、14,694、26。两箱整幅图的变化像素依次为 590、338、140，64 箱为 811、338、261，阈值为任一 RGB 通道相差至少 10。观察器只给绘制中的网格装载材质，因此 `materialChanges` 会计入隐藏件，脚本另核对了清单的材质表和每行绑定。测量仅涵盖生成、出包与固定机位的快速图。运行时自动切换、流送、帧率和艺术质量仍需在宿主验证。
