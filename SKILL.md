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

- **起形**　`search 自由起形` 拿能改的点。也可搜 `旅行箱 占位` 或 `松树 林地`。按需选一条 `next`，接手旧稿用 `guide --short 路径`。
- **复用**　给 `show` 加 `--out 新稿.json` 保存，加 `--into 原稿.json` 拼入场景。重复物先做一件，规则用 `--with @树.json` 借它。
- **看图**　`build 配方 新目录 --preview` 也能传已有 OBJ。画风和渲染分开选。下一稿加 `--compare 旧目录` 同机位复看。
- **细化**　主视角试色块或亮边，转面穿帮再补实体。搜 `提高完成度` 或 `太碎`。只改一件用 `locate 配方 部位 --params JSON --out 新稿.json`。

[本地新增用法，待实跑](docs/quick.md#从几笔轮廓到局部细化) · [最小配方](docs/agent-reference.md#从白盒到精修) · [完整用法](docs/agent-reference.md)
