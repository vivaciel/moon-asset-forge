# MoonAssetForge 结构与改稿入口

本版的职责边界、开发范围和统一验收见[首版交付架构与开发任务书](delivery-v2.md)。本页说明已有用法，开发契约中的待实现项以实际测试结果为准。

先按[接手速查](quick.md)确定下一次重建从哪份输入开始。脚本生成的林地、手写的小物件和跨区道路可以共用同一批资产与编辑工具，修改需要留在各自的创作源里。

## 选择最小入口

| 作者已经有的东西 | 可以直接交给工具的工作 | 下一次重建要保留什么 |
| --- | --- | --- |
| 一个模型或一小组物件 | 用 [search](search.md) 找部件、预设和版本。单件摆放、组合和[局部精修](focus.md)可直接用普通配方 | 配方、项目引用、样式和需要的算法版本 |
| 自己写的地形、散布或规划脚本 | 每个位置给稳定键和姿态，填进 [slots](slots.md)。沿用混排、跟随、单件编辑和导出 | 脚本、输入数据、键的含义、需要保留的例外 |
| 一条跨区路径或一批世界坐标 | 给 [world-plan](world-plan.md) 全局规则或点位和分区范围。按全程生成位置，再在各区展开部件 | 全局计划的源文件或生成它的脚本，以及全局编辑 |
| 手工维护的分区和模板 | 用 [world](world.md) 生成全图布局或单区结果，按区查询、出包和改稿 | 世界清单、各区模板、区域例外和样式 |

单件工作不需要分区。只需要点位时可直接调用 [Entry::plan](variation.md)。单独改一个子件可以用实例编辑。用 [borrow](handoff.md) 把外观借给当前选择，用 [adopt](adopt.md) 让今后新增的位置也沿用同一精修版本。

## 从位置到实物

```mermaid
flowchart TD
  Rule["规则与空间"] --> Plan["带键的位置与姿态"]
  Input["作者脚本或自定义算法"] --> Plan
  Plan --> Local["普通场景或组合"]
  Plan --> Split["按世界坐标分区"]
  Split --> Zone["分区模板与区内例外"]
  Existing["原有世界清单"] --> Zone
  Catalog["项目资产、算法和收录版本"] --> Build["实例展开与校验"]
  Local --> Build
  Zone --> Build
  Build --> Layout["布局、查询与变化检查"]
  Build --> Draw["按需生成几何"]
  Draw --> Pack["OBJ 或实时资源包"]
  Pack --> View["观察器与宿主"]
  View --> Edit["选择、预览、核对和改稿副本"]
  Layout --> Edit
  Edit -->|明确采用| Accepted["已采用的完整世界清单"]
  Accepted --> Preserve["world-preserve 按字段合并"]
  Accepted -->|脚本重建前| Snapshot["world-preserve --snapshot"]
  Snapshot -->|--from| Preserve
  Preserve -->|核验通过| Next["下一版计划 plan.json"]
```

普通场景可以直接放单件。全局计划的顶层接受 `rule`、`slots` 和 `follow`，单件可用只有一个位置的 `slots`。[follow](layers.md) 引用同级中已定义的一批位置，继承位置键，独立设置资产和局部变换。分区时主层和跟随层归同一区，实际占地仍须通过边界检查。

全局计划把每个主位置分给一个区，再用区变换的逆变换求局部姿态。生成的世界沿用普通分区读取流程。区内先核验可重放的布局，再按需要出 [pack](pack.md) 或 OBJ。两个区共享的边界正好压在位置上、无所属区或声明的占地越界时，需要作者调整区界或位置。

## 改动应该写在哪里

| 文件或记录 | 作用 | 保存精修时的注意事项 |
| --- | --- | --- |
| 原始计划、脚本、项目定义 | 决定长期生成方式 | 选择一处维护，避免脚本下次覆盖手改的生成物 |
| [`record.json`](accept.md) | 用 accept 采用试改后留存各轮字段和样式 | 用 guide 查当前输入与选择。用 rebuild 合到下一版普通配方或全局计划 |
| `plan.json` | 本次规划输入的快照，可另存为下一稿的起点 | 对世界副本的改动不会自动同步到快照或脚本 |
| `world.json` 与 `zones/*.json` | 可单独继续编辑的分区世界 | 如果继续按全局计划重建，需将采用的例外带回全局输入 |
| `slots.json` | 查询位置键、资产、种子与所属区 | 仅供追溯。给下一轮脚本输入点位时按 slots 的输入格式编写 |
| 布局、网格、资源包和观察结果 | 用于检查、预览和宿主渲染 | 规划新稿时写到新目录。保留原稿、输入和需要对照的机位 |

用 [accept](accept.md) 采用全局计划的试改时，新目录同时生成含精修的计划和世界。已有单独的世界副本时，按下面的流程保留。

例如，给坐垫 `chairs/landing107/seat` 改色后，保留基线和**已采用的完整世界清单**。`focus-apply` 返回的 `edits` 只有本轮增量，直接替换整条编辑会丢掉前轮倒角。

- 手写的 `world-plan` 计划用 [`forge world-preserve BASE ADOPTED NEXT-PLAN NEW`](preserve.md) 合并普通 `edits`。
- 脚本每次从零生成时，采用时先用 `forge world-preserve BASE ADOPTED --snapshot FILE` 保存快照。脚本生成新计划后，用 `forge world-preserve --from FILE NEXT-PLAN NEW` 按轮次重放，每轮以上一轮输出的计划为输入。

重建命令成功且 `ok`、`complete` 都为真后，再从 `NEW/plan.json` 继续。冲突查 `NEW/report.json`。换件、模板和独立样式需另核。要把这把椅子带到其他项目，见[世界实物收录](world-keep.md)。

## 换区和改稿时先看什么

**实例路径与所属区要分开看。** 在上面的椅子中，`chairs` 是摆位 ID，`landing107` 是作者赋予位置的键，`seat` 是子件路径。若点位来自脚本，用稳定的业务标识，避免用筛选后的序号。全局计划生成的模板使用 `seedScope:"shared"` 保持计划种子。移动分界线可以只改变所属区，`world-find` 仍要用新区键查询。原有普通模板默认按区派生种子。改步距或起点时，即使路径没变，同一编号也可能到了别处。

| 问题 | 检查与判断 |
| --- | --- |
| 共享预设改一个字段会影响谁 | 用 [world-impact](world.md) 先试算。默认还会对照 OBJ，只看布局可用 `--layout` |
| 两稿中的普通精修是否还在原处 | 用 [world-audit](drift.md) 比较两份世界清单。要求进程成功退出且 `ok`、`complete` 都为真。它按区键和路径匹配，跨区迁移可报告旧区 `missing` 并列出新区候选。只有允许本稿的所有编辑随各自原对象移动时才用 `--follow` |
| 玩家从这个机位能看到目标吗 | 用 [observe 或 sightline](observation.md#判断是否漏载了可能挡住目标的区) 传入同稿清单和观察目标。检查 `complete` 和 `coverage.status`，若为 `missing` 按 `coverage.load` 补包并连同原包复跑，`unknown` 时先查原因。达到 `covered` 后再核对投影、遮挡和可见像素 |

两稿 CLI 共用当前项目目录和编译版本。改共享依赖前分开保留原稿与模板，必要时分别冻结。审计通过仍可能有 `modified` 或受影响的区，例如保留了颜色字段但换了颜色。要保护具体外观，还需查看参数和同机位结果。视线检查仅覆盖清单内可能挡住指定目标的分区。

## 维护者从哪里改

| 职责 | 入口 |
| --- | --- |
| 算法契约、部件与登记 | [registry.mbt](../registry.mbt)、[parts.mbt](../parts.mbt) 定义公共契约。[library](../library/) 放算法，[project/catalog.mbt](../project/catalog.mbt) 装配目录，[project](../project/) 存放项目定义与扩展 |
| 引用、位置与实例 | [project.mbt](../recipe/project.mbt) 展开引用，[layout.mbt](../recipe/layout.mbt) 和 [slots.mbt](../recipe/slots.mbt) 处理布局与点位，[scene.mbt](../recipe/scene.mbt) 的 `assemble` 让普通组合与规划共用装配逻辑 |
| 划区、构建与审计 | [Project::world_plan](../recipe/world_plan.mbt) 按主位置划区，再逐区核对世界姿态和局部姿态的构建结果。快照复用实际区界、[路面接触](../library/land/contacts.mbt)和[批次依赖](../recipe/topology.mbt)写出 topology.json。[Zone::build](../recipe/world.mbt) 构建单区，[World::audit](../recipe/audit.mbt) 比较两稿 |
| 文件、宿主与观察 | [cmd/forge](../cmd/forge/) 负责命令和文件读写。[资源包](pack.md) 交给宿主使用。[zone_coverage.py](../scripts/zone_coverage.py) 为 [observe](../scripts/observe.py) 和 [sightline](../scripts/sightline.py) 判断分区覆盖。改分区变换时同步核对 MoonBit 与 Python 的矩形计算 |

[规划预算](world-plan.md#预算与复测)按层检查。单次布局或一批外部点位最多 20,000 个位置，整份规划最多 200,000 个顶层根实例（含跟随层）和 4,096 个区，每区最多展开 20,000 个节点。建网格、宿主内存、加载时间和帧率要另外测量。
