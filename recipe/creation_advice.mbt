///|
/// Short answers to a visual problem. These are entry points to existing
/// actions, never catalog entries, automatic edits or judgments on a model.
fn creation_advice(
  word : String,
  offset : Int32,
  book : @forge.Catalog,
  tools_only : Bool,
  relief : Bool,
  has_art : Bool,
) -> Json? {
  let choices : Array[Json] = []
  let examples : Obj = Map([])
  fn offer(id : String, purpose : String, next : Json) -> Unit {
    choices.push({
      "kind": "technique",
      "id": id,
      "purpose": purpose,
      "next": next,
    })
  }
  fn inspect(purpose : String) -> Unit {
    offer("guide", purpose, ["guide", "--short", "路径"])
  }
  fn part(purpose : String) -> Unit {
    offer("locate", purpose, ["locate", "FILE", "部位"])
  }
  fn palette(purpose : String) -> Unit {
    offer("画风", purpose, ["search", "--in", "画风"])
  }
  fn light(purpose : String) -> Unit {
    offer("渲染", purpose, ["search", "--in", "渲染"])
  }
  fn far() -> Unit {
    offer(
      "detail",
      "要省面时从同一配方出远景包，保留近景原稿。",
      ["detail", "FILE", "NEW", "--level", "far"],
    )
  }
  fn example(label : String, purpose : String, draft : Json) -> Unit {
    examples[label] = draft
    offer(label, purpose, ["build", "草稿.json", "NEW", "--preview"])
  }
  fn drawing(label : String, purpose : String, parts : Obj) -> Unit {
    example(label, purpose, { "parts": Json::object(parts) })
  }
  fn draw(
    label : String,
    id : String,
    purpose : String,
    params : Json,
  ) -> Unit {
    if book.contains(id) {
      let parts : Obj = Map([])
      parts[label] = params
      drawing(label, purpose, parts)
    }
  }
  fn outline() -> Unit {
    draw(
      "剪影",
      "forge/sweep@1",
      "改 [x,y] 画闭合轮廓。去掉 smooth 留硬角，rim 改侧色。完整配方可直接填进 forge/sweep@1 的 params。",
      {
        "outline": [[-0.6, 0], [0.6, 0], [0.4, 0.9], [0, 0.65], [-0.55, 1]],
        "smooth": true,
        "depth": 0.12,
        "color": [84, 119, 145],
        "rim": [54, 75, 105],
      },
    )
  }
  fn accent(dark : Bool) -> Unit {
    guard book.contains("forge/sweep@1") && book.contains("forge/block@1") else {
      return
    }
    let (name, at, pin, color) : (String, String, String, Json) = if dark {
      ("暗缝", "门板.frontBottom", "bottom", [67, 52, 64])
    } else {
      ("亮边", "门板.frontTop", "top", [255, 239, 193])
    }
    let parts : Obj = {
      "门板": { "size": [1, 1.6, 0.12], "color": [96, 120, 149] },
    }
    parts[name] = {
      "at": at,
      "pin": pin,
      "fit": 0.76,
      "path": [[0, 0], [1, 0]],
      "width": [0.003, 0.028, 0.003],
      "color": color,
    }
    drawing(
      if word == "相对摆放" || word == "挂在上面" {
        "相对摆放"
      } else {
        name
      },
      "局部加一笔。只复制" +
      name +
      "到 parts，换掉 at 里的门板名，fit 随宽度缩放。",
      parts,
    )
  }
  fn turn() -> Unit {
    draw(
      "旋转剖面",
      "forge/lathe@1.0.0",
      "画半边再旋转。由下到上改 [高度比例,半径比例]。",
      { "profile": [[0, 0.7], [0.38, 1], [0.8, 0.38], [1, 0.48]] },
    )
  }
  fn edge() -> Unit {
    if relief {
      offer(
        "亮暗边",
        "只试亮暗边。复用模型，同机位看左右差别。",
        [
          "build", "初稿", "NEW", "--compare", "初稿", "--render", "relief@1",
        ],
      )
    }
  }
  match word {
    "街区规划"
    | "地图规划"
    | "区域设计"
    | "建筑风格"
    | "富人区"
    | "穷人区"
    | "建筑分区"
    | "区域规划"
    | "分区风格"
    | "小区规划"
    | "摆房子"
    | "街区"
    | "区域管理" =>
      if book.contains("forge/field@1") && book.contains("forge/block@1") {
        // Authored spaces, independent of the loading grid. Each batch can
        // swap its prototype or density without re-authoring the others.
        fn block(name : String, size : Json, color : Json) -> Json {
          {
            "id": name,
            "source": "forge/block@1",
            "params": { "size": size, "color": color },
          }
        }
        fn place(name : String, parcel : String, n : Int32) -> Json {
          {
            "id": name,
            "asset": name,
            "space": parcel,
            "rule": "forge/field@1",
            "params": {
              "rows": n,
              "columns": n,
              "turn": 0,
              "jitter": 0,
              "density": 1,
              "minScale": 1,
              "maxScale": 1,
            },
          }
        }
        examples["街区规划"] = {
          "format": 1,
          "seed": 320,
          "zones": { "width": 96, "depth": 48, "rows": 1, "columns": 1 },
          "land": {
            "gap": 1,
            "roads": [
              { "id": "中央路", "points": [[48, 3], [48, 45]], "width": 4 },
            ],
          },
          "spaces": [
            { "id": "江湾", "width": 44, "depth": 48 },
            { "id": "旧街", "position": [52, 0, 0], "width": 44, "depth": 48 },
          ],
          "assets": [
            block("临江楼", [14, 32, 12], [156, 184, 201]),
            block("街屋", [7, 11, 8], [185, 150, 123]),
          ],
          "scene": [
            place("临江楼", "江湾", 2),
            place("街屋", "旧街", 4),
          ],
        }
        offer(
          "街区规划",
          "先在 spaces 命名地块，分批定楼型、疏密与外观。搜隔壁找空位，单栋用 moves 或 edits。用 Atlas 按区查风格，见 docs/atlas.md。",
          ["world-plan", "草稿.json", "NEW"],
        )
      }
    "隔壁" | "邻居" | "找空位" | "旁边放房子" | "楼间距" =>
      offer(
        "land.space",
        "按现有主件占地向四边试位，gap 是净距（米）。指定 size 可试另一栋。只查不移动。起稿搜街区规划。",
        [
          "land", "PLAN", "--space", "{\"beside\":\"临江楼/r0c0\",\"gap\":2,\"size\":[4, 5]}",
        ],
      )
    "land.grass"
    | "草坪"
    | "铺草"
    | "铺草地"
    | "铺草坪"
    | "铺一片草地"
    | "铺满草"
    | "铺满草地"
    | "铺满草坪"
    | "草铺满"
    | "草地铺满"
    | "草坪铺满"
    | "自动铺草"
    | "自动铺草坪"
    | "自动铺草地" =>
      if book.contains("forge/grass@1.1.0") && book.contains("forge/mask@1") {
        examples["land.grass"] = {
          "format": 1,
          "seed": 811,
          "zones": { "width": 8, "depth": 6, "columns": 1, "rows": 1 },
          "land": { "grass": true },
          "assets": [],
          "scene": [],
        }
        offer(
          "land.grass",
          "全局计划加 land.grass=true 自动铺草，避开道路、水面和地基。局部铺用 255/0 网格。",
          ["world-plan", "草稿.json", "NEW"],
        )
      }
    "自动细化"
    | "自由起形"
    | "连续起形"
    | "多件起形"
    | "画多笔"
    | "自由造型"
    | "原创起形"
    | "怎么起形"
    | "自定义造型" =>
      if book.contains("forge/sweep@1") && book.contains("forge/lathe@1.0.0") {
        let parts : Obj = {
          "灯杆": {
            "path": [[0, 0], [0, 1], [0.55, 1.3], [0.7, 1]],
            "smooth": true,
            "width": 0.05,
            "color": [71, 88, 113],
          },
          "灯罩": {
            "at": "灯杆.end",
            "pin": "top",
            "profile": [[0, 1], [1, 0.35]],
            "radius": 0.26,
            "height": 0.22,
            "color": [255, 211, 127],
          },
        }
        if word == "自动细化" {
          example(
            "自动细化",
            "给 parts 草稿加 accents:true，为开口线补接头、平面轮廓加收边。单件加 accents:false 跳过。加 --draft 看原稿。",
            { "parts": Json::object(parts), "accents": true },
          )
        } else {
          drawing(
            "自由起形", "点连成线，灯罩跟着末点。可只留一笔，闭合轮廓搜「剪影」。",
            parts,
          )
        }
      } else if book.contains("forge/sweep@1") {
        outline()
      } else {
        turn()
      }
    "贴合"
    | "贴在上面"
    | "贴上去"
    | "贴在表面"
    | "看不见"
    | "被遮挡"
    | "沉下去" =>
      if book.contains("forge/block@1") {
        drawing(
          "贴在上面",
          "at 接底板顶面，随底板转。position 在板面上移动，想往里压或留缝搜「叠放」。",
          {
            "底板": {
              "size": [2, 0.16, 1.4],
              "pitch": 24,
              "color": [48, 98, 117],
            },
            "饰片": {
              "size": [1.1, 0.04, 0.32],
              "at": "底板.top",
              "position": [0, 0, 0.25],
              "color": [246, 202, 121],
            },
          },
        )
      }
    "叠放"
    | "堆叠"
    | "叠层"
    | "叠片"
    | "嵌入"
    | "留缝"
    | "一圈螺丝" =>
      if book.contains("forge/lathe@1.0.0") &&
        (word != "一圈螺丝" || book.contains("forge/ring@1.0.0")) {
        let parts : Obj = {
          "底座": { "radius": 0.1, "height": 0.04, "color": "#355264" },
          "顶帽": {
            "radius": 0.075,
            "height": 0.05,
            "sides": 6,
            "at": "底座.top",
            "position": if word == "留缝" {
              [0, 0.01, 0]
            } else {
              [0, -0.01, 0]
            },
            "color": "#F3B456",
          },
        }
        if word == "一圈螺丝" {
          example(
            word,
            "改 repeat.params.count 调数量，删掉 repeat 只留一颗。换成自己的稿用 search 环排 --with @稿.json。",
            {
              "parts": Json::object(parts),
              "repeat": {
                "rule": "forge/ring@1.0.0",
                "width": 1,
                "depth": 1,
                "params": { "count": 6 },
              },
            },
          )
        } else {
          drawing(
            "叠放", "改底座高度，顶帽跟着走。接 top 时，position 第二项为 0 贴齐，负数嵌入，正数留缝。",
            parts,
          )
        }
      }
    "相对摆放" | "挂在上面" => accent(false)
    "百叶窗"
    | "窗框"
    | "整组复制"
    | "整件复制"
    | "整组旋转"
    | "绕轴旋转"
    | "铰链" =>
      if book.contains("forge/block@1") {
        example(
          "整组复制",
          "parts 画一次，slots 定每组位置，pivot 从底心偏到铰链。改 窗/右 的 yaw 整扇转，改 窗/右/上 只动一片。",
          {
            "parts": {
              "框": { "size": [0.9, 1.38, 0.08], "color": "#16565B" },
              "上": {
                "size": [0.75, 0.19, 0.07],
                "position": [0, 1.07, 0.07],
                "pitch": 14,
                "color": "#7EC6A4",
              },
              "中上": {
                "asset": "上",
                "position": [0, 0.82, 0.07],
                "pitch": 14,
              },
              "中": {
                "asset": "上",
                "position": [0, 0.57, 0.07],
                "pitch": 14,
              },
              "中下": {
                "asset": "上",
                "position": [0, 0.32, 0.07],
                "pitch": 14,
              },
              "下": {
                "asset": "上",
                "position": [0, 0.07, 0.07],
                "pitch": 14,
              },
            },
            "repeat": {
              "id": "窗",
              "pivot": [-0.45, 0, 0],
              "slots": [
                { "key": "左", "position": [-1.0, 0, 0] },
                { "key": "右", "position": [0.1, 0, 0], "yaw": -28 },
              ],
            },
          },
        )
      }
    "成组"
    | "打组"
    | "组合"
    | "组合复用"
    | "拼成一件"
    | "组合零件" =>
      offer(
        "成组",
        "整份 parts 可直接用 search 环排 --with @草稿.json，或 show @草稿.json --into 主稿.json --at 底板.top。只取几件时给下方命令加多个 --id。",
        ["show", "@草稿.json", "--group", "名称", "--out", "NEW.json"],
      )
    "球" | "球体" | "圆球" | "椭球" =>
      draw(
        "球体",
        "forge/lathe@1.0.0",
        "用半径定球。写 height 可压扁或拉长，去掉 align 改用底部定位。",
        {
          "profile": "sphere",
          "radius": 0.5,
          "align": "center",
          "color": "#FFA882",
        },
      )
    "圆盘" | "圆柱" | "圆片" =>
      draw(
        "圆片",
        "forge/lathe@1.0.0",
        "底部中心定位。改 height 调厚薄，sides 调边数。",
        { "radius": 0.45, "height": 0.06, "sides": 24, "color": "#64A7A0" },
      )
    "管道" | "水管" | "圆管" | "弯头" | "弯管" =>
      draw(
        "弯管",
        "forge/sweep@1",
        "path 画中心线，diameter 是管外径，bend 是弯头中心线半径，单位为米。smoothNormals 平滑管壁反光，去掉 bend 留折角。两端可接 弯管.start 和 弯管.end。",
        {
          "path": [[0, 0], [0, 0.4], [2, 0.4], [2, 0]],
          "diameter": 0.14,
          "bend": 0.18,
          "smoothNormals": true,
          "color": "#AAB6BE",
        },
      )
    "风道" | "风管" =>
      draw(
        "风道",
        "forge/sweep@1",
        "width 和 depth 定矩形截面，bend 定弯头中心线半径。给风箱加 \"at\":\"风道.end\",\"pin\":\"left\"，把风箱左侧中心贴到管口。",
        {
          "path": [[0, 0], [0, 1], [1.8, 1]],
          "width": 0.38,
          "depth": 0.5,
          "bend": 0.35,
          "color": "#AAB6BE",
        },
      )
    "半圆" | "半圆弧" | "弧线" | "画弧线" | "圆弧" =>
      draw(
        "圆弧",
        "forge/sweep@1",
        "arc 填半径、起止角度。从 +X 朝 +Y 为正，一整圈用 0 到 360。两段相接只保留一个共用端点。",
        {
          "arc": if word.has_prefix("半圆") {
            [0.5, 0, 180]
          } else {
            [0.5, 20, 160]
          },
          "width": 0.04,
          "color": "#E8BA66",
        },
      )
    "花瓣" | "叶片" =>
      draw(
        "花瓣",
        "forge/sweep@1",
        "改外轮廓和厚度。rim 单独调侧面颜色，去掉 smooth 留折角。",
        {
          "outline": [
            [0, 0],
            [0.25, 0.42],
            [0.16, 0.8],
            [-0.12, 0.86],
            [-0.28, 0.48],
          ],
          "smooth": true,
          "depth": 0.06,
          "color": "#FFABAB",
          "rim": "#BA5469",
        },
      )
    "闭环" | "挂绳" | "闭合挂绳" | "闭合路径" =>
      draw(
        "闭合挂绳",
        "forge/sweep@1",
        "末点回到首点就闭合，首尾线宽保持一致。",
        {
          "path": [
            [0, 0],
            [0.36, 0.18],
            [0.23, 0.74],
            [0, 1],
            [-0.23, 0.74],
            [-0.36, 0.18],
            [0, 0],
          ],
          "width": 0.035,
          "smooth": true,
          "color": "#4D8291",
        },
      )
    "贴到曲面" | "曲面贴附" | "曲面挂接" | "贴眼睛" =>
      if book.contains("forge/lathe@1.0.0") {
        drawing(
          "曲面贴附",
          "at 填绕一圈的比例和高度比例，饰片底心贴住外壁。改头的 radius 看挂点跟随。",
          {
            "头": { "profile": "sphere", "radius": 0.5, "color": "#FFDAAB" },
            "左眼": {
              "radius": 0.055,
              "height": 0.024,
              "mount": "头",
              "at": [0.315, 0.55],
              "orient": "surface",
              "color": "#392F46",
            },
            "右眼": {
              "asset": "左眼",
              "mount": "头",
              "at": [0.185, 0.55],
              "orient": "surface",
            },
          },
        )
      }
    "剪影"
    | "画剪影"
    | "轮廓拉厚"
    | "自由轮廓"
    | "画轮廓"
    | "平滑轮廓"
    | "挤出" => outline()
    "双面"
    | "双面复制"
    | "正反面"
    | "背面"
    | "背面正读"
    | "局部例外" =>
      if book.contains("forge/block@1") && book.contains("forge/sweep@1") {
        drawing(
          "双面",
          "back 填正面部件名，自动换到背面，只写差异。这里仅让数字绕自己的原点转 180°，从背后看仍是 7。",
          {
            "底牌": {
              "size": [1.1, 1.2, 0.12],
              "align": "center",
              "color": "#355264",
            },
            "正条": {
              "size": [0.8, 0.07, 0.02],
              "at": "底牌.front",
              "position": [0, -0.45, 0],
              "color": "#F3B456",
            },
            "背条": { "back": "正条" },
            "正字": {
              "path": [[-0.21, 0.28], [0.21, 0.28], [-0.06, -0.28]],
              "width": 0.06,
              "steps": 1,
              "align": "drawing",
              "position": [0, 0.05, 0.085],
              "color": "#FFE6A6",
            },
            "背字": { "back": "正字", "yaw": 180, "color": "#5AF5D5" },
          },
        )
      }
    "沿线排列"
    | "沿路径排列"
    | "沿曲线排列"
    | "沿线挂件"
    | "沿线挂灯" =>
      if book.contains("forge/sweep@1") && book.contains("forge/block@1") {
        drawing(
          "沿线排列",
          "改 path，挂件跟着走。count 调数量，orient 改 path 随线转。已有整件用 search 沿线 --with @文件。",
          {
            "线": {
              "path": [[-1, 1], [0, 0.64], [1, 1]],
              "smooth": true,
              "width": 0.023,
              "color": "#253558",
            },
            "挂件": {
              "size": [0.14, 0.22, 0.14],
              "mount": "线",
              "pin": "top",
              "stations": { "count": 7, "from": 0.06, "to": 0.94 },
              "color": "#ED994A",
            },
          },
        )
      }
    "贴面排布" | "面板细节" | "近景细节" =>
      if book.contains("forge/block@1") {
        drawing(
          "贴面排布",
          "face 选盒体的 front、back、left、right、top 或 bottom。饰片 size 填 [面宽,凸起,面高]，count 填 [列,行]。只贴一片把 stations 换成 \"at\":[0.5,0.5]。",
          {
            "壳": { "size": [1.6, 1.2, 1.2], "color": "#394859" },
            "饰片": {
              "size": [0.24, 0.04, 0.22],
              "mount": "壳",
              "face": "front",
              "orient": "surface",
              "stations": {
                "count": [4, 3],
                "from": [0.125, 0.2],
                "to": [0.875, 0.8],
              },
              "color": "#9DB3C0",
            },
          },
        )
      }
    "曲面采样"
    | "表面采样"
    | "沿曲面铺鳞片"
    | "铺鳞片"
    | "曲面铺排"
    | "沿曲面排列"
    | "曲面阵列" =>
      if book.contains("forge/surface@1") && book.contains("forge/block@1") {
        drawing(
          "曲面采样",
          "stations 按 UV 批量放刚性饰片，orient 跟随法线。surface 草稿.json 面 0.5 0.5 取点。饰片不随面弯曲，连续曲面用 SDK 函数，见 docs/surface.md。",
          {
            "面": { "source": "forge/surface@1" },
            "饰片": {
              "size": [0.39, 0.04, 0.4],
              "mount": "面",
              "orient": "surface",
              "stations": {
                "count": [8, 4],
                "from": [0.0625, 0.125],
                "to": [0.9375, 0.875],
              },
              "color": "#339789",
            },
          },
        )
      }
    "pack"
    | "网格包"
    | "导出"
    | "外部脚本"
    | "交给自己的渲染器"
    | "保留部件名"
    | "三角形归属" =>
      offer(
        "pack",
        "保留实例 ID、父子变换、带色网格和材质。轻量包 examples/read_pack.py 示范用三角形查回 ID。只要 OBJ 用 build。",
        ["pack", "FILE", "NEW"],
      )
    "包边"
    | "线脚"
    | "沿线装饰"
    | "共用轮廓"
    | "变宽"
    | "发光条"
    | "分段装甲" =>
      if book.contains("forge/sweep@1") {
        let parts : Obj = {
          "主线": {
            "path": [[-1, 0], [0, 0.32], [1, 0]],
            "smooth": true,
            "width": [0.04, 0.32, 0.04],
            "depth": 0.06,
            "color": "#355264",
            "rim": "#1B2A43",
          },
          "亮条": {
            "path": "主线",
            "range": [0.22, 0.78],
            "offset": -0.045,
            "width": [0.008, 0.04, 0.008],
            "depth": 0.075,
            "color": "#5AF5D5",
          },
        }
        if book.contains("forge/lathe@1.0.0") {
          parts["圆钉"] = {
            "mount": "主线",
            "stations": { "count": 3, "from": 0.3, "to": 0.7 },
            "orient": "path",
            "offset": [0.05, 0.03, 0],
            "radius": 0.035,
            "height": 0.018,
            "color": "#F3B456",
          }
        }
        drawing(
          "包边", "改主线，装饰跟着走。亮条的 range 截取一段，offset 向左为正。每层可分别调宽厚，也能删掉。",
          parts,
        )
      }
    "画线"
    | "电线"
    | "弯线"
    | "笔触"
    | "画曲线"
    | "收尖"
    | "原坐标"
    | "线条错位" =>
      draw(
        "弯线",
        "forge/sweep@1",
        if word == "原坐标" || word == "线条错位" {
          "不写摆位时保留原坐标。加 position 平移时，在部件里写 \"align\":\"drawing\"，以绘图原点对齐。"
        } else {
          "线穿过各点，去掉 smooth 画折线。加 depth 单独调厚度。想让几层共用一条线搜「包边」。"
        },
        {
          "path": [[0, 0], [0.4, 0.25], [1, 0]],
          "smooth": true,
          "width": [0.005, 0.05, 0.005],
          "color": [84, 119, 145],
        },
      )
    "半边旋转" | "画瓶身" | "旋转剖面" | "上窄下宽" => turn()
    "拱面" | "翘起" | "画曲面" =>
      draw(
        "曲面",
        "forge/surface@1",
        "抬起薄片两侧。改跨度、进深和前后翘起量。",
        {
          "span": 1.4,
          "depth": 0.8,
          "lift": 0.22,
          "backLift": 0.05,
          "rise": 0.1,
        },
      )
    "挂布"
    | "窗帘"
    | "布料"
    | "布幔"
    | "布匹"
    | "褶皱"
    | "垂布" => {
      let cloth : Obj = {
        "span": 1.2,
        "depth": 2.4,
        "thickness": 0.016,
        "lift": 0.19,
        "backLift": 0.035,
        "rise": 0.28,
        "pitch": 90,
        "color": "#274E86",
        "edgeColor": "#F2DAA6",
      }
      let help = if word == "褶皱" || word == "垂布" {
        cloth["folds"] = 5
        "folds 调褶皱数量，0 关闭。foldDepth 调深浅，sag 调下摆垂差，单位为米。顶边固定，depth 是最大布长。"
      } else {
        "薄曲面转为竖直。span 调宽，depth 调长，lift 和 rise 控制卷边和弯度。加 folds:5 开启褶皱和垂坠。沿绳挂一排可搜「沿线排列」。"
      }
      draw("挂布", "forge/surface@1", help, Json::object(cloth))
    }
    "水面"
    | "水域"
    | "水流"
    | "浅水"
    | "浅滩"
    | "沿岸"
    | "岸边泡沫"
    | "水波纹"
    | "shallows" =>
      if book.contains("forge/block@1") {
        drawing(
          "水面",
          "先画水平水面。静帧看造型，仓库交互稿把水面材质映射到 shallows，接岸处自动起沫。本例只有水，可用 {\"finishes\":{\"default\":\"shallows\"}}。",
          { "水面": { "size": [6, 0.06, 4], "color": "#439CB0" } },
        )
      }
    "风动"
    | "风吹树"
    | "风吹草"
    | "树叶摇曳"
    | "草随风动"
    | "自动lod"
    | "树木lod"
    | "树lod"
    | "草地lod" => {
      let id = if word.contains("草") {
        "forge/grass@1.1.0"
      } else {
        "forge/tree@1.5.0"
      }
      if book.contains(id) {
        offer(
          "树草动态",
          "树草换材质也保留风和远近细节。用 pack 导出后打开仓库交互稿。机位里 wind 设 [0,0] 停风，lod 设 false 保留全模。",
          ["show", id, "--example"],
        )
      }
    }
    "同形" | "复制同形" | "复制同形资产" | "固定树形" =>
      if book.contains("forge/tree@1.5.0") {
        example(
          "同形",
          "树、草和岩石用相同的 params.shapeSeed 和造型参数固定形状。去掉 shapeSeed 恢复随机。已有交互稿可点选「复制同形资产」。",
          {
            "format": 1,
            "seed": 42,
            "assets": [
              {
                "id": "oak",
                "source": "forge/tree@1.5.0",
                "params": { "shapeSeed": 811 },
              },
            ],
            "scene": [
              { "id": "left", "asset": "oak" },
              { "id": "right", "asset": "oak", "position": [6, 0, 0] },
            ],
          },
        )
      }
    "空气透视"
    | "雾化"
    | "远景淡化"
    | "主体保色"
    | "突出主体"
    | "色彩分层" =>
      offer(
        "远景淡化",
        "--mist 0 到 1 让远景融入纸色，叠加 --keep 实例ID 保留主体原色和轮廓。配 --art 也可单独保色。",
        ["build", "FILE", "NEW", "--mist", "0.65"],
      )
    _ if tools_only => return None
    "优化" | "优化模型" => {
      offer(
        "细化",
        "想更精致，先找一处最影响观感的地方。",
        ["search", "提高完成度"],
      )
      light("只想试明暗和边缘，可沿用现有网格。")
      far()
    }
    "提高完成度"
    | "提升完成度"
    | "优化粗模"
    | "刻画"
    | "精致"
    | "糊弄"
    | "优化细节"
    | "不够精致"
    | "太廉价" => {
      if has_art {
        palette(
          "轮廓已定，想快速统一画面就选画风。用已有模型试，不改原稿。",
        )
      }
      edge()
      if !relief {
        offer(
          "看图",
          "先看大色块和轮廓，拉开粘连处的空隙。",
          ["build", "输入", "NEW", "--preview"],
        )
      }
      offer(
        "局部",
        "剪影可加深侧面 rim，局部搜「亮边」或「暗缝」。背景太抢眼搜「空气透视」。",
        ["build", "二稿.json", "NEW", "--compare", "初稿"],
      )
    }
    "暗缝" | "画暗缝" => accent(true)
    "太平" | "太平了" | "没层次" | "缺乏层次" => {
      edge()
      light(
        "先分亮面和暗面。桌底、檐下留一块连起来的暗形，少描几条缝。",
      )
      inspect(
        "光影够了还平，试着让一件东西伸出轮廓，另一件退进阴影。",
      )
    }
    "太碎" | "太花" | "杂乱" | "太乱" => {
      palette(
        "缩小看，先把相邻的小色块并成大面，只留一处强对比。",
      )
      part(
        "把次要零件的颜色靠向底色。缩小再看，仍抢眼才考虑删形。",
      )
    }
    "ai感" | "太像ai" | "没特色" | "没有特色" | "独特画风" => {
      palette(
        "从参考挑一处想保留的偏好，比如故意压扁的比例或一块不打光的纯色。",
      )
      inspect(
        "同一机位只改一件事。试试去掉一层装饰，看那个特征还能不能认出来。",
      )
    }
    "亮边" | "局部亮边" => accent(false)
    "边缘太硬" => {
      edge()
      part(
        "近景要真圆角，选一个顶层白盒，用 bevel 调倒角。",
      )
    }
    "太空了" | "太空旷" | "太整齐" | "重复感" => {
      offer(
        "成团",
        "同一件先试疏密和留白。两三处成团，空出主路或视线。",
        ["search", "--in", "工具", "成团"],
      )
      part("只改靠近镜头的几件。远处沿用已有组合。")
    }
    "上色" | "怎么上色" | "着色" => {
      part(
        "只改一件，找到部位后加 --params 和 --out 写出副本。",
      )
      palette("想看全图配色，就在预览里试一版。")
      offer(
        "外观",
        "想让一批物件共用一套材料或季节变化，查已有外观配方。",
        ["search", "--in", "资产", "外观"],
      )
    }
    "只改渲染" | "换渲染" =>
      light(
        "复用已有 OBJ 或 pack，选 --render ID。看写实材质时保留 --art real@1 和 --views。",
      )
    "预览" | "出图" | "渲染预览" | "怎么渲染" | "试光" => {
      offer("看图", "草稿、配方或 OBJ 直接看图。", [
        "build", "输入", "NEW", "--preview",
      ])
      light("想先选光影或描边，再带到粗稿上。")
    }
    "保留精修"
    | "保留修改"
    | "重新生成"
    | "重生成"
    | "迁移修改" =>
      offer(
        "reapply",
        "脚本重新生成后，带走你改过的 parts 字段。原稿是精修前的生成稿。只有 edits 时省略 --base 原稿.json。",
        [
          "reapply", "精修稿.json", "新生成稿.json", "合稿.json", "--base",
          "原稿.json",
        ],
      )
    "减面" | "省面" | "面太多" | "性能优化" => far()
    _ => return None
  }
  let total = choices.length()
  if total == 0 {
    return None
  }
  let hits = choices[offset.min(total):].to_owned()
  let out : Obj = {
    "section": "工具",
    "total": total,
    "hits": Json::array(hits),
    "nextOffset": null,
  }
  let provide : Obj = Map([])
  for hit in hits {
    guard hit is Object(row) else { continue }
    match row.get("id") {
      Some(String(id)) if examples.contains(id) => {
        out["example"] = examples[id]
        provide["草稿.json"] = "搜索时加 --out 草稿.json 就能保存 example"
        provide["NEW"] = if id == "land.grass" || id == "街区规划" {
          "新目录。导出模型用 world-build NEW/world.json 模型目录 r0c0"
        } else {
          "新目录。改稿把 --preview 换成 --compare 旧目录"
        }
      }
      Some(String("land.space")) =>
        provide["PLAN"] = "原计划。将临江楼/r0c0 换成要参照的主槽键"
      Some(String("成组")) => {
        provide["@草稿.json"] = "带 @ 的源配方路径"
        provide["NEW.json"] = "新的组合配方"
        provide["名称"] = "未被占用的组合名"
      }
      Some(String("guide")) =>
        provide["路径"] = "配方、Forge OBJ 或 pack.json"
      Some(String("locate")) => {
        provide["FILE"] = "源配方"
        provide["部位"] = "物件或零件名"
      }
      Some(String("亮暗边" | "局部" as id)) => {
        if id == "局部" {
          provide["二稿.json"] = "改过的草稿副本"
        }
        provide["初稿"] = "原预览目录或 OBJ"
        provide["NEW"] = "新目录"
      }
      Some(String("看图")) => {
        provide["输入"] = "草稿、配方或已有 Forge OBJ"
        provide["NEW"] = "新目录"
      }
      Some(String("detail" | "pack" | "远景淡化")) => {
        provide["FILE"] = "源配方"
        provide["NEW"] = "新目录"
      }
      _ => ()
    }
  }
  if !provide.is_empty() {
    out["provide"] = Json::object(provide)
  }
  Some(Json::object(out))
}
