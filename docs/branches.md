# 一份分枝规则，复用到整片树林

先用 `search --short 松树 林地` 排位置。只想改树冠起伏时已有 `forge/tree@1.1.0`。想让每株树的主枝和叶簇都长得不同，用 `search --short 树枝规则`，跟随第一条结果的 `next` 看实际用法。

## 只在近景启用

以[植被配方](../examples/vegetation.json)为例，仓库根目录下的 `forge` 指[当前可执行文件](quick.md)。先备好[离线检查器的 r174 归档](game-review.md#本地复跑)。另需 Node 和本地 three@0.188.0，生成分枝时才加载其中的 TreeGenerator。用环境变量 `FORGE_TREE_PACKAGE` 指向已解包、包含 build 和 examples 的 three 目录，或让 Node 从当前模块正常解析这个版本。输出到新目录和新文件。

```sh
forge pack examples/vegetation.json out/trees
python3 scripts/inspector/preview_pack.py out/trees/pack.json \
  --three out/review/three-0.174.0.tgz --branches tools/branch@1.json \
  -o out/trees.html
```

多区时可并列传入多个区的 pack.json。可选[画风和渲染](look.md)与分枝单独切换配置。在生成页面时替换树的预览网格，原包、MoonBit 导出的 OBJ 和原配方保持原样。没有 Node 依赖时省略 `--branches`。Three.js 宿主也能直接导入 [branchGeometry](../scripts/trees/branch_geometry.mjs)，传入来自同一个 r188 的 THREE 和 TreeGenerator、实例的 params 和 seed、规则的 settings，使用返回的 positions、normals、colors、indices。

## 作者能改什么

复制[规则](../tools/branch@1.json)后改 settings，把副本路径传给 `--branches`。默认三层含主干，一层出 6 枝，下一层每枝再出 4 枝。分叉角依次为 70 和 56 度。每根枝梢加一簇低面数扁叶。树高、半径、收尖程度、树干色、树冠色取自排布和例外生效后的实例。树根与圆形占地不动。换区种子能重新长枝，换叶色不耗随机数。若主动改变原配方里的占地半径，排布时可用的抖动范围也会变。

- `levels` 为 2 到 4 的整数。逐层的 `children` 取 1 到 8 的整数，`branchAngle` 取 10 到 80 度。两个数组各写一至三项，末项可重复使用。
- 当前只处理已解析为 `forge/tree@1.0.0` 的有网格实例。其它版本、外部模型和地面维持原状。没有适用的树时给出错误。
- 离线页面最多 64 棵，一棵最多 64 根枝干、3000 个三角形。生成前估算上限，过密先减分叉数或层数。每个独立树形需要几何数据，远景保留原模型即可。

## 复测

在上面的单区命令后执行。第二条临时建两个区共享配方，检查 12 株的几何差异、西区单独换季、手改红树、东区重放、预算和版本保护。要保留输入和输出，给它追加 `--out 新目录`。

```sh
node scripts/trees/branch_test.mjs "$FORGE_TREE_PACKAGE" out/trees/pack.json
python3 scripts/trees/regions_test.py
```
