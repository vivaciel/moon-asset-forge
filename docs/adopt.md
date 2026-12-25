# 把精修版本用在一条规则上

已有目标借一次外观用 [borrow](handoff.md)，以后新增的位置也要采用这一版用 `adopt`。两者均写入新目录，保留输入文件。命令中的 `--rule` 传摆位的 id，例如 chairs，算法名用在配方的 rule 字段里。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
d=$(mktemp -d)
"$forge" search 海蓝坐垫
"$forge" shelf sea-seat@1
cat > "$d/line.json" <<'JSON'
{"format":1,"seed":42,
 "assets":[{"id":"chair","ref":"cafe:coralChair@1"}],
 "spaces":[{"id":"bank","points":[[0,0,0],[12,0,0]]}],
 "scene":[{"id":"chairs","asset":"chair","rule":"studio/along@1",
           "space":"bank","params":{"start":0.5,"spacing":1}}]}
JSON
"$forge" adopt sea-seat@1 "$d/line.json" "$d/blue" --rule chairs
"$forge" locate "$d/blue/result.json" --id chairs/mark2/seat --save "$d/pick.json"
"$forge" try-edit "$d/pick.json" '{"color":[224,173,51]}' "$d/yellow"
"$forge" focus-apply "$d/yellow"
"$forge" check-edit "$d/yellow" "$d/blue/pack.json"
```

把 yellow/result.json 另存一份，改 bank 终点为 `[16,0,0]`，重新运行 `pack`。已有的黄色例外保留，新位置按默认值生成蓝色。缩短到 2 米会让 mark2 失效，须明确处理相应的编辑。要继续试改或带走蓝色坐垫，照旧用 `locate --save` 再 `try-edit` 或 `keep`。SDK 内部件仍需收录所属配方调用。

## 导入边界

- `adopt NAME@VERSION FILE NEW --rule ID [--style FILE]` 读取确切版本并核验收录证明。只切换一条已生成实例的顶层单资产规则或 [slots](slots.md) 摆位。混排、空批次、冲突的摆位覆盖、目标被 refine 换掉、改变现有槽位或放不下会拒绝。保持原有间距、姿态、路径与随机分支。当前例外按 ID 和资产校验，根实例的资产保护随目标一起更新。局部节点变化和网格变化看 NEW/report.json。不会判断相互碰撞和可见性。
- 收录依赖及 `adopted:名称@版本` 复制到新配方，只共享内容相同的定义。已有同名不同内容会报错。根的输入并入 params，子件精修写一次相对路径 `childDefaults`。执行时先用配方摆位和继承参数，再用从内到外的子件默认值，最后是本实例 edits。子件不存在或资产不符会报错。唯一命中会分别显示 placement、childDefaults、edit 与最终 params。路径键的业务含义由规则作者维护。
- 以后重建无需 shelf。原配方内其他 ref 仍是活引用，需要完全脱离原项目文件时用 freeze。仍须有对应版本的 MoonBit 实现。导入会在收录种子下比较局部姿态、参数和真实网格，检查当前实例的结构与生效材质。新位置使用自己的种子，随机造型可能不同。
- 指定非空样式时继续使用 NEW/style.json。材质槽、来源或资产绑定必须能在不靠绝对 paths 的情况下重现收录材质。缺少材质、同名异值、仅按旧路径特调或外部模型无法校验时拒绝。保留现有样式时，新位置若碰到原有的绝对 paths，仍按通常优先级生效。样式文件与配方分开保管。
- SDK 用 `@recipe.Kept::open(record, book)` 后调用 `item.adopt(project, raw, rule, book, style~)`。传入带版本 ID 的完整收录记录。返回与 place 一致的 Reuse 结构。

## 实测

`python3 scripts/adopt_test.py` 可在临时项目复跑。加 `--keep 新目录` 保留输入、OBJ、布局、pack、例外、冻结重载与拒绝日志。12 米时一次借用和采用默认值的 OBJ 逐字节相同。延长至 16 米，一次借用得到 12 蓝 4 红。采用默认值后加一把黄椅得到 15 蓝 1 黄，含独立摆位的原有 156 条记录不变。另一组实验把含子件精修的旅行箱从 2 件排到 3 件，逐件核对参数、网格和材质，再单改一颗扣。只靠路径给一颗扣改材质的版本在导入时被拒绝。
