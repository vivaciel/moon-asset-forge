# 把精修用到指定位置

## 只带本次修改

在项目根构建原生 CLI，按[四步改色](discovery.md#四步改色)采用并核验看海桌的蓝坐面。以下沿用该例的 `$d/work`。每次输出选新路径，所有相对文件名都从同一个项目根解释。

```sh
forge=_build/native/debug/build/cmd/forge/forge.exe
for name in 看海 向阳; do
  "$forge" locate "$d/work/result.json" 左椅 --in "${name}的双人桌" \
    --labels out/tide/story.json --save "$d/$name.json"
done
"$forge" take "$d/看海.json" "$d/blue.json" --work "$d/work"
"$forge" reuse "$d/blue.json" "$d/one" --style out/tide/s4/style.json --to "$d/向阳.json"
```

- `locate` 的 `edited` 指该节点。唯一命中有子件时另看顶层的 `descendantEdits`。本例椅子自身没有覆盖，后代有一处。
- `take PICK INTENT --work WORK` 重新执行工作集校验，要求选择来自与采用结果一致的配方，主动写入都在所选子树内。只取该轮 edit.json 的非空字段，保留相对路径，根为 `.`。灯柱改高后套环和灯罩可以跟随，但不会多写它们。省略 `--work` 取现状中该子树全部显式 edits，含旧例外，不含定义、摆位默认值和自动跟随。
- 记录内的 `edit` 可改值或删减，保留其余来源信息。再次使用时会重查来源、标签、工作集和所选目标。需要保留原文件。无此轮改动的跨稿重放仍可用 `reapply`，另存定义用 `collect`。
- `reuse INTENT NEW [--style FILE] [--file FILE] --to PICK...` 一次接收多个选择。已知准确路径时换成 `--ids ID...`，直接在当前版本查找，不具备旧选择快照的防过期能力。默认接收方在来源配方内，`--file` 可指定保留了相同来源上下文的新稿，例如上次的 NEW/result.json。分区、替换资产和嵌套 rules 修改请继续用原精修入口。
- 按真实父链、相对路径和每个生成器版本检查整个子树。登记别名可不同。目标不能重叠或包含来源。失效选择、缺失根、非法记录整体拒绝。已有独立覆盖和拟改字段冲突时整件留出，其他兼容项继续。检查不自动扩大到目标之外。组合重建、预算、占地、局部重放或整包核对失败时不采用。共享定义、原工作集和原稿均保留。
- `applied` 是加入候选的件数，`same` 已具有这些值，`conflicts` 保留未动，`unchecked` 是未检查目标数。看 `uncheckedAspects` 区分参数、外观与视野。摘要最多列六件，余数见 `omitted`。完整目标和原因见 NEW/report.json。仅有改动时才写 NEW/result.json 和 NEW/pack.json。接受时从这个配方副本继续编辑即可。参数模式不保证与来源外观相同，视野仍用 observe。

### 复测

已有第四稿、标签、样式和原生 CLI 时运行以下命令。干净归档先执行 `python3 studies/tide/make.py`，它会刷新 out/tide。

```sh
python3 scripts/reuse_test.py
python3 scripts/reuse_town.py out/reuse-town
```

脚本从四步改色重新开始。其后只需两个中文地点和“左椅”，手填实例 ID 数为零。两次定位可并行，再提取、预演，共四条命令，按三次决策安排。本地一次实测依次返回 566、562、229、633 个 UTF-8 字节，路径长度会影响数字。坐面变蓝，靠背仍为原色，另 3,532 行相同。具体输入和返回文本见 steps.json。

定位及记录校验会重建布局，工作集校验另有局部绘制。每次有改动的批次在内存各打一次原包与候选包，落盘一个完整包，并核验实际文件。每件还会在局部重放。测试在计数外另从副本打包，逐字节复核清单和原型。咖啡馆实测两件改色、一件同值、一件保留旧色，重复使用同一记录时三件同值、一件冲突。小院一次指定 94 组旋转双砖，只改 94 条，另外 1,772 行相同，各自随机细节仍有差异。
