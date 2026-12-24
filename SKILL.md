---
name: moon-asset-forge
description: 在 MoonAssetForge 项目内发现并引用已有资产、嵌套布局、局部精修和导出不依赖游戏引擎的场景。
---

## 从一个搜索词开始

进入仓库根目录，首次安装见 [README](README.md)。下面的 shell 变量只在当前终端有效。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
"$forge" list 双砖
"$forge" show weave:pair@1
"$forge" list 环形
"$forge" show forge/ring@1.0.0
```

目录读取当前工作目录的 project 和 examples 两个目录第一层的小写 .json 文件，另加显式登记的生成器和规则。用完整的「命名空间:名称@版本」区分同名资产。show 的 example 是可直接运行的项目引用示例。能力的 example 是可放进配方的片段。

## 在另一份配方引用已有路段

```sh
mkdir -p out
"$forge" show paths:panel@1
cat > out/my-walk.json <<'JSON'
{
  "format":1, "seed":42,
  "assets":[{"id":"slab","ref":"paths:panel@1"}],
  "scene":[{"id":"walk","asset":"slab","rule":"forge/pave@1.0.0","width":2.16,"depth":0.96}]
}
JSON
"$forge" find out/my-walk.json slab
"$forge" build out/my-walk.json out/walk-default
```

在根对象加 `"edits":[{"id":"walk/r0c1","asset":"slab","params":{"color":[195,104,55],"rules":{"floor":{"alternate":false}}}}]` 即可只改一段。组合的 rules 以直接子规则 ID 为键。要让所有引用一起变，改共享定义。只影响本配方的同名预设时，改 ref 旁的 params。

## 精修与交付

```sh
"$forge" find examples/orrery.json /planet
"$forge" show atlas:body@1
"$forge" check examples/orrery-edited.json
"$forge" freeze examples/orrery-edited.json > out/locked.json
"$forge" build out/locked.json out/clock
"$forge" layout examples/vegetation-external.json out/trees
```

用 find 返回的 edit 模板，保留 id 和 asset，填写 params 后加入根级 edits。查看 show 的 instanceEdit。形态变化须保持排布尺寸、圆形占地和锚点不变。改变占地时新建独立预设并重新布局，或单独给它明确位置。更换拓扑后复核目标。外部模型走 layout。保留源配方和 freeze 的快照，并使用不同输出目录。

## 什么时候写代码

先查 [现有能力和示例](docs/workflow.md)。调参、引用和嵌套不能解决时，按 [扩展测试](tests/extension_test.mbt) 的 diamond 和 center 示例实现 MoonBit 登记项。生成器分别提供占地与网格函数。规则接收空间与占地，返回有稳定键的变换。用 fields 声明默认值、约束和用途，通过 `@forge.register` 加入应用目录并重编译。运行 `moon test --target native` 和 `python3 scripts/acceptance.py`。
