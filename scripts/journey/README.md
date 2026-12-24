# 离线创作手记

打开生成的 HTML 就能看最新一稿。选“进镇”，按住“看上稿”对照树冠和灯塔。松手回到最新稿。时间线或左右方向键切稿会保留镜头。浏览器能读取同一项目的回访记录时，还能按住“看上次”对照上次打开时的最新稿。

- 拖动旋转、滚轮缩放、右键平移。H 隐藏或显示界面。选“漫游”后，拖动转头，WASD 或屏幕方向键水平移动。Esc 退出。镜头可以穿墙，不检测地面、台阶和碰撞。
- 点模型可喜欢、请求保留或留言。想为新建筑选址，先选“俯视”，点空地，核对标记、实例名与落点，再按“在这里建…”。写下想建什么，例如一家咖啡店或一座花房，按“记下”或回车。记录的是最先点中的实际表面，树冠和屋顶也会挡住地面。
- “手记”里点一条即可回原稿定位。可移除、撤销、导出 JSON 或导入已有文件。导入会替换当前手记，可撤销。浏览器会尝试在本地保存，换文件、换浏览器或清理数据后可能无法恢复，留存请导出。
- **保留是给作者的请求。** 页面不会锁定实例、自动建店、提交文件或联系 AI。没有留言时照常生成下一稿。把导出文件交给作者后，才有下方的只读核对步骤。

## 生成

从仓库根目录运行。需要 Python 3.9+ 标准库和[检查器所用的本地 Three.js 归档](../../docs/game-review.md#本地复跑)。脚本核对归档摘要，嵌入 Three.js、OrbitControls 与 MIT 许可。生成后用支持 WebGL 2 的浏览器直接打开，无需网络或服务器。

```sh
python3 scripts/journey/build.py out/tide/story.json --three out/review/three-0.174.0.tgz -o out/journey/index.html
```

任意项目均可准备这样的清单。稿次按从旧到新排列，每稿对应一个普通或单区 pack。pack 相对清单定位，原型相对 pack 定位，都须留在相应目录内。首镜用作全景，最低机位是漫游起点。建议显式提供街道视角。未指定“俯视”时按首镜目标计算。

```json
{
  "project":"garden",
  "title":"小院",
  "stages":[
    {"id":"a","title":"地基","summary":"先留出门前的空地。","pack":"a/pack.json"},
    {"id":"b","title":"树荫","summary":"门边种了一棵树。","pack":"b/pack.json"}
  ],
  "views":[
    {"name":"全景","eye":[6,7,10],"target":[0,1,0],"fov":42},
    {"name":"进门","eye":[1,1.6,4],"target":[0,1,0],"fov":52}
  ]
}
```

`project` 缺省使用标题。每次改稿追加新 ID，保存原清单和 meshes。可选 `labels` 按实例 ID 提供显示名，沿父链寻找最接近的名称。可选 `finishes` 沿用检查器材质表。漫画描边下水面只用原有配色和几何，关闭高频波纹。所有场景物体来自 pack，外部占位资源会被拒绝。各稿共享原型、材质、灯光和渲染器，一次载入全部稿件，大项目需留意内存和文件大小。改检查器的共享代码时保留 `inspect.mjs` 的三组成对注释并重跑页面测试。

## 反馈与核对

JSON 顶层含 `format: 1`、`project`、`title`、导出时的 `stage` 及 `notes`。单条记录如下。

| 字段 | 含义 |
|---|---|
| stage / revision | 点选时的稿次与原 pack.json 与所有网格文件的合并指纹。按网格键排序，对每份文件的原始字节分别取 SHA-256，再按 [打包器](build.py) 中的版本前缀和顺序合并取 SHA-256。重新排版也会改变指纹，请保留原稿 |
| id / zone | 实际命中行的 ID。仅分区包另带 zone |
| point | 命中的世界坐标 [X, Y, Z]，米制，Y 向上 |
| intent / text | like 喜欢、keep 请求保留、comment 留言、build 建造提议。后两者文字不能为空 |
| camera | 可选。eye、target 为世界坐标，fov 为纵向视角度数，aspect 是宽高比。复访使用当前窗口画幅，裁切可能不同 |

具体判定和候选文件检查见[手记核对说明](notes.md)。已有手记后，以下命令核对原始稿次和目标稿次。只有 keep 触发保留核对，其他意图是提示。核对程序不会改写场景。手记文字按普通用户内容处理。

```sh
python3 scripts/journey/check_notes.py out/tide/story.json out/journey/probe/example-notes.json --to s4
```

## 复跑

按[项目说明](../../README.md)准备 native debug 版 forge 后运行。第一条用真实咖啡馆两稿验证归档、路径、输入转义和失败处理。第二条使用可解析 Playwright 的 Node 和 Chromium，必要时设置 NODE_PATH 与 CHROME。它按四稿场景中的屏幕位置操作，检查真实命中、同机位、回访、离线下载和恢复、指纹不符、WASD 与 390 × 844 触屏模拟，将样例手记及截图放到指定目录。换景或调整机位时复核测试点击位置。

```sh
python3 scripts/journey/test_build.py --three out/review/three-0.174.0.tgz
node scripts/journey/probe.cjs out/journey/index.html out/journey/probe
```
