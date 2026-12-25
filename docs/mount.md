# 沿实际造型挂接部件

先用 `forge mount` 看可运行短卡，交接用[构造方法](methods.md)。以下命令在项目根用 native 版 forge。先运行 `moon build --target native --debug`，将工具仓库的 `_build/native/debug/build/cmd/forge` 加入 PATH 时请用可执行文件名 forge.exe，或令 forge 指向这个文件。

```sh
f=_build/native/debug/build/cmd/forge/forge.exe
d=$(mktemp -d)
"$f" search 枝条
"$f" mount --example > "$d/sample.json"
"$f" frames "$d/sample.json" spine 0.4 0.8
"$f" build "$d/sample.json" "$d/model"
"$f" find "$d/sample.json" --id fin
```

把下面一行放在普通配方的 scene 或组合的 children 里。spine 是同层的一个独立实例，使用 [扫掠](sweep.md) 或自己提供路径姿态的部件。tip 可以是任意已登记资产、项目引用或组合。改路径只需改 spine 使用的那一份参数。调整数组顺序不改变 ID。

```json
{"id":"fin","asset":"tip","mount":"spine","at":0.4,"orient":"path","offset":[0,0.05,0],"lift":0.02}
```

- at 在 0 到 1 之间，按实际采样中心线弧长。先解析未挂接的兄弟及其 edits，再放置挂件。挂件不能互相挂接。要在世界里重复，可将整组放进声明了占地的组合再用排布规则。挂件自身是可独立编辑的实例，不接受 position、slots 或 rule。
- 默认 upright 沿共同父件的 +Y 直立。path 将局部 X、Y、Z 对准截面 U、V、前进方向。offset 在这三个轴上偏移，lift 另沿共同父件 +Y 移动。两种偏移及部件尺寸都随导向件缩放。再应用挂件自身 yaw、pitch、scale。父组的旋转缩放作用于整体。默认对齐部件锚点。
- 悬挂用 `{"id":"post","asset":"tip","mount":"spine","at":0.9,"pin":"top"}`。先按原规则算出含 offset 和 lift 的目标，再把挂件局部顶面中心对齐到那里。替换高度只改资产，旧稿若用 lift 补偿高度，切换时移除这段补偿，保留设计间隙。
- top 取已解析占地的矩形高度或圆柱高度，沿挂件自身 +Y，计入旋转缩放。占地从底面中心锚点量起，原生模型和组合的 anchor 只扣一次。仅有半径时拒绝。顶面指声明包围体，空心、凹陷或外部模型不保证实体接触。组合按调整后的位置验界。不能在同一顶层挂件上叠加 refine。pin 参与重放绑定检查，切换挂点需重新选取精修。
- frames 一次查 1 到 2048 个比例。local 在导向件锚点坐标系中，已计入底面中心。u、v、tangent 同属此局部坐标系。world 包含配方父链。外部脚本可直接给 world 增加 key 写入顶层 slots。截面站点上取真实环，环间按折线插值中心，切线归一插值并平行传输。未推断任意表面的接触、碰撞或无缝连接。
- MoonBit 可用 `part.frame(0.4)` 和 `scene.frames("spine", [0.4])`。自写组件用 `call.part(bounds, guide=fraction => ...)` 提供锚点坐标系下的 Transform。旧 start、end 插口语义不变。测试见 tests/sweep_test.mbt 和 `python3 scripts/mount_test.py`。

## 一条声明挂一批

把单点的 at 换成 stations。以下两行各自可替换示例里的 fin，scene 与组合 children 通用。

```json
{"id":"ribs","asset":"tip","mount":"spine","orient":"path","stations":{"count":12,"from":0.1,"to":0.9}}
```

```json
{"id":"ribs","asset":"tip","mount":"spine","pin":"top","stations":[{"key":"left","at":0.12},{"key":"main","at":0.51}]}
```

- count 为 1 到 20000 的整数，仍受实例总预算约束。默认区间 [0,1]，含两端，单点取中点，多点区间严格递增。等距按实际折线弧长比例，键由 s 加实际浮点比例生成，例如三点为 s0、s0.5、s1。用 `locate FILE --batch ribs` 取准确键，不要手算小数。改变数量后不再命中同一比例的原键会失效。
- 需要自己算比例或长期精修时，用非空命名数组，每项一个不重复的 key 和 0 到 1 的 at。允许不同键共用比例。不可用斜杠、反斜杠、空白键、点或双点。用 `locate FILE --id ribs/main --save PICK` 选取，组合路径例如 rig/ribs/main/cap。find 精查挂件根的 mount。只改一件用 edits 或 try-edit。插入、重排其他键保持原有种子。
- 两种形式均可配 pin、offset、lift 和嵌套组合。单个导向件仍须是同层独立实例。用于全局计划时把整组封装为带尺寸的组合，再按规则或 slots 放置。改名、改比例或换宿主时先在新源上 rebuild 检查，旧记录不按相邻位置匹配。直接编辑源文件的显式 edits 仍按所写 ID 生效。
- `python3 scripts/delivery_test.py` 对照逐件写法与批量 OBJ，另测移位、缺键和跨项目重算。自定义导向件见 tests/sweep_test.mbt。

## 一次构建对齐真实起点

在示例里把 spine 改成下面这行，无需预查 frames。省略 align 仍用原来的底面锚点。

```json
{"id":"spine","asset":"curve","align":"start","position":[1,2,3],"yaw":31,"pitch":11,"scale":1.3}
```

此时 position 指定实际起点。先将局部路径相对起点旋转、等比缩放，再平移到指定位置。想按原坐标造型就把 position 填成 path 的第一点，省略旋转和缩放。组内与其他子件一样先扣除组合 anchor，再应用父链。挂件和插口随导向件移动。find 的 worldPosition 仍是模型锚点，实际起点查 `frames FILE ID 0`。

只用于提供路径姿态的独立导向件。组合按最终放置核验边界，超限拒绝。该件自身不能再套用 refine 或同时使用 mount、rule、slots、follow。改导向路径可走下方随动流程，改作者指定的起点仍会报告冲突。

## 让已采用的细节跟随重新造型

普通配方使用 [accept](accept.md) 留存参数。以下命令可在 `python3 scripts/mount_test.py --keep DIR` 生成的 DIR 里复核，f 使用工具的绝对路径。

```sh
"$f" rebuild two/record.json regen.json follow --follow-mount
"$f" find follow/result.json --id rig/fin/cap
```

默认 rebuild 和 reapply 仍检查原位。--follow-mount 只放行同名挂件随导向曲线发生的刚体运动。会重新解析整份普通配方，比较导向实例路径、资产、实现、可见的项目版本、种子、装配比例、朝向、偏移、挂件与下级实现、下级相对姿态及外层父链。可调路径和采样，重排或增删同层其他挂件。改宿主即使位置相同也会冲突。改 at 或 offset 需另行确认，原已有字段仍做三方合并。只在 ok 与 complete 均为真时接着改，旧稿和原始轮次保留，新记录另存随动基线。没有挂接证据的记录不自动放行。

单条命令只处理普通配方的命名挂接，未支持世界区划随动、宿主整体改摆或任意重命名。可对改前、精修后和重生成的包用 [observe](observation.md) 复用 camera.json 同机位复查。
