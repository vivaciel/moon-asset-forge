///|
/// Short answers to a visual problem. These are entry points to existing
/// actions, never catalog entries, automatic edits or judgments on a model.
fn creation_advice(word : String, offset : Int32) -> Json? {
  let choices : Array[Json] = []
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
  match word {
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
      inspect(
        "缩小看轮廓。主体和背景粘在一起，先挪出一条空隙。",
      )
      light("物件像漂着，先看接地处的投影和朝向。")
      part(
        "转面会露馅就补实体。只看正面可先试一条亮边或一小块跳色。",
      )
    }
    "太平" | "太平了" | "没层次" | "缺乏层次" | "暗缝" => {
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
      offer("圆角", "近景只给迎光的主形留一条窄倒角。", [
        "search", "--in", "工具", "圆角",
      ])
      offer(
        "扫掠",
        "想手画一段高光，可沿短弧扫一条细截面，两端收窄。",
        ["search", "--in", "工具", "扫掠"],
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
      part("只改一件，在配方副本按 ID 改它的颜色字段。")
      palette("想看全图配色，就在预览里试一版。")
      offer(
        "外观",
        "想让一批物件共用一套材料或季节变化，查已有外观配方。",
        ["search", "--in", "资产", "外观"],
      )
    }
    "预览" | "出图" | "渲染预览" | "怎么渲染" | "试光" => {
      inspect(
        "已有 OBJ 或 pack.json 可直接接预览。只有配方时先用返回的 build。",
      )
      light("想先选光影或描边，再带到粗稿上。")
    }
    "减面" | "省面" | "面太多" | "性能优化" => far()
    _ => return None
  }
  let total = choices.length()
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
      Some(String("guide")) =>
        provide["路径"] = "配方、Forge OBJ 或 pack.json"
      Some(String("locate")) => {
        provide["FILE"] = "源配方"
        provide["部位"] = "物件或零件名"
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
