///|
/// Short answers to a visual problem. These are entry points to existing
/// actions, never catalog entries, automatic edits or judgments on a model.
fn creation_advice(
  word : String,
  offset : Int32,
  book : @forge.Catalog,
  tools_only : Bool,
  relief : Bool,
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
  fn drawing(label : String, purpose : String, parts : Obj) -> Unit {
    examples[label] = { "parts": Json::object(parts) }
    offer(label, purpose, ["build", "草稿.json", "NEW", "--preview"])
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
      "画闭合剪影。改正面 [x,y] 和厚度，凹形也可以。",
      {
        "outline": [[-0.6, 0], [0.6, 0], [0.4, 0.9], [0, 0.65], [-0.55, 1]],
        "depth": 0.12,
        "color": [84, 119, 145],
      },
    )
  }
  fn stroke(accent : Json?) -> Unit {
    let p : Obj = {
      "path": [[0, 0], [0.3, 0.6], [0.72, 0.2], [1, 0.5]],
      "bezier": true,
      "width": 0.04,
      "color": [84, 119, 145],
    }
    let hint = if accent is Some(rgb) {
      p["color"] = rgb
      p["stations"] = [
        { "at": 0, "profile": "main", "scale": 0.1 },
        { "at": 0.45, "profile": "main" },
        { "at": 1, "profile": "main", "scale": 0.1 },
      ]
      "画收尖的色条。可把这笔加到原稿的 parts 里，用 at 指定位置。"
    } else {
      "画一笔弯线。改四个 [x,y] 控制点和线宽，去掉 bezier 可画折线。"
    }
    draw("弯线", "forge/sweep@1", hint, Json::object(p))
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
        "试一侧亮边和背侧暗边，保留原模型和配色。",
        ["build", "输入", "NEW", "--render", "relief@1"],
      )
    }
  }
  match word {
    "自由起形"
    | "连续起形"
    | "多件起形"
    | "画多笔"
    | "自由造型"
    | "原创起形"
    | "怎么起形"
    | "自定义造型" =>
      if book.contains("forge/sweep@1") && book.contains("forge/lathe@1.0.0") {
        drawing(
          "自由起形",
          "改点画弯线，改剖面画灯罩。可只留一件，也可继续加笔。闭合轮廓搜「剪影」。",
          {
            "灯杆": {
              "path": [[0, 0], [0, 1], [0.55, 1.3], [0.7, 1]],
              "bezier": true,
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
          },
        )
      } else if book.contains("forge/sweep@1") {
        outline()
      } else {
        turn()
      }
    "相对摆放" | "挂在上面" => {
      if !book.contains("forge/block@1") {
        return None
      }
      drawing(
        "相对摆放",
        "at 指定对齐处，fit 按门板宽度等比缩放亮边。",
        {
          "门板": { "size": [1, 1.6, 0.12], "color": [96, 120, 149] },
          "亮边": {
            "size": [1, 0.025, 0.008],
            "color": [255, 234, 182],
            "at": "门板.frontTop",
            "fit": 0.76,
          },
        },
      )
    }
    "成组" | "打组" | "组合复用" | "拼成一件" =>
      offer(
        "成组",
        "把整稿变成一件。只取几件可重复加 --id，复用时用 --with @新稿。",
        ["show", "@草稿.json", "--group", "名称", "--out", "NEW.json"],
      )
    "剪影"
    | "画剪影"
    | "轮廓拉厚"
    | "自由轮廓"
    | "画轮廓"
    | "挤出" => outline()
    "画线" | "弯线" | "画弧线" | "笔触" | "画曲线" => stroke(None)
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
    _ if tools_only => return None
    "优化" | "优化模型" | "优化粗模" => {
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
    | "刻画"
    | "精致"
    | "糊弄"
    | "优化细节"
    | "不够精致"
    | "太廉价" => {
      edge()
      inspect(
        "缩小看轮廓。主体和背景粘在一起，先挪出一条空隙。",
      )
      if !relief {
        light("物件像漂着，先看接地处的投影和朝向。")
      }
      part(
        "转面会露馅就补实体。只看正面可先试一条亮边或一小块跳色。",
      )
    }
    "暗缝" | "画暗缝" => {
      stroke(Some([67, 52, 64]))
      edge()
    }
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
    "亮边" | "局部亮边" | "边缘太硬" => {
      edge()
      part(
        "近景要真圆角，选一个顶层白盒，用 bevel 调倒角。",
      )
      stroke(Some([255, 239, 193]))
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
    "预览" | "出图" | "渲染预览" | "怎么渲染" | "试光" => {
      offer("看图", "草稿、配方或 OBJ 直接看图。", [
        "build", "输入", "NEW", "--preview",
      ])
      light("想先选光影或描边，再带到粗稿上。")
    }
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
        provide["草稿.json"] = "将 example 存成草稿，直接改里面的点和颜色"
        provide["NEW"] = "新目录。下次把 --preview 换成 --compare 旧目录"
      }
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
      Some(String("亮暗边" | "看图")) => {
        provide["输入"] = "草稿、配方或已有 Forge OBJ"
        provide["NEW"] = "新目录"
      }
      Some(String("detail")) => {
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
