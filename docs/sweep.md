# 扫掠、放样与局部材质

`forge/sweep@1` 把命名截面沿路径展开，在给定的站点之间放样。直梁、弯边和闭环可以引用同一个版本，只改路径、截面比例和取样。先用已有 CLI 找到它。

```sh
moon build --target native --debug
f=_build/native/debug/build/cmd/forge/forge.exe
"$f" search 扫掠
d=$(mktemp -d)
"$f" show forge/sweep@1 --example > "$d/sample.json"
"$f" check "$d/sample.json"
"$f" pack "$d/sample.json" "$d/pack"
```

默认实例 `sample` 有两个可寻址子件。两端用 `sample/face`，所有侧边用 `sample/rim`。用 [pack 样式](pack.md) 的 `slots` 绑定材质，`paths` 可单独指定某件上的一条边带。顶点色默认为白色。

## 直管、弯头和风道

给中心线 `path` 加 `diameter` 就能画圆管。两点画直管，多点加 `bend` 只在转角处倒圆。下例的外径是 14 厘米，弯头中心线半径是 18 厘米。起点和终点不动，中间留下 1.64 米的水平直段。

```json
{"parts":{"弯管":{"path":[[0,0],[0,0.4],[2,0.4],[2,0]],"diameter":0.14,"bend":0.18}}}
```

```sh
"$f" search 管道 --out "$d/pipe.json"
"$f" build "$d/pipe.json" "$d/pipe"
"$f" frames "$d/pipe.json" 弯管 0 0.5 1
"$f" search 风道 --out "$d/duct.json"
```

矩形风道把 `diameter` 换成 `width` 和 `depth`。下面的管口沿 +X 伸出，风箱用左侧中心贴住 `风道.end`。改路径长度，风箱会跟着管口走。已有固定风箱时，给另一件加 `"at":"风箱.left"` 可让它的包围盒右侧中心对齐风箱左侧中心。

```json
{"parts":{
  "风道":{"path":[[0,0],[0,1],[1.8,1]],"width":0.38,"depth":0.5,"bend":0.35},
  "风箱":{"size":[1,0.6,0.6],"at":"风道.end","pin":"left"}
}}
```

- 长度单位为米，路径可统一用 `[x,y]` 或 `[x,y,z]`。圆管截面为 32 边，开放路径两端封口，内部没有孔洞。完整配方把这些造型字段放进 `forge/sweep@1` 的 `params`，连接字段仍放在场景实例上。
- `bend` 用于开放折线，与 `smooth`、`bezier`、`arc` 选一种。直角弯在两侧各占一段半径长的直线，两个相邻直角之间至少留两倍半径。弯头半径要大于管半径，矩形截面要给弯内侧留空。若提示弯头放不下，可拉长相应直段或减小 `bend`。
- 转角使用与两侧直线相切的三次贝塞尔弧近似，每段最多转 90°，默认每段采样 8 次。直段和弧段合计最多 85 段。`start`、`end` 仍在原来的端点。沿程挂件、借用路径和 `frames` 共用弯后的线。

### 近看圆管时消除侧壁上的明暗分面

新的 `search 管道` 草稿已启用平滑管壁。旧配方可在 `diameter` 旁加 `"smoothNormals":true`，再从原稿重新 `pack`。下面沿用同一根弯管。

```json
{"parts":{"弯管":{"path":[[0,0],[0,0.4],[2,0.4],[2,0]],"diameter":0.14,"bend":0.18,"smoothNormals":true}}}
```

侧壁使用从每圈中心向外的法线，端盖保持硬边。[实时包](pack.md)和从它导出的 [GLB](glb.md) 会带上这些法线。省略或填 `false` 保留原有分面。开关不改变三角形、外轮廓、连接点和 OBJ。`smooth` 控制路径曲线，与管壁明暗分开。上例实测侧壁仍为 2,560 个三角形，打包后顶点从 6,147 个减到 1,312 个。

仅适用于等径圆管，包括冻结后保留的同心、等距 32 边圆截面。锥形放样、矩形风道和不规则截面请省略该项。用 `bands` 拆分管壁时在父件上开启，开放路径把 `face` 留给端盖。路径自交造成同一顶点需要两个不同法线时，请调整路径或关闭该项。

## 画一圈挂绳

在 `path` 末尾重复首点即可闭环。保留 `smooth` 画弧线，去掉它画折线。删掉重复的末点便是开口的线。要把整个轮廓填实则用 [outline](agent-reference.md#用点起形和局部改稿)。

```json
{"parts":{"挂绳":{"path":[[0,0],[0.3,0.4],[0,0.7],[-0.3,0.4],[0,0]],"smooth":true,"width":0.018}}}
```

闭环在接缝处共用一圈顶点，沿弧长分摊回到起点时的转角差。首尾线宽及缩放后的截面要相同。`start` 和 `end` 在同一处，沿程挂件只需选其中一个。默认只生成 `rim`，没有端盖。自定义 `bands` 仍可把某条侧边叫作 `face`。

## 同一个截面用在两条路上

把下面这份定义存入自己的项目 `project/trim.json`。逆时针轮廓包含两条凸边和内凹面。每个 `bands[i]` 命名从第 i 个点到下一个点的侧边，末边回到第一个点。同名边自动归成一个子件。端面始终归 `face`。

```json
{
  "assets": [{
    "id":"mould", "source":"forge/sweep@1",
    "params":{
      "profiles":{
        "lip":[[-0.1,-0.05],[0.1,-0.05],[0.1,0.065],[0.075,0.065],[0.075,0.035],[-0.075,0.035],[-0.075,0.065],[-0.1,0.065]]
      },
      "path":[[0,0,0],[0,0,2]],
      "stations":[{"at":0,"profile":"lip"},{"at":1,"profile":"lip"}],
      "bands":["body","rim","rim","rim","face","rim","rim","rim"],
      "steps":4
    }
  }]
}
```

下面是引用这个版本的普通配方。改 `stations` 时可用 `profiles` 中的其他轮廓，只要顶点数量相同、对应顺序一致。保存为 `two.json`。

```json
{
  "format":1,"seed":11,
  "assets":[
    {"id":"straight","ref":"trim:mould@1"},
    {"id":"curved","ref":"trim:mould@1","params":{
      "path":[[0,0,0],[0,0,1],[0.4,0.15,1],[0.4,0.15,2]],"bezier":true,"steps":16,
      "stations":[{"at":0,"profile":"lip"},{"at":0.37,"profile":"lip","scale":1.25},{"at":1,"profile":"lip","scale":0.63}]
    }}
  ],
  "scene":[{"id":"a","asset":"straight"},{"id":"b","asset":"curved","position":[1,0,0],"yaw":45}]
}
```

将下列样式存为 `style.json`，再运行 `forge pack two.json NEW style.json`。只有弯边的凸缘使用哑光材质。检查 `pack.json` 中 `b/rim` 和 `b/face` 的 `material`、`mesh`，高光到目标宿主复查。

```json
{
  "materials":{
    "jade":{"baseColor":[0.4,0.9,0.7],"roughness":0.65},
    "metal":{"baseColor":[0.9,0.65,0.15],"roughness":0.2,"metallic":1},
    "paint":{"baseColor":[0.9,0.65,0.15],"roughness":0.9,"metallic":0}
  },
  "slots":{"face":{"material":"jade"},"rim":{"material":"metal"}},
  "paths":{"b/rim":{"material":"paint"}}
}
```

## 几何与装配范围

- 坐标单位为米。`up` 投影到初始截面作为 V 轴，U 轴为 V 叉乘前进方向。二维笔画默认 +Z。三维配方和 `@library.sweep` 省略 `up` 时优先用 +Y，平行于起始切向时改用 +Z。显式方向不能为零或平行于起始切向。绕过配方直接调用 `Runtime::run` 时，竖直路径请指定 `"up":[0,0,1]`。
- 沿程在相邻切向间做最小旋转，折角取单位切向的角平分方向，闭环的起点也计入折角。路径为 2–257 点折线，或 `bezier:true` 的 3n+1 点三次贝塞尔链。闭环至少要有三段采样线，不能沿原路折返。
- `steps` 为每段的等参数取样数，折线 1–256，曲线 2–256。2–64 个站点的 `at` 从 0 严格递增至 1，表示采样折线的弧长比例。另插入非采样站点。先按各站点的 `scale` 等比缩放，再逐顶点线性插值。控制点顺序和相同顶点的对应关系由作者给定。
- 每份资产支持 1–32 个命名轮廓，各有 3–96 个点，不重复首点，不支持孔洞、连续共线点和自交轮廓。端面用耳切法三角化。初始采样至多 2,049 点，连同预留插入站点至多 32,768 个截面顶点，材质槽至多 8 个。拒绝反向折返、采样处轮廓退化及沿程顶点倒退。极紧折角需缩小截面、减少折线分段或改用平滑曲线。未做全路径自交或任意曲面碰撞检测。
- 占地为实际采样顶点的矩形包围盒，自动移到底面中心。路径控制点是造型局部坐标，整体平移用场景 `position`。连接点 `start`、`end` 给出路径起点和终点在底面中心坐标系中的位置，旋转为单位旋转。改变路径或采样后需重新核对占地。各材质区共用完整包围盒和连接点。布局阶段测量各环与接缝，出包时才生成三角网格。
- 每个材质区都是单独的 `forge/sweep-band@1` 调用，`region` 指向一个命名区域。独立区域可以是开放表面。局部可以改 `color`，修改几何参数应选父件，避免单改一条边带造成裂缝。多个区域会重复求值，增加区数和分段都会增加成本。
- MoonBit 直接调用 [`@library.sweep`](../library/sweep.mbt) 返回完整局部网格，可传 `region` 只取一个材质区。截面表为 `Map[String, Array[(Double, Double)]]`，站点是弧长比例、截面名和缩放三元组。可编译调用和对登记算法的逐面核对见 [SDK 测试](../tests/sweep_test.mbt)。

复验 `python3 scripts/sweep_test.py --keep DIR`。测试另加第二种截面。直线 76 面，三站曲线 284 面，拼回全部材质区后逐边检查正反向各一次。只给 `b/rim` 换材质时，其余 7 条实例和全部 6 份原型文件不变。另测冻结、独立改色、拒绝破缝和 16 个退化输入。
