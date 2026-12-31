# 曲面上的取样、铺排与悬挂

`forge surface --example` 输出可直接构建的普通配方。主体、四边收口、瓦片和灯位读同一份 `skin.params`。只需一块面板时用 `forge show forge/surface@1 --example`，查字段、默认值和范围用 `forge show forge/surface@1`。

## 先试一处变化

按 [README](../README.md) 编译，以下 `forge` 指 native 版工具的绝对路径。在空工作目录运行。`forge surface --help` 也能取到这组短命令。

```sh
forge surface --example > a.json
forge build a.json model
forge surface a.json roof 0.875 1
forge method-save a.json panel@1
forge method-use panel@1 b '{"assets":{"skin":{"params":{"lift":0.9,"span":5}}}}'
forge locate b/result.json --id lamps/east --save pick
forge try-edit pick '{"color":[36,161,170]}' work
forge accept work b/pack.json final
forge rebuild final/record.json a.json live --follow-mount
```

原稿宽 4 米，前缘起翘 0.5 米。第二稿宽 5 米、起翘 0.9 米。`final` 只改第二稿的东灯颜色。`live` 把同一修改带回原尺寸，先检查 `ok`、`complete` 和新 `record`。要让另一个项目接手，保存[构造方法](methods.md)，带走方法文件、所需的登记代码和版本。方法缺少实现时按提示在 `project/catalog.mbt` 补登记并重新编译。

## 怎样指定点位

这三行各是一条独立的 `scene` 或组合 `children` 声明，需要同层独立实例 `roof` 和示例中的相应资产。

```json
{"id":"mark","asset":"tile","mount":"roof","at":[0.25,0.75],"orient":"surface"}
```
```json
{"id":"tiles","asset":"tile","mount":"roof","orient":"surface","stations":{"count":[8,4],"from":[0.0625,0.125],"to":[0.9375,0.875]}}
```
```json
{"id":"lamps","asset":"lamp","mount":"roof","pin":"top","stations":[{"key":"east","at":[0.875,1]},{"key":"mid","at":[0.25,0.75],"orient":"surface","offset":[0,0.06,0],"lift":0.03}]}
```

- `[u,v]` 都在 0 到 1 之间。面板的 U 沿跨度，V 沿进深。等参数间隔在实物上可以不等长。阵列默认从 `[0,0]` 到 `[1,1]`，各轴含端点，数量为 1 的轴取区间中点。一条至多 20,000 点，整场实例预算照常生效。
- 阵列键来自实际参数，例如 `tiles/u0.0625v0.125`。用 `locate FILE --batch tiles` 查准确值。改变采样后，消失的键会令对应编辑失效。长期精修建议使用命名数组，重排和插入其他键保持原身份。单条声明不能混用沿线比例和二维点。
- `surface` 令挂件 +X 沿 U 切线，+Y 沿法向，+Z 沿 V 切线正交化后的方向。默认 `upright` 令挂件沿共同父件的 +Y 直立。父组转动时整组随动。继续使用原[挂接](mount.md)的 `pin:"top"`、`yaw`、`pitch`、`scale`。
- `offset` 在曲面局部正交轴上偏移，第二项沿法向。挂接行的 `lift` 另沿共同父件 +Y 叠加。偏移随宿主缩放。命名点可只覆盖其中一项或 `orient`，其余沿用整批设置。
- 装配先解析宿主及其实例编辑，再放置挂件。重建沿用 [随动校验](mount.md#让已采用的细节跟随重新造型)，二维点、朝向、偏移和宿主版本进入绑定证据。移动同一命名点到另一组参数时会报冲突。直接手写的 `edits` 只按所写身份匹配，要核对换绑用已采用的记录。冲突目录可能含候选，原稿和采用记录保持不动。

## 在盒体的六个面上排件

在 `mount` 同层加 `face`，就可以沿宿主的包围盒贴一件或排一批。先用 `forge search 贴面排布 --out 面板.json` 或 `forge search 面板细节 --out 面板.json` 生成可改的草稿。

```json
{
  "parts": {
    "壳": {"size":[1.6,1.2,1.2],"color":"#394859"},
    "饰片": {
      "size":[0.24,0.04,0.22],"mount":"壳","face":"front","orient":"surface",
      "stations":{"count":[4,3],"from":[0.125,0.2],"to":[0.875,0.8]},
      "color":"#9DB3C0"
    }
  }
}
```

`count` 是 [列数,行数]，`from` 和 `to` 是首末饰片中心的 UV。只贴一件，把 `stations` 换成 `"at":[0.25,0.75]`。普通配方把 `mount`、`face`、`orient` 和点位写在 `scene` 或 `children` 的实例上。宿主是同层独立实例，必须声明完整盒状尺寸。修改宿主后会用实际尺寸、位置、旋转和缩放重算。

面向立面看，`[0,0]` 在左上，`[1,1]` 在右下。加 `"orient":"surface"` 让挂件 +X 沿 u、+Y 向外、+Z 沿 v，盒形挂件的 `size` 依次是面宽、凸起、面高。省略 `orient` 仍为直立。下表方向均在宿主局部坐标系中。

| face | u 增大 | v 增大 | 朝外 |
| --- | --- | --- | --- |
| front | +X | −Y | +Z |
| back | −X | −Y | −Z |
| left | +Z | −Y | −X |
| right | −Z | −Y | +X |
| top | +X | +Z | +Y |
| bottom | +X | −Z | −Y |

贴片底面中心落在包围面上，`"offset":[0,0.01,0]` 可沿法向外移 1 厘米。圆角、凹槽和孔洞仍按完整矩形计算，贴片尺寸和边距自行留量。用 `find FILE --id 饰片/u0.125v0.2` 查位置和绑定面。改变 `face` 会改变绑定，重建带 `--follow-mount` 也会检查。要沿真实曲面或旋转体外壁取点时，省略 `face`。

## 在旋转体外壁贴一块饰片

用 `mount` 指向旋转体，`at` 填 `[转过一周的比例,从底部起的高度比例]`。在宿主的局部坐标里，U 为 0 时朝 +X，0.25 时朝 +Z，1 又回到 +X。V 为 0 在底边，1 在顶边。

```json
{
  "parts": {
    "瓶身": {"profile":[[0,0.6],[0.5,1],[1,0.6]],"height":1,"radius":0.5,"sides":8},
    "饰片": {"size":[0.08,0.02,0.06],"mount":"瓶身","at":[0.1875,0.6],"orient":"surface"}
  }
}
```

改 `瓶身.radius` 或截面后，饰片底面中心会随外壁重算。加 `"offset":[0,0.01,0]` 可让它沿法向离开外壁 0.01 米。沿一圈排八片时，把 `at` 换成 `"stations":{"count":[8,1],"from":[0.0625,0.6],"to":[0.9375,0.6]}`，避开首尾重合。可将这批挂件和宿主一起成组。只移动一枚独立挂件时，可给原短稿的 `locate` 传 `--params '{"at":[0.2,0.5]}'`，保留原型和其他挂件。

`forge/lathe@1.0.0` 只取指定方向最外层的侧面，排除封口和内孔。取样沿用绘制时的分段、凹槽和扭转，按实际三角面求位置和朝向。棱上取相邻一面，跨棱时法向可能跳变。接点贴合不保证饰片的四角都贴合。MoonBit 可从场景用 `scene.surface_frames` 查询，也可把标准旋转体参数传给 `@library.lathe_surface(params).sample(u,v)`。

## 自己写曲面或铺排

`forge surface FILE ID U V [U V ...]` 一次查 1 到 2,048 个点，ID 可取组合内路径。`frames` 中的 `local` 和 `world` 为锚点局部和世界变换。`du`、`dv` 是两个单位切向，允许斜交。`normal` 沿 V 叉乘 U。世界单位向量为 `worldDu`、`worldDv`、`worldNormal`。外部脚本可把 `world` 补上 key 写进顶层 [slots](slots.md)，或生成带 key 的二维 stations 继续随动。

MoonBit 使用普通 Component 登记。下段使用已校验的 `bend` 和当前调用 `c`，完整登记和跨项目复用见 [tests/surface_test.mbt](../tests/surface_test.mbt)。

```moonbit
let s = @forge.Surface::new((u, v) => {
  @forge.vec(2 * u - 1, bend * u * v, 4 * v - 2)
})
c.part(@forge.footprint(size=@forge.vec(2, bend, 4)), surface=s, draw=() => {
  @library.surface_mesh(s, [0, 0.25, 1], [0, 0.75, 1], path=c.path)
})
```

- 函数返回锚点局部坐标。可传 `tangents=(u,v) => (du,dv)` 给出解析导数，省略时用步长 0.00001 做二阶差分，边界用单侧取样。函数应确定、连续、可微。非有限位置、零切向、两切向平行或近乎平行会拒绝。只在实际查询和建网格的采样处检查。
- 用 `s.sample(u,v)` 或 `part.sample(u,v)` 取局部 `frame` 和三个单位向量。用 `part.pose.compose(q.frame)` 得到父坐标系目标，继续用 `attach` 连接任意具名插口。内置部件还提供 `center` 和四角 `u0v0`、`u0v1`、`u1v0`、`u1v1`。
- `surface_mesh` 的两列结点各 2 到 129 项，从 0 严格递增至 1，允许不等间隔。默认单面开放，支持任意朝向。指定正 `thickness` 时仅适用于朝上的高度场，沿局部 −Y 复制底面并连接四边，可给 `edge_color` 单独着色。自写部件负责声明能够容纳实物的占地。非零 anchor 的原始网格还需加回该 anchor。
- 内置 `forge/surface@1` 的中心线高度随 `rise × (1−v)²` 变化。横向两侧抬升从 `backLift` 线性过渡到 `lift`，在横截面上乘 `(2u−1)²`。`taper` 控制从中部向两端收窄的比例。占地长宽为 `span` 和 `depth`，高为 `thickness + max(rise + backLift, lift)`。包围体和挂点直接来自函数，独立于网格细分。

## 实测范围

在仓库根运行 `mkdir -p out` 和 `python3 scripts/surface_test.py --keep out/run4`，选择未使用的目录名。脚本检查 OBJ 顶点、面对边、体积、顶点色、布局与实际资源包。两版屋面见 `base`、`new`，船壳配方见 `boat.json`。

| 同一开间的网格分段 | 全场三角形 | 瓦底中心与实际三角面的最大竖直差 |
| --- | ---: | ---: |
| 32 × 16 | 4,440 | 小于 10⁻¹⁴ 米 |
| 16 × 8 | 2,808 | 小于 10⁻¹⁴ 米 |
| 8 × 4 | 2,376 | 约 0.033 米 |

三档保留同一批 32 片瓦、两盏灯和收边，挂件变换、种子、插口和主体占地相同。8 × 4 的瓦心在网格对角线中点，实物与函数之间有弦差。保留示例瓦片时建议用 16 × 8 或其整数倍，让瓦心准确落在网格顶点上。

两版屋面的收口和主体共边坐标完全相同。东灯顶面中心从 `[1.5,1.36125,1]` 移到 `[1.875,1.58625,1]`，最大挂点误差小于 10⁻¹⁴ 米，灯身竖直。只改东灯时其余 34 条实包实例相同。额外放置的独立对照件在重塑曲面时保持原记录。船壳使用同一部件和挂接，纵向收窄 72%，叠加两层旋转与缩放后 14 个铆钉的底面中心误差小于 10⁻¹⁴ 米。

瓦片按锚点刚性贴面，灯顶按声明的顶面中心对齐。这里只验证指定接点和主体接缝，瓦片边角或灯体仍可能与厚面板相交。没有连续碰撞、自交、任意孔洞、材质光照或引擎运行时验证。
