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

- **起形**　搜 `search 旅行箱 占位` 或 `search 松树 林地`。看 `next`，接手旧稿可用 `guide --short 路径`。重复物先做一个。
- **复用**　给 `show` 加 `--out 新稿.json` 保存，加 `--into 原稿.json` 直接拼入场景。规则可用 `--with @树.json` 借自己的单件。
- **看图**　`build 配方 新目录 --preview`，也能传已有 OBJ。画风和渲染各自选，下一稿用 `--compare 旧目录` 同机位复看。只要模型可省预览。
- **挑重点**　先看轮廓和空隙，转面穿帮再补实体，正面可试色块或亮边。卡住搜 `太平` 或 `太碎`。限定一类用 `search --in 工具|资产|画风|渲染`。

[本地新增用法，待实跑](docs/quick.md#把自己的物件加进现有场景) · [最小配方](docs/agent-reference.md#从白盒到精修) · [完整用法](docs/agent-reference.md)
