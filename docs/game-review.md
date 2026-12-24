# 多资产游戏场景独立验收

2026 年 12 月 24 日在本机独立验收。功能提交 `f6173af`，验收场景与工具提交 `96c2afa`。设计见[架构第 6 节](core-v2.md#6-迁移与验收)。开发会话负责 MoonBit 核心与样例，验收会话另写题材、配方和宿主，使用同一份公开接口。**本轮通过了受测的创作和交付流程。高品质游戏场景的美术验收仍然开放。**

## 先用看得见的结果找问题

本次工作区已生成 `out/review/harbor.html`，直接用支持 WebGL 2 的浏览器打开。拖动旋转、滚轮缩放、右键平移。选择街角看窗台和屋面，选择码头看货物，切换线框检查几何。点模型可复制带实例 ID 和预期资产的精修模板。分区名显示在路径开头，放回对应分区的 edits 时使用模板里的局部路径。已经有相同目标时更新原条目。

用[双岸清单](../worlds/harbor/world.json)将一份[街区配方](../worlds/harbor/shore.json)用在河的两边。对岸旋转 180°。同一条轴线驱动路面标线、树、灯、航标和船。三种店铺共用门面，两种楼房还共用阳台。行李来自项目里的 `atelier:trunk@1`。在[样式表](../worlds/harbor/style.json)改漆面、皮带或铜件，整组跟着变。局部变化保存在世界清单里。镜头与宿主表面效果在[查看设置](../worlds/harbor/views.json)里。

| 检查 | 独立结果 |
| --- | --- |
| G 大布局 | 用相同街区模板搭两岸各 64 区，共 177,921 节点，含 512 栋商铺和 1,024 棵混排街树。核对了两岸 1,280 段标线的世界位置。索引与布局合计 71,217,516 字节 |
| G 局部重建 | 倒序构建并只改对岸一盏灯，其他 127 区布局逐字节一致。本区只变了灯、灯柱、套环和灯罩。未选择的模板文件缺失仍能单独构建目标区 |
| H 批量精修 | 单区改共享路砖的倒角，480 个网格引用随之更新，单独改红的灯罩保留。两岸首区共用 86 个网格原型 |
| H 实时消费 | 四区共 5,559 节点，5,432 个模型实例，276 份共享网格，无缺失资源。全景一帧场景几何为 276 次绘制、656,576 个三角形，另有天空和后处理。检查器按网格与材质分批，基于实际父子变换和分区变换绘制 |
| A、B、D、E | 除开发用例外，还校验了整排旋转和缩放后的 1,938 个灯具顶点。砖高 0.073 米、灰缝 0.013 米时，7 排的实际支撑顶面为 0.589 米。限高 0.60 米、砖高 0.08 米、缝 0.009 米时为 0.525 米。失效路径、错误目标、越界、空支撑及不等高支撑均被拒绝 |
| C、F、R | 另包登记试验见下文。两座小院可分别调宽。默认目标、native 各 31 个测试，15 组 CLI 验收。与 `e66ead0` 对照 11 份旧布局和 9 份 OBJ，全部逐字节相同 |

**两项返修均已复测。** 旧叶子在明确预留 5 米的槽位内可以从 3 米改为 4 米，6 米和未预留的改宽仍被拒绝。后来将带扣钉的旅行箱实际放上码头，发现倾斜圆柱缺少高度描述。现在按最终尺寸校验。没有高度的倾斜圆盘仍会被拦截。直接写 MoonBit `Footprint` 结构体字面量的调用方需补 `cylinder_height: None` 或声明相应高度。使用 `footprint()` 的调用方无需改动。

### 测量条件

Apple M5、24 GB、macOS arm64。Moon 0.1.20261218，Moonc v1.0.0-rc3，native debug，Python 3.9.6。预先编译后，单独用 `/usr/bin/time -l` 测一次 128 区布局，耗时 1.69 秒，最大常驻内存 15,826,944 字节。单个 west0 区有 1,332 个节点，约 0.01 秒，最大常驻内存 12,271,616 字节。**大布局测试不生成全图网格。**

实时测试用 Chrome 159.0.8154.108 无头模式、ANGLE Metal、1360 × 810。加载四区，在全景旋转相机，预热 20 帧后采样 180 帧。一次记录的浏览器帧间隔中位数 16.7 毫秒，95 分位 16.8 毫秒。这是 requestAnimationFrame 回调间隔，受到刷新率限制，不能推导 GPU 余量、手机帧率或全地图同时渲染的表现。点选和复制测试截获模板内容，没有写系统剪贴板。

## 本地复跑

仓库根目录执行。已准备的工作区有 `out/review/three-0.174.0.tgz`。在新目录可从 [npm 的 three 0.174.0 包](https://registry.npmjs.org/three/-/three-0.174.0.tgz) 取得同一归档。打包脚本校验归档摘要，把 Three.js、OrbitControls 与其 MIT 许可嵌入 HTML。浏览时不访问网络。第三方库和本地输出不提交。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out/review
test -f out/review/three-0.174.0.tgz || curl -fsSL https://registry.npmjs.org/three/-/three-0.174.0.tgz -o out/review/three-0.174.0.tgz
for key in east0 west0 east1 west1; do
  "$forge" world-pack worlds/harbor/world.json out/review/packs "$key" worlds/harbor/style.json
done
python3 scripts/inspector/preview_pack.py --three out/review/three-0.174.0.tgz --views worlds/harbor/views.json -o out/review/harbor.html out/review/packs/pack-*.json
"$forge" world-find worlds/harbor/world.json east0 lights/mark1/light/r0c0/glass
"$forge" world-build worlds/harbor/world.json out/review/block east0
python3 scripts/inspector/verify.py
python3 scripts/inspector/extension.py
```

[浏览器复测](../scripts/inspector/probe.cjs)是可选步骤。Node 能解析 Playwright 且有 Chromium 时运行 `node scripts/inspector/probe.cjs out/review/harbor.html`。本次通过 NODE_PATH 指向本机已有的 Playwright，以 CHROME 指向 Chrome 可执行文件。要检查自己的配方，可将一个普通 pack.json 或同一世界的多个 pack 文件交给同一个打包脚本，省略 `--views` 使用自动取景。请将不同世界的产物分目录保存。

### 陌生题材和复利验证

[隔离扩展](../scripts/inspector/extension.py)复制本地源码到临时目录，新增[一个部件和一条规则](../scripts/inspector/fixture/caps.mbt.in)，在项目目录函数加一次登记。实际 CLI 可查、可引用、可冻结。两份配方都复用相同的两个车削子件与错列布局。只更换截面曲率、柄高、盖高和颜色。只改一根柄后顶盖随动，另 17 个节点保持原样。脚本保留两份 OBJ，图由这两份网格通过仓库预览脚本重建。

![同一生成器和同一排布规则，左为街机按钮，右为蘑菇](shape-transfer.png)

## 仍需验证

- 店铺节奏和树冠轮廓仍重复，水面和表面细节是检查器的程序化显示效果。当前没有经过美术人员审核的成套高精度资产或跨设备视觉基线。
- 查看器整批载入指定包，未实现游戏运行时流加载、分级细节或物理。只提示未绑定的外部资源，完整模型应由宿主按资源键加载。Unity 和 Godot 未实测。
- 新题材试验由了解架构的验收会话完成，未测完全陌生的 AI 独立上手时间。没有宣称节省了特定比例的工时。
