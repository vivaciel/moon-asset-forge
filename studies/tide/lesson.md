# 项目经验 · 进镇看塔灯

**检索词**　行道树、树冠、遮挡、入口、灯塔、路线、局部修剪。适用条件是路上要连续看见同一个地标。若设计目标是过桥才揭晓，先定义该遮住和该露出的机位。

## 失败过的改法

从第三稿的玩家视角看 `beacon/lens`。入口的投影点全部落在 `avenue/mark1` 这棵香樟上。第一稿只把树高从 5.1 米减到 2.34 米。入口看得见了，走到树旁眼睛反而钻进了树冠的高度范围。第二稿保持 1.24 米占地半径和树根位置，另将收冠比例从 0.21 提到 0.59。尝试把半径改为 0.68 米的方案被当前槽位规则拒绝。

| 照相点 | 原稿可见像素 | 只修矮 | 修矮且收冠 | 透镜独立投影 |
| --- | ---: | ---: | ---: | ---: |
| x18 | 3 | 64 | 64 | 134 |
| x17 入口 | 0 | 77 | 77 | 138 |
| x15 | 0 | 82 | 82 | 150 |
| x13 | 0 | 85 | 85 | 183 |
| x11 | 100 | 96 | 100 | 202 |
| x10 树旁 | 117 | 0 | 117 | 227 |
| x9 | 115 | 115 | 115 | 248 |
| x8 | 142 | 142 | 142 | 264 |

**留下的是检验方法。** 从同一份原稿出发，先检查其他实例和槽位，再看全部重要机位有没有退步。收冠稿四处改善、四处不变。再把咖啡馆、灯和船放回第四稿，八处数值仍一致。灯塔自己的栏杆、挑檐和框架保留。无需拆掉所有遮挡物来追求满分。

相机高度 2.85 米是世界坐标，脚下路面约 1.2 米。[八个机位](walk.json)朝同一方向观察，逐点取样，分辨率 320 × 180。换路线、玩家身高、分辨率、目标形状、宿主或天气后需要重查。可见不能证明可辨认、可达或美观。

## 复查这次选择

先按[四稿建造步骤](README.md)生成海湾，激活[观察器](../../docs/observation.md)所用的 Python 环境。下例使用当前项目本地虚拟环境。只读数字可去掉 `-o` 与对应目录。工作目录需新建。

```sh
forge=_build/native/debug/build/cmd/forge/forge.exe
py=out/viewer/bin/python
d=$(mktemp -d out/tree.XXXXXX)
"$forge" focus out/tide/s3/recipe.json avenue/mark1 "$d/tree"
printf '%s\n' '[{"id":"low","edit":{".":{"height":2.34}}},{"id":"trim","edit":{".":{"height":2.34,"taper":0.59}}}]' > "$d/variants.json"
"$forge" focus-options "$d/tree" "$d/variants.json" "$d/trials" --layout
for k in low trim; do
  trial="$d/trials/rounds/$k"
  "$forge" focus-apply "$trial"
  "$forge" pack "$trial/result.json" "$trial/built" out/tide/s3/style.json
  "$py" scripts/sightline.py --before out/tide/s3/pack.json --after "$trial/built/pack.json" \
    --watch beacon/lens --views studies/tide/walk.json -o "$d/$k"
done
"$py" scripts/sightline.py --before out/tide/s3/pack.json --after out/tide/s4/pack.json \
  --watch beacon/lens --views studies/tide/walk.json -o "$d/final"
```

在 `report.json` 中先看 `regressed` 和 `uncertain`，再看具体机位。`low` 应列出 x11、x10 的退步。`trim` 和 `final` 应无退步和未知。`002` 是入口，`006` 是树旁。图片源自 pack 透视检查。要看漫画描边和实时阴影，请打开[离线回顾页](../../scripts/journey/README.md)对照。
