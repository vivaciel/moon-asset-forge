# 跨场景接手

## 从项目找上一位作者的成果

在项目根执行。只知道“海蓝坐垫”即可开始，不需要旧聊天、旧场景或 out 目录。

```sh
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
"$forge" shelf 海蓝坐垫
"$forge" shelf sea-seat@1
mkdir -p out
d=$(mktemp -d out/shop.XXXXXX)
"$forge" place sea-seat@1 - "$d/shop" '{"id":"reading","position":[1,0,2],"yaw":90}'
"$forge" locate "$d/shop/result.json" 坐垫 --in 海蓝 --save "$d/pick.json"
"$forge" try-edit "$d/pick.json" '{"segments":3}' "$d/change"
"$forge" focus-apply "$d/change"
"$forge" check-edit "$d/change" "$d/shop/pack.json"
```

- `shelf` 无参数时给概览，关键词可用空格分隔，所有词都要匹配。每页最多五项，按 `nextOffset` 追加 `--offset N`。先列显式收录的 kept，再列项目目录里的 group 和 preset。后两类用 `show ID --example` 和 `ref`。只查标准能力、算法和规则仍用 `list`。查实际放置用 `locate`。
- 没有收录过的试稿不会出现在 kept 中。可按用途、标签、来源、旧实例 ID 或算法检索。搜完整收录名可看尺寸、锚点、材料、依赖及手记。搜索读项目目录与收录 JSON，不构建场景或网格。缺少索引文件看 `missing`，缺少收录依赖看 `missingCode`，使用时会实际重建校验。重名需明确选定版本，不自动选第一条。
- `place KEY FILE|- NEW [摆位JSON] [--style FILE]` 将一件放进目标配方的顶层，也可给[全局计划](#给全局计划添加一件)添加一个位置。减号表示空配方，省略摆位默认在原点，ID 为 item。可给 id、position、yaw、pitch、scale、seed。摆位参数按现有配方检查，不解算通道或碰撞。若原有目标有样式，传目标的样式。输出是独立可改的配方、实际包和报告。出现新的路径绑定时还会输出 style.json，此后与结果配方一起用；否则沿用目标原样式。原文件不动，每稿选新目录。

## 按材质找子件

用途可能描述整件和局部。查到 `match` 为 purpose 且有子件时，先核对命中的 ID。要改组合里的某个部件，可以从 `shelf` 的 materials 取得材质键。放置回包的 `partMaterials` 给出后代中实际使用的材质和数量，最多六项。把 `locate` 命令数组里的 KEY 和 PICK 换为选定键及新的选择文件名。用到新样式副本时提示已指向副本。旧版放置结果也能按相同方式查询。

以下直接用项目已有的旅行箱与样式。无需知道锁扣的内部路径。

```sh
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
d=$(mktemp -d out/clasp.XXXXXX)
"$forge" locate examples/luggage.json --under pair/r0c1 --material jade \
  --style worlds/lacquer.json --save "$d/pick.json"
"$forge" try-edit "$d/pick.json" '{"sides":16}' "$d/revise"
"$forge" focus-apply "$d/revise"
"$forge" pack examples/luggage.json "$d/original" worlds/lacquer.json
"$forge" check-edit "$d/revise" "$d/original/pack.json" worlds/lacquer.json
```

- 按材质键精确匹配，区分大小写。使用与 pack 相同的父级继承、来源、槽位、资产和路径绑定顺序。查询只读布局和样式，不生成网格。SDK 用 `Project::locate` 的请求字段 material 和可选实参 style。不会从中文名、颜色或像素猜材质。
- 多个结果即使只看一条也不保存单件。可再按 `--under`、`--id` 筛选。外部模型替换后隐藏的后代不列入结果，宿主资源本身会标出 external，不会用材质查询保存成可改目标。材质选择在使用时重查样式，变动后重新定位。
- 试改回包的 `checkStyle` 提醒核验时使用同一份样式。已有原包时省略示例中的 pack。最终查看 `changes` 中的材质键对和完整包。本例 66 条只变一条，锁扣 12 段变 16 段，前后都是 jade。局部 OBJ 和局部预览包不承担整场样式核验。

## 借给已有对象

```sh
"$forge" borrow sea-seat@1 examples/cafe.json "$d/look" --ids tables/r0c0/left tables/r1c0/left
"$forge" borrow sea-seat@1 examples/cafe.json "$d/patch" --edit --ids tables/r0c0/left tables/r1c0/left
```

第一条借用外观，第二条只借参数。验证时普通椅分别改两条和一条，靠窗椅的独立配色两次都保留。也可以把 `--ids ID...` 换成 `--to PICK...` 或 `--set SET`。使用目标的 `--style FILE` 时放在目标列表前。沿用[精修复用](reuse.md)对真实父链、生成器、联动、几何及已有覆盖的检查。无需将来源预先放进目标。目标的根摆位与种子保留，已有同字段或路径冲突的整件不动。同名材料定义不同时先显式改名，避免改变共享材质。

## 上一位作者如何留下成果

```sh
"$forge" locate examples/luggage.json --id pair/r0c1 --save "$d/case.json"
"$forge" keep "$d/case.json" jade-case@1 --style worlds/lacquer.json --about '{"purpose":"玉扣旅行箱","tags":["玉色"],"note":"保留锁扣材质"}'
```

已有唯一选择时，只要给 `keep` 选择文件和一个未用过的名称@版本。它会新建 shelf 下的一份 JSON，可单独随项目提交。名称与版本避免空白、点号和路径分隔符。旧版本不会覆盖。`--about` 还可给 origin，覆盖来源提示，适合临时工作目录。旧配方可直接 locate 后收录。带样式的物件要显式传入样式文件。按材质定位时会沿用选择所带的样式，其余情况省略只取默认外观。

也可传 `take` 生成的记录代替选择。用带 `--work` 的记录时，`borrow --edit` 只取这轮主动写入的相对修改。用普通选择或外观记录时取子树已有例外。完整外观始终来自选中实物。收录前会复验旧输入，之后只需保留新的收录文件和对应的 MoonBit 代码版本。

[已有海蓝椅](../shelf/sea-seat@1.json)来自[第四稿坐垫改色](discovery.md#四步改色)后，选左椅并用 `take --work` 保存的记录。项目内的收录是有意选择的实例。原有标准椅、项目共享定义及原场景各自保留。

## 只带走一个 SDK 子件

在原项目构建 CLI。下例只带走右箱的玉扣。用 `--about` 明确用途，覆盖车削算法的通用名称，方便另一位作者用中文检索。旧版本不会被覆盖，重复试验请改名。

```sh
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
mkdir -p out
d=$(mktemp -d out/part.XXXXXX)
"$forge" locate examples/luggage.json --id pair/r0c1/boss --save "$d/pick"
"$forge" keep "$d/pick" jade-button@1 --style worlds/lacquer.json --about '{"purpose":"玉扣","tags":["扣面"]}'
mkdir -p "$d/new/shelf"
cp shelf/jade-button@1.json "$d/new/shelf/"
(
 cd "$d/new"
 "$forge" search 玉扣
 "$forge" shelf jade-button@1
 "$forge" place jade-button@1 - pin '{"id":"pin","position":[0,1,3],"pitch":90}'
)
```

- 新项目只需显式复制选定版本到自己的 `shelf/`，使用含所需实现的 CLI 或 SDK。用 `guide` 查当前目录，`shelf 名称@版本` 查 `requires` 和 `missingCode`。本例只依赖 `forge/lathe@1.0.0`，不再读取箱子、旧样式或原项目。
- `mount` 记录原父件路径、相对父件的位姿（米、XYZW、统一缩放）、旧材质槽、局部连接点、原种子与独立重放种子。锚点见 `footprint.anchor`。只作装配参考。新根按新摆位和种子生成，需自行指定位置与方向。例如原扣面绕 X 轴旋转 90 度，上例用 pitch 恢复。旧槽 trim 的生效材质 jade 改为路径绑定，要连同 `pin/style.json` 一起使用。
- 直接 `keep PICK` 冻结该子树的生效配置，`borrow --edit` 可取现有显式编辑。只取单轮时先 `take PICK INTENT --work WORK`，再 `keep INTENT 名称@版本`。两种记录都能 `place` 完整外观。用 `borrow` 向兼容的现有对象借外观，普通配方用 [adopt](adopt.md) 让以后新增的规则成员也沿用精修。
- SDK 子件按实际算法独立重建，对照参数、层级、占地、连接点、后代姿态、局部网格字节和生效材质。父件额外添加连接点、外部资源替换或随机变化导致不一致时拒绝。可按错误中给出的拥有者路径重新 `locate` 并验证整件。

## 给全局计划添加一件

沿用上例的 CLI、目录与版本。

```sh
(
 cd "$d/new"
 "$forge" world-plan --example > plan.json
 "$forge" place jade-button@1 plan.json trial '{"id":"clasp","position":[2,0,1],"pitch":90}'
 "$forge" world-plan trial/result.json built
 "$forge" world-pack built/world.json checked west trial/style.json
 cmp trial/pack-west.json checked/pack-west.json
)
```

`place` 在计划中需要明确的世界 `position`，生成单个键为 `one` 的槽。上例新增 `clasp/one`。检查 `kind: plan`、`zone`、`impact` 和 `pack` 后再决定是否采用 `trial/result.json`。两份计划都走全程布局校验，仅对目标区打包并核验旧实例无变化。出界、重名、冲突失败时保留原稿。重建时仍需原计划依赖，目标区沿用返回的样式或传入的原样式。世界清单中的现有目标可直接用 [borrow --zone](world-keep.md)，新增位置应从生成清单的计划入手。

`python3 scripts/child_keep_test.py --keep DIR` 核对新项目只凭一个收录版本重建和再改玉扣、目标区实包一致、65 件无关对象不变，并验证含 33 节点的独立子树与拒绝反例。

## 在另一台机器上打开

仍然用 `keep` 收录、`place` 放置、`borrow` 借用。每份新收录文件保留原始清单 `proof`，另为每个不同的本地网格保存一个 `meshChecksV1` 校验值。普通打包、导出文件、缓存键和搜索结果不变。

打开时先比原始清单。不同系统的三角函数可能让顶点或法线的浮点末位不同，进而改变整个网格的文件名。遇到不同的网格键时，工具用临时副本把位置和法线分量舍入到间距为 2⁻⁴⁰ 的网格上，再比对校验值。位置以米计，法线无量纲。颜色、三角形索引和顺序仍参与原精度校验。新旧网格必须一一对应，共享关系、参数、位姿、种子、材质和其余清单字段都必须一致。通过后使用本机生成的完整精度网格，保留收录原件。

这个检查只识别落在相同舍入格内的差异。跨过舍入边界、顶点拆分方式不同或网格以外的字段改变时仍会拒绝。旧收录缺少校验值时继续严格比对原清单。需要跨平台使用旧件时，在能通过原校验的环境里用新版工具重新收录为新版本。读取带新字段的文件也需要新版工具。

## 边界与实测

- 收录只取所选配方调用的可达定义、摆放参数、子件覆盖和生效材质。实例根归一到 unit，旧位置和父件不进入新配方。冻结定义不跟随原库变更。需要保持实时引用时用原有 ref 和 collect。依赖生成器、规则及其子件代码，打开时按当前代码重建并比对清单与原型键。清单用于发现版本漂移，不认证来源。实际放置和外观复用再比对完整原型内容、局部变换及生效材料。
- 支持独立配方或[世界分区](world-keep.md)中的单个可重放调用。SDK 内部件按上述条件独立验证。宿主外部资源、随机细节或换位置后无法保持一致的结果会报错或留出。结构替换继续走原流程。新放的根使用独立资产名，子定义重名且不同会拒绝。只做参数迁移时不保证外观、遮挡或宿主显示。
- 搜索不绘制。收录会打来源包，再重放最小配方。追加要核对原包与候选包，增加材质绑定时再打一次候选包。新场景的开销不含旧场景重建。
- `python3 scripts/handoff_test.py` 在临时目录销毁旧旅行箱项目后验证新目录只凭收录文件重建。33 个节点中 32 个带网格的子件字节一致，锁扣改段数只变一条，仍为 jade。也测试了版本、材料、过期定义及例外冲突。用 `--keep out/handoff-cases` 留下证据。
- 新作者实测只预知关键词与 CLI。搜海蓝坐垫、取一个命中的版本名、放进空配方两条命令共返回 1,206 个 UTF-8 字节，加上继续定位坐面、试改、采用、核验共六条 2,709 字节。无须抄旧实例路径。见测试输出 chair-steps.json，字节数随路径变化。SDK 入口为 Project::keep、Kept::open、Kept::place 和 Scene::reuse 的 donor 参数。
