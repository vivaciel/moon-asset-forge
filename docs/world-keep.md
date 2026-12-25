# 把世界里的精修交给下一位作者

从已采用的 **世界清单** 定位。全局计划先用 [world-plan](world-plan.md) 生成。单读区模板会漏掉区内换件、配色和种子。下面的例子复制已有电车街清单和模板，保留其他 23 区。两条 `keep` 会在当前项目的 `shelf/` 增加显式版本，重跑时换新名称。

```sh
moon build --target native --debug
f=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
d=$(mktemp -d out/store.XXXXXX)
cp worlds/district/world.json worlds/district/block.json "$d/"
key=shops/r0c1/front/shopSign
"$f" locate "$d/world.json" --zone east0 --id "$key" --save "$d/start"
"$f" try-edit "$d/start" '{"color":[12,34,137],"bevel":0.05,"segments":3}' "$d/blue"
"$f" focus-apply "$d/blue" "$d/blue.json"
"$f" locate "$d/blue.json" --zone east0 --id "$key" --save "$d/blue-pick"
"$f" try-edit "$d/blue-pick" '{"color":[190,41,12]}' "$d/red"
"$f" focus-apply "$d/red" "$d/red.json"

"$f" locate "$d/red.json" --zone east0 --id "$key" --save "$d/red-pick"
"$f" keep "$d/red-pick" red-sign@1
"$f" take "$d/red-pick" "$d/round" --work "$d/red"
"$f" keep "$d/round" red-sign@2
```

| 需要什么 | 入口 | 实际带走的内容 |
| --- | --- | --- |
| 实物 | `keep PICK 名称@版本` | 可重放的完整外观。用 `borrow --edit` 借其显式例外，本例是颜色、倒角和细分 |
| 这轮改动 | `take PICK INTENT --work WORK` 后 `keep INTENT 名称@版本` | 完整外观仍可放置，`borrow --edit` 只取 WORK 主动写入的相对字段，本例只有红色 |
| 留在当前版本试一批 | `take PICK INTENT` 或加 `--look` | 前者取子树全部显式例外，后者取生效外观。INTENT 依赖旧文件，使用时重查来源和选择 |

有样式时把 `--style FILE` 传给 `keep` 和区内复用命令。按材质定位的选择已绑定样式，自动沿用，另传不同内容会拒绝。其余情况省略使用默认材质。收录前按全区打包，从父级继承和路径绑定解析实际材质，再重放选中的配方调用、对比参数、局部变换、原型内容和材质。新件根的摆放和种子由新配方决定。[SDK 子件](handoff.md#只带走一个-sdk-子件)可经独立重放和装配接口验证后单独收录。无法重放的随机细节或外部替换仍拒绝。发生换件时可收录能独立重放的实际调用，`--work` 只提取参数编辑。

## 在同区试一批

```sh
"$f" locate "$d/red.json" 招牌 --zone east0 --limit 1 --save-set "$d/signs"
"$f" reuse "$d/round" "$d/color" --set "$d/signs"
"$f" borrow red-sign@1 "$d/red.json" "$d/full" --zone east0 --copy "$d/full.json" --set "$d/signs"
```

- 限单区。集合保存全部命中，复查清单、区键、原始模板、展开定义、布局、名称和筛选条件。可单用 `locate WORLD --check-set SET`。也可换成 `--to PICK...` 或 `--ids 区内路径...`。直接列路径没有旧选择校验。
- `reuse` 从 INTENT 取区键，排除集合中的来源。上例实测全区 930 行，只改另外 3 块招牌的颜色。跨区请先收录，再用 `borrow` 显式指定目标区。后者从独立版本取值，检查所有目标，上例应用 3 件，1 件已相同。
- 检查 `applied`、`same`、`conflicts`、`unchecked` 和完整 `report`。只在确有可用改动时生成 `copy`。沿用 focus 的同目录约束，默认写 `原名.reuse.json`，可用 `--copy 新世界.json` 指定。修改涉及模板已有例外时仅为目标区生成 `templateCopy`。其余区域继续引用原模板。报告目录保留该区完整包。若返回 `style`，后续为**该区**使用新样式，其余区沿用原样式，避免同名路径串区。
- `copy` 仍沿用项目活引用。可携带的是 `shelf/名称@版本.json` 和所需编译实现。新项目仅放收录版本即可 [search、place、borrow、adopt](handoff.md)。`place` 还能给[全局计划](handoff.md#给全局计划添加一件)加一件。`adopt` 面向普通配方，适用范围及样式限制见[规则默认值](adopt.md)。

## SDK 与复验

`Zone::build` 得到生效场景。向 `Project::keep` 传该场景、原始区模板和展开模板。参数写入用 `Scene::take`。批量用 `Scene::reuse`，传同样的模板和 `world=(清单 JSON, 区键, 新清单文件名)`，返回清单副本和可选的 `fork` 文件名、模板。主机负责用新路径保存。世界副本与单件工具共用 `revise_zone`，打包及局部预演共用普通配方的检查。

构建原生 CLI 后运行 `python3 scripts/world_keep_test.py --keep out/world-keep`。临时输入引用原有招牌和旅行箱。普通模板是米色，世界中的实物是红色、倒角 0.05、细分 3。另一项实测包含模板父件配色、区内子件配色和玉扣路径材质。原项目移走后，空项目只拿收录文件重放，核对 32 份子件网格、层级和生效材质，另验 4 件批量复用后只改其中一件。过期集合、跨区同名选择、模板分叉、外部资源及局部冲突均有回归。
