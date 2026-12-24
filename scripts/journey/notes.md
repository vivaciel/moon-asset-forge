# 把回顾页的手记带到下一稿

没有手记就继续创作。想让作者参考某个位置时，在回顾页点模型或地面，写意见或标记喜欢、保留，再从手记导出 JSON。检查器只读本地文件，用 Python 3.9+ 标准库。它不会改配方、写回快照或执行意见里的文字。

## 给接手的 Agent

在项目根运行。下例使用已经生成的莓铃湾和浏览器示范手记。实际使用时把 feedback 换成自己导出的文件。

```sh
story=out/tide/story.json
feedback=out/journey/probe/example-notes.json
python3 scripts/journey/check_notes.py "$story" --to s4
python3 scripts/journey/check_notes.py "$story" "$feedback" --to s4
python3 scripts/journey/check_notes.py "$story" "$feedback" --pack out/tide/s4/pack.json
```

第一条检查省略手记，直接返回空的 notes。第二条按稿次核对，省略 `--to` 默认用末稿。最后一条可以把路径换成还没加入回顾的候选 pack。普通 pack 不含项目名，传 `--pack` 时请选同一项目导出的文件。没有手记时的成功只表示没有保留条件。

读标准输出的一行 JSON。返回码 0 表示现有保留条件通过，1 表示有冲突或输入无效。每条结果的 index 从 0 开始，对应原手记的 notes 数组，可回查原相机。stage、zone 和 id 定位原对象。point 是原稿中的世界坐标，单位为米。

| 状态 | 如何处理 |
| --- | --- |
| hint | 喜欢、文字意见和建造位置提供线索。即使对象有变也可继续。结合原视角和周围空间解释意图，例如点击草地想建咖啡馆时，先查路口和可用地面。 |
| kept | 这条 keep 对应的实例和子树通过检查。 |
| blocked | 候选违反了明确的 keep。看 changes 中每类变化的首个 ID，保留旧稿，调整候选后再查。 |
| invalid | 原稿身份、对象、点位或格式无法核对。先找回匹配的手记与原稿，避免直接修改 revision 或套用同名实例。 |

跨项目或整份输入损坏时，顶层 error 给出原因。每条手记按自己的 stage 定位，顶层 stage 仅记录导出时所在稿次。revision 覆盖原 pack 清单和清单列出的全部网格文件。只改一个顶点颜色或重新排版 JSON 都会使原手记过期。请保留原始清单和 meshes 目录，在新目录生成候选。

计算时先分别对每份文件的原始字节取 SHA-256。依次拼接 ASCII 标记 `forge.journey.pack.v2`、一个零字节、清单的 32 字节摘要和按网格键升序排列的各份 32 字节摘要，再取 SHA-256 的小写十六进制串。旧版仅覆盖清单的手记会报告过期。请在保留的原稿上重建回顾页，复核旧意见后重新标记和导出。

## 检查范围

- 点位与原稿网格的世界包围盒核对，留 1 毫米误差。没有重新投射射线或检查遮挡。回顾页点到哪个可绘制实例，keep 就从它开始沿 parent 保护子树，不会自动保护整座建筑或相邻实例。
- `missing`、`added`、`removed` 指出目标缺失和子树增删。`zone`、`zoneTransform`、`ancestor`、`transform` 检查分区、父链、平移、旋转和缩放。移动父件再反向移动子件也会报告。
- 核对资产和材质键、实际材质值、网格有无，以及两侧网格文件中的 positions、indices、normals、colors。相同网格键仍读取两份文件。仅更换网格键且数据相同可以通过。重新排列顶点或改变局部坐标系，即使视觉近似也会报告。
- 只比较回顾页能读取的本地模型。未检查配方中尚未影响展示的参数、宿主着色器、光照、遮挡或可通行性。版本核对可以发现原网格被覆盖，无法凭手记恢复旧几何。

## 最短复验

```sh
export PATH="$HOME/.moon/bin:$PATH"
python3 scripts/journey/test_notes.py
python3 scripts/journey/test_notes.py out/tide/story.json
```

第一条测试在临时目录用真实 CLI 生成旋转分区中的两个箱子，验证无意见、新增无关物件、错项目、旧版本不匹配、子树变化、材质与同名网格改动。另有一例保持清单不动，只改原稿网格中一个颜色值，即便拿原稿与自身比较也会拒绝旧手记，恢复原文件后再次通过。第二条另测莓铃湾。由第三稿到第四稿，保留灯塔透镜通过，喜欢路口的香樟允许修剪，明确保留同一棵树会报告 blocked。测试刻意构造这条冲突，最后打印的 JSON 中 ok 为 false，测试进程本身应成功。
