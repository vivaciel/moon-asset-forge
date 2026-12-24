# 实时宿主接口 v1

在仓库根目录用 native debug 的 forge 执行。下列为接口约定，验证记录另列。

```sh
forge pack examples/lamp-row.json out/rt
forge world-pack worlds/avenue.json out/rt b00
forge world-pack worlds/avenue.json out/rt b00 worlds/style.json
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

按算法完整 ID、当地资产名、区内实例路径依次匹配，后者覆盖前者。每项可指定 material，或 external 与 version，也可两者都给。替换时可传模型原生 anchor，默认零。绑定表可复用于多个区，未命中键不影响其他区。
