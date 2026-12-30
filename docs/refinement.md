# 一份摆位，两个阶段

复制 [用法参考里的四个摆位](agent-reference.md#从白盒到精修) 可开始自己的场景。接手已有场景时，先用 `overview` 了解规模，再用 `find` 看一处。下面的命令从仓库根目录运行。

## 按范围精修

在原配方里给一类摆位加 `within`，就能试出一块区域的实物。以下是可直接保存的完整配方。这里用到已有的咖啡馆，替换成其他项目资产时先从 `show --brief` 取占地。

```json
{
  "format":1,"seed":125,
  "assets":[
    {"id":"plot","source":"forge/block@1","params":{"size":[6.85,7.5,9.38]}},
    {"id":"shop","ref":"tide:coffee@1"}
  ],
  "scene":[{"id":"district","asset":"plot","rule":"forge/pave@1.0.0","width":68.801,"depth":89.041,"params":{"gap":2}}],
  "refine":[{"asset":"plot","use":"shop","within":{"center":[34.4,0,44.52],"radius":8}}]
}
```

先用 `overview` 看 `refined` 和 `roles`。这里 64 个摆位中有 4 处换成咖啡馆，保留 60 个白盒。执行 `python3 studies/tide/scale.py` 会对照逐个指定这四个 ID 的旧写法，逐字节核对布局、OBJ、实时清单和所有网格文件。移动中心可以把精修范围转到其他地方。

- 规则在布局完成后按原摆位锚点判断。中心是三维坐标，半径为正，球面算在内。分区用区内米制坐标，和 `world-find` 返回的 `refine.at` 一致。范围内没有锚点时允许命中数为零，整类摆位不存在仍报错。
- 每类原资产可写一条批量规则。多个资产可用不同半径。单独指定 ID 的条目优先，在范围内外都有效。要保留一个白盒，另加一条 `{"id":"district/r3c3","asset":"plot","use":"plot"}`。单独条目不能带 `within`。
- 若移动范围会使已有编辑失效，工具报告路径。可用单独的 ID 条目保留这处精修。缩小范围仍须解析摆位和占地。此功能用于创作期切换已有表示，不能自动简化任意网格，也没有接入运行时相机。

## 室内与街区

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
"$forge" list 桌椅
"$forge" show cafe:window@1 --brief
"$forge" overview examples/cafe.json
"$forge" find examples/cafe.json --id tables/r1c0
"$forge" find examples/cafe.json --id tables/r1c0/left/seat
"$forge" build examples/cafe.json out/cafe-base --draft
"$forge" build examples/cafe.json out/cafe
"$forge" overview worlds/district/world.json
"$forge" overview worlds/district/world.json east0
"$forge" world-find worlds/district/world.json east0 --id shops/r0c1/front/shopSign
"$forge" world-build worlds/district/world.json out/street-base east0 --draft
"$forge" world-build worlds/district/world.json out/street east0
```

[咖啡馆](../examples/cafe.json) 保留窗墙，地板、地毯、吧台、四组桌椅先以白盒预留。中央过道宽 1.2 米。9 个摆位中 7 个替换，节点由 159 增至 535。靠窗一组用 [cafe:window@1](../project/cafe.json)，左侧坐垫颜色为 `[254,177,49]`。图中两面敞开，便于查看室内。

![同一机位下的白盒和精修咖啡馆](cafe-pair.png)

[电车街](../worlds/district/world.json) 以[一个模板](../worlds/district/block.json)铺 24 区，共 624 个顶层摆位。只在 east0、west0 两区换入商铺、桌椅、路灯、树和地砖。精修后共 2,448 个节点，另 22 区布局不变。东侧店招颜色为 `[31,88,80]`。单独导出时只读取指定区的模板和项目目录。世界级 `overview` 只读清单，`overrideZones` 最多列 32 个带区级编辑或替换的区，不统计模板里的改动。

## 打开本地检查页

本地需有 Three.js 0.174.0 的原始 npm 归档。首次准备见[检查器说明](game-review.md#本地复跑)。下方命令验证两套样例，再从实际 pack 生成离线页面。检查器校验归档内容并附带原许可。

```sh
python3 scripts/scenes.py --three out/review/three-0.174.0.tgz
```

在支持 WebGL 2 的浏览器中打开 `out/scenes/` 下的 `cafe-draft.html` 与 `cafe.html`，或 `district-draft.html` 与 `district.html`。同一场景两版机位相同。按 H 隐藏控件。街景加载两个精修区和两个相邻白盒区。咖啡馆从全景进入，选“窗边”看坐垫。机位、材质表面和室内关雾选项在各自的 [室内](../worlds/cafe/views.json) 与 [街景](../worlds/district/views.json) 设置里。点击得到路径后，用精确查找取当前覆盖。

只做自动验证运行 `python3 scripts/scenes.py`。重绘上面的 OBJ 对照图需要[预览依赖](verification.md#独立读取与预览)，安装后运行。

```sh
out/viewer/bin/python scripts/preview.py out/cafe-base/scene.obj --compare out/cafe/scene.obj --eye 0.61 0.86 1 --output out/cafe-pair.png
```

## 精修规则和边界

- **顺序**　规则先用原资产或显式 `reserve` 生成摆位并完成混排。按原本地资产名匹配 `refine`，单个 `id` 优先。只应用一次，不连锁替换。分区条目追加到模板条目后，同一类或同一个 ID 重复会报错。只想保留某个白盒时，在有整类替换的前提下给它单独写 `use` 等于原名。
- **位置**　`find FILE --id ID` 和 `world-find WORLD ZONE --id ID` 只对顶层摆位给出 `refine` 模板。原样保留 `asset`，改 `use`。可选的 `at` 校验区内 XYZ 位置，每轴容差一微米。它不锁定旋转、缩放或整个区的位置。原 ID 消失、原资产改变、整类无顶层匹配都报错。
- **编辑**　`params` 是当前生效值，`edit.params` 只有本条 `edits` 的显式覆盖。将修改后的 `edit` 写回原条目。替换后旧编辑若找不到相同路径和预期资产会失败。同路径同资产的含义若已改变，仍须人工复核。场景节点的 `override` 需要新旧资产都接受。
- **尺寸**　用原资产声明的占地或规则的预留量作上限。锚点需相同，矩形槽检查三轴，圆形槽只限制平面。矩形白盒接受有高度的圆柱描述，如车削件和树。倾斜圆柱核对两端及半径投影。只有半径的外部模型无法证明高度，请提供真实的矩形 `size` 或使用圆形预留。检查基于部件声明和最终变换，不负责模型间碰撞、物理或寻路。
- **对照**　`layout`、`build`、`check`、`pack`、`world`、`world-build`、`world-pack` 及单场景或单区 `overview` 支持尾参 `--draft`。先校验精修布局，再去掉替换及其分支的实例编辑，保留无关编辑。只画请求的版本。若还没有精细资产，直接写白盒配方，先不要加入未就绪的引用。冻结单份配方用 `freeze`，世界清单与样式表另存。
- **SDK**　`@recipe.build(data, book, draft=true)`、`zone.build(data, book, draft=true)` 与 CLI 共用实现。精确查询用 `scene.find(id, exact=true)`，模糊查询仍可用 `scene.find(query)`。输出的 `draftAsset` 记下经过替换的原资产名。

## 展厅盲测

独立的新代理只读 SKILL 和公开 CLI，任务为两排六个展位，精修五个并保留一个白盒。第一次搜“展位”无结果，改搜“展台”找到 `atlas:pedestal@1`，随后已把“展位”补入标签。使用 8 × 0.6 × 8 米白盒和 3 米通道，按类换成圆台，单独保留 `gallery/r1c2`。未读实现或现有配方，构建无失败。比较导出结果，六个摆位的 ID、变换、种子及锚点一致，五处各 2,464 个三角形，保留位置仍为 12 个。初版与 `--draft` 的布局及 OBJ 逐字节一致。该次测试只覆盖展位阵列，没有验收完整室内设计。
