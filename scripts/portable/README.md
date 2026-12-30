# MoonAssetForge 随手用

解压后在可写目录用 Node 22 或更新版本运行。只需要 forge.mjs。任选一行开始。

```sh
node forge.mjs search 自由起形 --out 灯.json --preview
node forge.mjs search 松树 林地 --out 松林.json --art dusk@1 --render ink@1
```

改 JSON 后用 `node forge.mjs build 灯.json 二稿 --compare 灯`。只换光可以用 `node forge.mjs build 灯 试光 --compare 灯 --render relief@1`。

去掉 `--out` 及之后的参数只看搜索。加上时取首项，写新文件。用 `search --in 画风` 查配色，`search --in 渲染` 查光影。搜索、内置造型和静帧可离线。选用缺少的预设或画风时，只向 GitHub 固定版本取所需 JSON，在当前目录的 `.forge-cache/` 按校验值复用。设 `FORGE_OFFLINE=1` 禁止请求。已有项目优先。

适用于 Forge 的带顶点色三角形 OBJ。轻量预览与原生版的采样有差异。交互查看器用完整项目。
