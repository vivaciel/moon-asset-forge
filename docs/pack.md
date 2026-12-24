# 实时宿主接口 v1

在仓库根目录执行，详见[分区流程](world.md)。

```sh
export PATH="$HOME/.moon/bin:$PATH"
moon build --target native --debug
forge=_build/native/debug/build/cmd/forge/forge.exe
mkdir -p out
"$forge" pack examples/lamp-row.json out/rt
"$forge" world-pack worlds/avenue.json out/rt b00
"$forge" world-pack worlds/avenue.json out/rt b00 worlds/style.json
"$forge" pack examples/luggage.json out/rt-case worlds/lacquer.json
```

普通配方输出 `out/rt/pack.json`，分区输出 `out/rt/pack-b00.json`。两种命令末尾均可加独立样式绑定表路径。清单可直接按 JSON 读取。

- 顶层继承 layout.json 的 format 1、assets、instances、米制右手 +Y 向上、前方 −Z、四元数 XYZW，新增 packVersion 1、zone、meshes、materials。普通配方 zone 为 null，分区 zone 有 id、position、rotation、scale、seed。场景根节点挂到分区变换下。跨区键用 zone.id 加斜线和实例 id。
- instances 每行原有 id、asset、parent、position、rotation、scale、seed、params 均保留。先按父子关系建变换树。mesh 为原型 ID 时绘制网格，material 为材质键。缺失 mesh 且有 external 和 version 时按宿主资源加载，模型先减去 resourceAnchor 数组再应用节点变换。二者都没有时只建空节点。用外部模型替换整组时仍保留后代路径，但后代不再提供 mesh 或 external。按节点字段绘制，不要从资产表重复实例化。
- meshes 为原型 ID 到相对清单目录的文件路径，如 `{"m123":"meshes/m123.json"}`。网格 JSON 的 positions、normals、colors 是平铺 XYZ 或 RGB 数组，每顶点各三个数，indices 是从零起算的三角形索引，外侧逆时针。原型已扣除自身锚点，宿主无需再次减 anchor。颜色为 0–1 sRGB，转线性后乘材质底色。不同区可共用同一个输出目录。
- materials 为键到对象，字段 baseColor 为 0–1 sRGB 三元组，roughness、metallic 为 0–1 数值。默认键 default，白色、0.8、0。键也可用于查找宿主自有材质。按网格和材质共同分批。

绑定表示意

```json
{
  "materials":{"clay":{"baseColor":[1,0.84,0.68],"roughness":0.65,"metallic":0}},
  "sources":{"forge/brick@1.0.0":{"material":"clay"}},
  "assets":{"pine":{"external":"forest/pine","version":"2","anchor":[0,0,0]}},
  "paths":{"lights/mark1/glass":{"material":"clay"}}
}
```

材质从父件继承，再按算法完整 ID（sources）、命名材质槽（slots）、本地资产名（assets）、区内实例路径（paths）依次匹配，后者覆盖前者。每项可指定 material，或 external 与 version，也可两者都给。替换时可传模型原生 anchor，默认零。绑定表可复用于多个区，未命中键不影响其他区。

## 一次精修应用到整组物体

![固定视角，左为窄边，右为加大圆角的两只旅行箱](luggage-pair.png)

图由两份导出的 OBJ 重建。左图将共享预设改为 0.002 米、1 段，右图为 0.045 米、2 段，薄件会自动缩小半径。预览脚本采用面法线。连续法线、金属度和粗糙度只在实时包中提供给宿主。

- 搜索倒角，查看 `forge/rounded-box@1`。可用 [library.rounded_box](../library/bevel.mbt) 直接生成底面中心锚定的盒体，或调用已登记部件并设置 bevel、segments、smooth。圆角仅适用于盒体。默认连续法线，smooth 设为 false 可看分面。自定义模型可在 c.part 传 normal 回调，输入为模型空间顶点，返回方向。未提供时按面生成法线。
- [旅行箱](../project/case.mbt) 给不同子件调用 with_slot。每个可绘制节点有一个材质槽，分材质时将几何拆为具名子件。[样式](../worlds/lacquer.json) 把槽指向可复用材质，并给右箱锁扣单独指定玉石。修改 [共享定义](../project/atelier.json) 中的 segments 或 bevel，再构建[行李配方](../examples/luggage.json)，两个箱子的边缘一起变化，右箱红漆和锁扣覆盖仍保留。改变算法时可登记新版本，显式更新共享定义的 source。子件改名后必须复核旧路径。
- SDK 在 [测试](../tests/parts_test.mbt) 调用 scene.pack(style~)。返回 manifest 和以原型 ID 为键的 meshes 字符串表。按 manifest.meshes 指定路径保存。CLI 已实现写盘与已有原型内容核对。
- 原型按最终的局部位置、法线、颜色、索引序列确定。种子不同但实际输出一样可以复用。颜色变化也会产生新原型。匹配时比较完整内容，冲突报错。共用目录能复用文件，生成阶段仍逐个执行绘制。每区按实例累计原始网格至多 50 万顶点和 100 万三角形，分面可能拆点，去重后的原型 JSON 合计至多 128 MiB。
- 未提供纹理、UV、切线、蒙皮、自动 LOD 或引擎插件。外部资源绑定只给逻辑键和版本，宿主负责加载、验证尺寸并报告缺失项。替换不会重算原配方占地，尺寸改变时先改资产定义再布局。
