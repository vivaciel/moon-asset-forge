///|
/// Rank catalog metadata only. Full definitions, footprints, mesh data and
/// inherited field help do not count as evidence of a relevant match.
fn match_quality(row : Obj, id : String, words : Array[String]) -> Int32? {
  let full = id.to_lower()
  let name = full.rev_before("@").map(s => s.to_owned()).unwrap_or(full)
  let short = name
    .rev_after(if name.contains(":") { ":" } else { "/" })
    .map(s => s.to_owned())
    .unwrap_or(name)
  let exact = [name, short]
  let secondary = []
  for key in ["purpose", "tags", "materials", "asset", "origin", "note"] {
    let fields = if key == "purpose" || key == "tags" {
      exact
    } else {
      secondary
    }
    match row.get(key) {
      Some(String(s)) => fields.push(s.to_lower())
      Some(Array(items)) =>
        for item in items {
          if item is String(s) {
            fields.push(s.to_lower())
          }
        }
      _ => ()
    }
  }
  let mut cost = 0
  for word in words {
    if full == word {
      continue
    }
    if exact.contains(word) {
      cost = cost.max(1)
    } else if full.contains(word) || exact.any(s => s.contains(word)) {
      cost = cost.max(2)
    } else if secondary.any(s => s.contains(word)) {
      cost = cost.max(3)
    } else {
      return None
    }
  }
  Some(cost)
}

///|
/// Kept rows are the info objects in the local shelf. The caller supplies
/// files explicitly, as with Project::add. Do not merge matching names.
pub fn Project::discover(
  self : Project,
  query : String,
  book : @forge.Catalog,
  kept~ : Array[@forge.Params] = [],
  methods~ : Array[@forge.Params] = [],
  cards~ : Array[@forge.Params] = [],
  offset~ : Int32 = 0,
) -> Json raise {
  let words = query
    .to_lower()
    .split(" ")
    .filter(s => s != "")
    .map(s => s.to_owned())
    .collect()
  if words.is_empty() || offset < 0 {
    raise @forge.Invalid("expected search text and nonnegative offset")
  }
  let hits : Array[(Int32, Int32, String, String, Json)] = []
  fn consider(row : Obj, source : String, priority : Int32) -> Unit raise {
    guard row.get("id") is Some(String(id)) && id != "" else {
      raise @forge.Invalid("missing search id")
    }
    guard match_quality(row, id, words) is Some(cost) else { return }
    guard row.get("purpose") is Some(String(purpose)) else {
      raise @forge.Invalid(id + ": missing purpose")
    }
    let label = String::from_iter(purpose.iter().take(48))
    let item : Json = {
      "id": id,
      "kind": row["kind"],
      "source": source,
      "match": if cost == 0 {
        "id"
      } else if cost == 1 {
        "exact"
      } else {
        "partial"
      },
      "purpose": if label == purpose {
        label
      } else {
        label + "…"
      },
      "next": search_next(row, id, priority),
    }
    if item is Object(m) {
      if row.get("kind") == Some("technique") {
        m["help"] = search_help(id)
      }
      if row.get("mode") is Some(mode) {
        m["mode"] = mode
      }
    }
    hits.push((cost, priority, id, source, item))
  }
  self.visit_catalog(book, kept, methods, cards, short=false, consider)
  hits.sort_by_key(r => (r.0, r.1, r.2, r.3))
  let total = hits.length()
  let start = offset.min(total)
  let end = (start + 5).min(total)
  let result : Obj = {
    "total": total,
    "offset": offset,
    "nextOffset": if end < total {
      Json::number(end.to_double())
    } else {
      Json::null()
    },
    "hits": Json::array(hits[start:end].map(r => r.4)),
  }
  if total == 0 {
    result["hint"] = "试更短的名称、标签或版本 ID。用 guide 核对当前项目与目录。找场景实例用 locate FILE 关键词"
  }
  Json::object(result)
}

///|
/// Legacy generators and area rules describe fragments. Wrap them in a
/// runnable recipe, resolving a compatible default unit only on request.
pub fn code_example(id : String, book : @forge.Catalog) -> Json raise {
  let entry = @forge.lookup(book, id, "show")
  guard entry.describe(full=true) is Object(row) &&
    row.get("example") is Some(example) else {
    raise @forge.Invalid(id + ": missing example")
  }
  let doc = match entry.algorithm {
    Component(_, _) | Spatial(_, _, _) => example
    Generator(_, _) =>
      {
        "format": 1,
        "seed": 42,
        "assets": [example],
        "scene": [{ "id": "sample", "asset": "unit" }],
      }
    Rule(_) => {
      for source, e in book {
        guard e.algorithm is Generator(_, _) else { continue }
        let trial : Json = {
          "format": 1,
          "seed": 42,
          "assets": [{ "id": "unit", "source": source }],
          "scene": [example],
        }
        let scene = build(trial, book) catch {
          @forge.Invalid(_) => continue
          err => raise err
        }
        if scene.count() > 0 {
          return trial
        }
      }
      raise @forge.Invalid(
        id +
        ": no compatible default generator for area rule, use show ID for the rule contract",
      )
    }
  }
  ignore(build(doc, book))
  doc
}

///|
/// Number of project definitions available for discovery, including aliases.
pub fn Project::asset_count(self : Project) -> Int32 {
  self.entries.length()
}

///|
fn search_help(id : String) -> Json {
  if id == "mount" {
    ["mount"]
  } else {
    [id, "--help"]
  }
}

///|
fn search_next(row : Obj, id : String, priority : Int32) -> Json {
  if row.get("kind") == Some("technique") {
    if id == "locate" {
      ["locate", "FILE", "部位"]
    } else if id == "refine" {
      ["guide", "--short", "FILE"]
    } else {
      [id, "--example"]
    }
  } else if row.get("kind") == Some("style") {
    ["style", id]
  } else if row.get("kind") == Some("detail") {
    ["detail", id]
  } else if row.get("kind") == Some("method") {
    ["method", id]
  } else if priority == 0 {
    ["shelf", id]
  } else {
    ["show", id, "--example"]
  }
}

///|
/// Collect metadata once through the same sources in both views. Neither
/// variant builds meshes or opens a user's --with file during discovery.
fn Project::visit_catalog(
  self : Project,
  book : @forge.Catalog,
  kept : Array[Obj],
  methods : Array[Obj],
  cards : Array[Obj],
  short~ : Bool,
  consider : (Obj, String, Int32) -> Unit raise,
) -> Unit raise {
  consider(
    {
      "id": "mount",
      "kind": "technique",
      "purpose": "沿实际扫掠路径按比例装配命名部件。frames 取姿态，路径只写一次",
      "tags": [
        "装配", "挂接", "挂件", "悬挂", "附着", "连接", "挂饰", "支撑",
        "枝条", "弯管", "导轨", "沿程", "沿曲线", "frames",
      ],
    },
    "docs/mount.md",
    1,
  )
  consider(
    {
      "id": "surface",
      "kind": "technique",
      "purpose": "写一次曲面，复用主体、封边、贴面阵列和竖直挂件的取样位置",
      "tags": [
        "曲面", "曲面建模", "参数曲面", "贴面", "曲面排列", "法向",
        "切向", "面上挂点", "飞檐", "屋檐", "屋面", "船壳", "双向采样",
      ],
    },
    "docs/surface.md",
    0,
  )
  consider(
    {
      "id": "style",
      "kind": "technique",
      "purpose": if short {
        "批量调整外观与材质，保留单件例外"
      } else {
        "用同一份风格定义调整造型和材质，保留单件例外并核对字段来源"
      },
      "tags": if short {
        [
          "批量换色", "批量改色", "换材质", "换装", "区域风格",
          "风格卡", "季节", "外观调整",
        ]
      } else {
        [
          "风格", "换风格", "画风", "美术风格", "换装", "区域风格",
          "换季", "季节", "风格卡", "换材质",
        ]
      },
    },
    "docs/style.md",
    1,
  )
  consider(
    {
      "id": "detail",
      "kind": "technique",
      "purpose": "同一份配方按远近两档出包，限制细分、装饰和网格成本",
      "tags": [
        "精度", "细节", "远景", "近景", "细节层级", "简化", "预算",
        "面数", "细分", "LOD",
      ],
    },
    "docs/detail-level.md",
    1,
  )
  if short {
    consider(
      {
        "id": "locate",
        "kind": "technique",
        "purpose": "用实物名查部位，唯一命中后在配方副本按 edits 单独改色",
        "tags": [
          "改色", "换色", "改颜色", "换颜色", "单件改色", "局部改色",
          "局部换色", "改一件", "改部位",
        ],
      },
      "docs/quick.md",
      1,
    )
    consider(
      {
        "id": "refine",
        "kind": "technique",
        "purpose": "position 移动，yaw 绕 Y、pitch 绕 X、roll 绕 Z，单位为度",
        "tags": [
          "草稿", "细化", "精修", "白盒替换", "粗稿", "起稿", "换件",
          "旋转", "角度", "摆位", "yaw", "pitch", "roll",
        ],
      },
      "docs/quick.md",
      1,
    )
    consider(
      {
        "id": "land",
        "kind": "technique",
        "purpose": "从全局计划起稿，分区设置地形、道路、植被与避让范围",
        "tags": [
          "大地图", "地图", "分区", "地块", "地形", "道路", "全局计划",
          "区块",
        ],
      },
      "docs/land.md",
      1,
    )
  }
  for card in cards {
    let folder = match card.get("kind") {
      Some("style") => "styles/"
      Some("detail") => "policies/"
      _ => raise @forge.Invalid("expected style or detail card")
    }
    let row = if short &&
      card.get("kind") == Some("style") &&
      card.get("tags") is Some(Array(tags)) {
      let copy = card.copy()
      copy["tags"] = Json::array(
        tags.filter(t => t != "画风" && t != "风格" && t != "美术风格") +
        ["外观", "配色"],
      )
      copy
    } else {
      card
    }
    consider(row, folder + str(card, "id", "search") + ".json", 0)
  }
  for row in methods {
    consider(row, "methods/" + str(row, "id", "search") + ".json", 0)
  }
  for row in kept {
    guard row.get("kind") == Some("kept") else {
      raise @forge.Invalid("invalid shelf info")
    }
    consider(row, "shelf/" + str(row, "id", "search") + ".json", 0)
  }
  for _, e in book {
    let source = match e.algorithm {
      Component(path, _) | Spatial(path, _, _) => path
      _ => "catalog"
    }
    consider(obj(e.describe(), "entry", ""), source, 1)
  }
  for id, d in self.entries {
    consider(self.summary(id, d, book, inherit_code=!short), d.origin, 2)
  }
}
