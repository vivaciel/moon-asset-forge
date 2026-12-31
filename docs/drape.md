# 给挂布加褶皱

已有 `search 布料` 草稿，直接在 `parts.挂布` 里加 `"folds":5`。从头试可用下面的命令，`forge` 指本地编译的 CLI。

```sh
forge search 褶皱 --out 帘.json
forge build 帘.json 帘模型
forge surface 帘.json 挂布 0 0 0 1 0.5 1
forge pack 帘.json 帘网格
```

| 想调整 | 改哪个字段 |
| --- | --- |
| 疏密 | `folds` 取 1 到 12 的整数。填 0 关闭这层造型，保留原来的翘边和弯度。 |
| 深浅 | `foldDepth` 限定最大起伏，单位米。默认取每褶宽度的 40%，不超过布长的 18%。 |
| 下摆 | `sag` 是中心比两角低多少米。默认布长的 5%，最多 40%。填 0 让下摆齐平。 |

只填深浅或下摆时默认 5 褶。三个字段都省略，沿用原曲面及其分面法线。完整配方放在 `forge/surface@1` 的 `params` 中。下面让同款的第二块布更密、更浅。

```json
{"parts":{
  "左帘":{"span":1.2,"depth":2.4,"pitch":90,"thickness":0.016,"lift":0.19,"backLift":0.035,"rise":0.28,"folds":5},
  "右帘":{"asset":"左帘","position":[1.4,0,0],"pitch":90,"folds":7,"foldDepth":0.055,"sag":0.08}
}}
```

`pitch:90` 时 [曲面](surface.md) 的 V 轴朝下。顶边 `[u,0]` 固定，`depth` 保持最大布长，两角随 `sag` 收起。挂件用 `mount` 和 `at:[u,v]` 跟随布面。褶皱可能增加前后占用，严格布局要给最深的褶留空间。

这是静态造型。U 方向至少每褶 10 段，V 方向至少 8 段。增加 `stepsU`、`stepsV` 可减少近景折线，挂点和布局范围与分段数无关。实时包和 GLB 使用连续法线，OBJ 保留原有的三角形输出方式。逆光效果用[织物透光](real.md#木材布料和陶瓷)。不模拟风或碰撞。
