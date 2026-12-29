# 把一份模型从构造、换风格带到远近两档

AI 可以先选现成方案，改得不满意时替换某个字段、一个挂点或一段算法。三个步骤交接的都是可以检查的文件。需要单独使用时，已有配方可直接接入风格或精度步骤。

## 在本地试一次

在仓库根目录执行。每次用新目录，旧的配方和出包结果可以直接比较。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
d=$(mktemp -d out/creator.XXXXXX)

"$forge" surface --example > "$d/panel.json"
"$forge" style "$d/panel.json" curved-glaze@1 "$d/look"
"$forge" detail "$d/look/result.json" "$d/near" --style "$d/look/style.json"
"$forge" detail "$d/look/result.json" "$d/far" --style "$d/look/style.json" --level far
```

此例的[琥珀釉卡](../styles/curved-glaze@1.json)只选双向曲面，把两角起翘由 0.5 米调到 0.95 米。贴面阵列和竖直挂件跟着走。看形状用 `"$forge" build "$d/look/result.json" "$d/obj"`，看材质和重复件用 near、far 里的 pack.json 与 meshes。切回近景时从同一对源文件重出。世界目录里的各区副本可以单独出两档，使用区内坐标。要把世界变换一并交给宿主，用 [world-pack](pack.md) 并传该区的 style.json。

## 换一个 AI 仍能接着做

| 需要 | 先找现成的 | 自己改、留下来 |
| --- | --- | --- |
| [共用一张曲面](surface.md) | `search 贴面`，`show forge/surface@1` 查默认值、范围。用 `surface FILE roof 0.875 1` 查看坐标与方向 | 命名单点可替换偏移和朝向。自写 `Surface::new`，在组件里提供取样和延迟网格。[收录方法](methods.md)保存挂接、参数和所需算法版本 |
| [同一布局换造型、材质](style.md) | `search --in 资产 曲面釉`，`style curved-glaze@1`。查单件用 `style --explain DIR/report.json ID` | 改 `layers` 或[登记计算规则](../project/style.mbt)。把卡放在 `styles/名称@版本.json`。试第二种风格从原稿或 input.json 开始，沿用底表时加 `--base DIR/base.json` |
| [给两档设置成本](detail-level.md) | `search 远景`，`detail --help`。默认只限制已支持的细分字段 | 设 `budget`，按生成器、资产或路径保留与隐藏，或给 `detail_pack` 传 `choose`。策略放在 `policies/名称@版本.json`。超限默认拒绝，显式 `onExceed: "far"` 才会重试远档 |

换项目时复制需要的 methods、styles、policies 文件。若有自写算法，带上相应 MoonBit 包并登记、重新编译。外部脚本可以直接写配方、卡片和策略，仍走同一套校验。接到带格式标记的卡片、风格目录或其中一个分区，用 `guide --short PATH` 取下一步。风格输出的 result.json 会把已经应用的造型作为精修字段保留，叠用另一张卡前要选对输入。

## 从空目录复验

```sh
python3 scripts/creator_test.py --keep "$d/joint" --repeat 5
python3 scripts/surface_test.py --keep "$d/surface"
python3 scripts/style_test.py --keep "$d/style"
python3 scripts/detail_test.py --keep "$d/cost" --repeat 6
```

首尾两条可在[观察器环境](observation.md)加 `--observe` 保存相同机位的实包图。联合测试从检索开始，单改东灯，跨度从 4 米改到 5 米，再在两个相邻分区中只给西区换风格。它读取实际顶点、材质、种子、连接点和网格文件，对照原稿、近、远、恢复稿。查看 joint/result.json 和 cost/cost.json 可核对计时原值。

- **曲面**　联合样例东灯顶中心与挂点的 OBJ 误差为 0 米。近档 32×16 和远档 16×8 上，32 个贴面中心和两盏灯的悬挂点都命中网格顶点。若再降到 8×4 且保留贴片，另一组弯曲样例的最大中心竖直差约 3.3 厘米。接点吻合不能证明整片贴合。沿局部 Y 加厚限朝上高度场。
- **风格**　西区变化后，手改的蓝色保留，东区 OBJ 与各网格字节一致。世界清单中的副本路径会更新。新占地重叠按独立根件的 XZ 外包范围保守判断。风格前后要求实例身份一致。新增构件先改源配方。
- **成本**　联合样例没有隐藏任何一件，三角形从 4,440 降到 2,808，4 份独立网格保持不变。包由 987,695 降到 266,233 字节。切回近景后，清单和网格与普通近景包逐字节一致。更多重复件的同机位检查见[64 个旅行箱的实测](detail-level.md)。统计包含输出的清单和被引用的网格，不含诊断和外部资源。这里测的是生成与出包，未测游戏中的动态切换、加载或帧率。
