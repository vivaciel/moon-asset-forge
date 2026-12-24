---
name: moon-asset-forge
description: 在已检出的 MoonAssetForge 仓库中查找、复用、检查和导出程序化资产及布局。
---

## 先找再改

从仓库根目录运行，确保 MoonBit 在 PATH 中。首次启动见 README。

1. 运行 `moon run cmd/forge --target native -- list pair examples/weave.json`，先查配方内已有的组合或预设。将搜索词与配方路径换成当前项目的值。省去路径时只查能力目录。
2. 用 `moon run cmd/forge --target native -- show forge/pave@1.0.0` 核对兼容条件、可调字段和示例。按精确 ID 引用。保留旧配方，用副本演示升级。
3. 需要编织纹时复用 `examples/weave.json` 的 blue、pair 和 path。改 path 的 width、depth 或 yaw 即可重排。仅改一条路的色彩时给这条路加 `"override":{"color":[178,83,53]}`，共享调色则改 blue.params.color。
4. 执行 `moon run cmd/forge --target native -- check examples/weave.json`。核对尺寸、数量与警告。独立实例的定点修改放进 edits，同时写目标 id、预期 asset 和 params。
5. 用 `moon run cmd/forge --target native -- build examples/weave.json out` 生成 OBJ 和布局。外部资源只跑 `moon run cmd/forge --target native -- layout examples/vegetation-external.json out/trees`。选择独立输出目录。

## 需要新算法时

参考 [独立扩展包](tests/extension_test.mbt) 的 diamond 和 center。生成器分别提供占地描述与网格函数。规则接收空间和占地，返回稳定键及变换。参数统一登记到 fields，尺寸类字段禁止外观覆盖。通过 `@forge.register` 加入应用目录，再编译。核心包无须知道新名字。

运行 `moon test --target native` 和 `python3 scripts/acceptance.py`，保留正常、失败以及原场景回归结果。对外报告实际输出路径、实例数、警告和无法导出的外部资源。
