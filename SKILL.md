---
name: moon-asset-forge
description: 在 MoonAssetForge 中查找、编写和复用 MoonBit 部件与布局规则，隔离预览并精修单个实例，按分区导出布局、OBJ 和实时网格包。
---

## 先拿下一步

从当前问题开始。先看主体、主视角和要保留的地方。有自己的代码也可只借一项。

在工具仓库根目录构建一次。切到目标项目后，用 `"$forge"` 加下方子命令。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge="$PWD/_build/native/debug/build/cmd/forge/forge.exe"
```

- 从零起形用 `search 旅行箱 占位`，做一片林子用 `search 松树 林地`。先看轮廓和空隙，重复的东西先做一个。
- 有配方、OBJ 或包就用 `guide --short 路径`。看 `next`，按 `provide` 替换占位词。`build` 和 `pack` 返回的预览命令可跳过。
- 有参考可先看 `search --in 画风` 的比例与主次，粗模就能试 `search --in 渲染`。换个角度会穿帮就补实体，只看正面可试色块或亮边。同机位复看，够用就停，留下可编辑源。
- 查现成做法用 `search --in 工具` 或 `search --in 资产`。卡住时用 `search 太平`、`search 太碎` 或 `search 提高完成度`。

[最小配方](docs/agent-reference.md#从白盒到精修) · [单件精修](docs/agent-reference.md#单件精修) · [速查](docs/quick.md) · [完整用法](docs/agent-reference.md)
