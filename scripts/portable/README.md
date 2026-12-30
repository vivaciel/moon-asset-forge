# MoonAssetForge 随手用

解压后在可写目录用 Node 22 或更新版本运行。只需要 forge.mjs。任选一行开始。

```sh
node forge.mjs search
node forge.mjs search 随便看看 --preview
node forge.mjs search 自由起形 --out 灯.json --preview
node forge.mjs search 松树 林地 --out 松林.json --art dusk@1 --render ink@1
```

用 `search 自然植被 --preview` 看树和草，或用 `search 画风 --preview` 看同一个小院的不同配色。打开返回的 `preview`，从左到右对应 `leftToRight`。只看图不写草稿。

也能搜球体、圆弧、花瓣、贴合或一圈螺丝。整盏灯摆一圈用 `node forge.mjs search 环排 --with @灯.json --out 灯阵.json`。改 `parts` 调原型，改 `repeat.params.count` 调数量。

近看灯罩用 `node forge.mjs locate 灯.json --id 灯罩 --local --out 近看`。改稿用 `node forge.mjs build 灯.json 二稿 --compare 灯`。只试光用 `node forge.mjs build 灯 试光 --compare 灯 --render relief@1`。

文字浏览和内置造型可离线。看图或起稿需要缺少的预设或画风时，只向 GitHub 固定版本取所需 JSON，在当前目录的 `.forge-cache/` 按校验值复用。设 `FORGE_OFFLINE=1` 禁止请求。已有项目优先。

适用于 Forge 的带顶点色三角形 OBJ。轻量预览与原生版的采样有差异。交互查看器用完整项目。
