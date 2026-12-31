# 画风图册

看图选 `--art` 后面的 ID。想先看差别，点[同一条街的七种画法](../looks-street.png)。

| 山水与氛围 | 城镇与建筑 |
| --- | --- |
| ![淡彩水墨的雾谷](wash.jpg)<br>淡彩水墨 `wash@1` · 雾谷留白 | ![彩绘微缩小镇](mini.jpg)<br>彩绘微缩 `mini@1` · 玩具和小镇 |
| ![青绿山水的山脊](mineral.jpg)<br>青绿山水 `mineral@1` · 山色分层 | ![三渲二街景](cel.jpg)<br>色块三渲二 `cel@1` · 保留原色 |
| ![碧潭上的渡船](pixel.png)<br>像素绘本 `pixel@1` · 大轮廓 | ![江湾的金属车厢与侧窗](../../studies/real/train.jpg)<br>[自然写实](../../studies/real/README.md) `real@1` · 材质和日夜 |
| ![黄昏拱桥](silhouette.jpg)<br>分层剪影 `silhouette@1` · 晚霞远景 | ![冷色街市](dusk.png)<br>蓝莓夜班 `dusk@1` · 只换配色 |
| ![黑白林间栈道](noir.jpg)<br>黑白逆光 `noir@1` · 明暗对比 | ![暖色街市](apricot.png)<br>杏色剪纸 `apricot@1` · 只换配色 |

## 试在自己的模型上

用 [Node 轻量包](../../README.md#用同一份模型试画风)。已有模型就把第三行的两处 `灯` 换成自己的预览目录，跳过第二行。

```sh
node forge.mjs search 画风 古风 --preview
node forge.mjs search 自由起形 --out 灯.json --preview
node forge.mjs build 灯 试色 --compare 灯 --art mini@1
```

打开 `试色/preview.png` 看对照。选定后，改稿时加 `--like 试色`。要调金属、玻璃和灯光，用完整源码的[写实交互稿](../../studies/real/README.md)。静帧只看基础配色和形体。

[下载七种画风的离线 3D 演示](https://github.com/vivaciel/moon-asset-forge/releases/download/portable-20261231-4/MoonAssetForge-looks.html) · [单独换材质](../look.md#单独换材质) · [打开交互稿](../look.md#打开交互稿)
