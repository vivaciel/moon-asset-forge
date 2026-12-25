# 采用一次试改，接着改或重建

从项目根运行 `forge guide`。已有试稿用 `guide WORK` 查来源。已有采用目录用 `guide NEW` 或 `guide NEW/record.json` 查源、当前副本、轮次、最后目标、选择、包与重建命令。这里核对记录本身的完整性与顺序，文件路径按原工作目录解释。要查实际输入和包需运行采用或重建。

## 从一只锁扣开始

在含示例和项目库的目录运行，输出路径与收录版本需空闲。保留原稿和原始包。

```sh
forge locate examples/luggage.json --id pair/r0c1/boss --save boss
forge pack examples/luggage.json original worlds/lacquer.json
forge try-edit boss '{"sides":48}' trial
forge guide trial
forge accept trial original/pack.json one --style worlds/lacquer.json
forge guide one/record.json
forge keep one/pick.json clasp@1
forge try-edit one/pick.json '{"sides":20}' second
forge accept second one/pack.json two
forge rebuild two/record.json examples/luggage.json fresh
forge rebuild two/record.json two/result.json same
```

- `accept WORK ORIGINAL_PACK NEW [--style FILE] [--after RECORD]` 重新解析来源、试改和预览，核对真实原包及每份网格，再比较写出的采用结果。原包有样式时传同一文件，选择已绑定样式时沿用它。新选择指向生效副本，可直接再试、[收录](handoff.md)或用 `take PICK INTENT --work WORK` 提取这一轮。
- 普通配方继续用 `result.json`。对 [world-plan](world-plan.md) 生成的世界，用原目标区的包，采用目录同时写出含例外的 `plan.json` 与可查询的 `world.json`。在这个世界上定位下一项。保留整个采用目录，工具会自动续接相邻记录，可用 `--after` 显式核对上一版。用更早的副本和选择可另开分支。只复制一份配方到别处可能丢失历史。
- `record.json` 最后写入，内含按顺序连接的各轮快照和样式。只需传这份记录和新输入给另一个进程。新输入仍需可解析的当前项目库与编译实现。工具不运行生成脚本。摘要校验用于发现损坏或混轮，不认证作者。
- `rebuild RECORD NEXT_INPUT NEW` 接受普通配方或全局计划。多轮时按每个实例的每个字段分别查当前满足的最后一次写入，核对绑定、父链、种子、姿态、显式覆盖和生效值。已是最终值的字段会跳过历史写入，其他件或其他区可以从零开始。详见报告逐轮的 `matched`，`matchedRounds` 只计从开头连续完全覆盖的轮次。剩余变更逐轮三方合并，允许无关字段同时变化，最终重新解析核对所有保留字段。数组作为整个字段比较。新值与基线、采用值都不同会报冲突，无法从相同值区分作者意图。
- 只在 `ok`、`complete` 均为真且返回 `record` 后推进。存在冲突时查看 `report.json` 的轮次、字段和验证结果，候选可含安全的部分修改，不能直接续接。校验失败还可能直接报错，保留上一版。不要只看进程退出码或 `verifiedFields`。

## 范围与复验

本入口针对普通参数 edits。换件、模板改写、手写分区和样式迁移仍应单独核对，已有 [world-preserve](preserve.md)、focus-apply、check-edit 和整项 reapply 可继续使用。快照只证明相关字段和结构，未冻结整套项目库。重建会核对受影响各区字段，生成实包和新选择只针对最后目标所在区。遮挡与接触另做[观察和装配检查](inspection.md)。

运行 `python3 scripts/accept_test.py`。复测包括旧颜色和新截面共存、65 项不变、红色或关平滑两条分支、另一个工作目录从零恢复、已有中间稿与最终稿、外部改值、改包和缺轮。
