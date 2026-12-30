---
name: moon-asset-forge
description: 在 MoonAssetForge 中查找、编写和复用 MoonBit 部件与布局规则，隔离预览并精修单个实例，按分区导出布局、OBJ 和实时网格包。
---

## 先拿下一步

从当前问题开始。先看主体、主视角和要保留的地方。有自己的代码也可只借一项。限定一类用 `search --in 工具|资产|画风|渲染`。

在工具仓库根目录构建一次。切到目标项目后，用 `"$forge"` 加下方子命令。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
```

- **起形**　`search 自由起形` 拿能改的点，`search 连续起形` 在同一张稿里画多件。已有稿用 `guide --short 路径`。
- **细化**　先看大色块，局部试亮边。只改一件用 `locate 配方 部位 --params JSON --out 新稿.json`。没思路可用 `search 提高完成度`。
- **看图**　`show` 和 `locate` 保存新稿时加 `--preview` 或 `--compare 旧目录`。已有配方或 OBJ 用 `build 输入 新目录 --preview`。画风和渲染分开选。
- **复用**　`show @草稿.json --out 新稿.json` 可加 `--into 原稿.json` 拼入场景，或加 `--group 名称` 合成一件。规则用 `--with @树.json` 借它。

[本地新增用法，待实跑](docs/quick.md#从几笔轮廓到局部细化) · [最小配方](docs/agent-reference.md#从白盒到精修) · [完整用法](docs/agent-reference.md)
