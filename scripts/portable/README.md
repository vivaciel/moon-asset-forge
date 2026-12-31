# MoonAssetForge 随手用

解压后在可写目录用 Node 22 或更新版本运行。只需要 forge.mjs。任选一行开始。

```sh
node forge.mjs search
node forge.mjs search "白墙黛瓦之间挂着布匹，路旁有松树，三渲二"
node forge.mjs search 随便看看 --preview
node forge.mjs search 自然植被 --preview
node forge.mjs search 自由起形 --out 灯.json --preview
node forge.mjs search 画风 古风 --preview
```

搜 `自然植被` 可离线看树、草地和岩石。挑中一项，用 `node forge.mjs search 树 --out 树.json --preview` 拿可改的草稿。换种子变形，远景可把资产的 `params.detail` 调低。

整句搜不到时，`suggestions` 里分开列出资产、做法、画风和渲染。挑有用的 `next` 即可。搜 `布匹`、`沿线排列` 或 `曲面采样`，加 `--out 草稿.json` 可直接改例子。

`search 画风` 先看名字和 ID。加关键词选方向，例如古风里 `wash@1` 适合留白和谷雾，`mineral@1` 适合山势分明的青绿重彩。加 `--preview` 只看本页小图，从左到右对应 `leftToRight`。看树和草也可用 `search 自然植被 --preview`。

搜 `包边` 看共用轮廓，搜 `双面` 看背面换色和数字正读，搜 `贴合`、`叠放` 或 `一圈螺丝` 看装配。整盏灯摆一圈用 `node forge.mjs search 环排 --with @灯.json --out 灯阵.json`，改 `repeat.params.count` 调数量。

近看灯罩用 `node forge.mjs locate 灯.json --id 灯罩 --local --out 近看`。改稿用 `node forge.mjs build 灯.json 二稿 --compare 灯`。只试光用 `node forge.mjs build 灯 试光 --compare 灯 --render relief@1`。

已有上面的灯，运行 `node forge.mjs build 灯 试色 --compare 灯 --art mini@1`，把 `试色/preview.png` 发给人选。左边原稿，右边彩绘微缩。想保留原色、加强轮廓，换个新目录试 `cel@1`。改完模型用 `--like 试色` 沿用选中的机位与画法。[看七种搭配](https://github.com/vivaciel/moon-asset-forge/blob/main/docs/look.md#看画面选方向)。

用自己的脚本生成草稿时，保留精修前的原稿。重生成后搜 `保留精修`，按同名部件带回改过的字段。

文字浏览和内置造型可离线。缺少的素材或画风按需从 GitHub 固定版本下载，校验后缓存在 `.forge-cache/`。设 `FORGE_OFFLINE=1` 禁止请求。已有项目优先。

适用于 Forge 的带顶点色三角形 OBJ。轻量预览与原生版的采样有差异。交互查看器用完整项目。

## 只改一扇窗

```sh
node forge.mjs search 百叶窗 --out 窗.json --render ink@1
node forge.mjs locate 窗.json --id 窗/右 --params '{"yaw":-60}' --out 开窗.json --compare 窗
node forge.mjs build 开窗 远近 --compare 开窗 --mist 0.65 --keep 窗/右
```

`pivot` 设铰链。改 `窗/右/上` 可只动一片。`--mist` 从 0 到 1 淡化远景，`--keep` 让主体跳过雾化和配色替换。

交给自己的渲染器可用 `node forge.mjs pack 窗.json 窗包`。ZIP 中的可选 Python 示例 `python3 examples/read_pack.py 窗包/pack.json 84` 把三角形编号查回 `窗/右/上`。可只借走 `load`，合并自己的几何时同步追加归属。
