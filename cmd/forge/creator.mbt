///|
/// 空目录仍表示只用项目卡。名为 render 的普通文件（如启动脚本）
/// 不占用目录。其他类型仍走原有校验。None 表示用内置卡。
fn render_dir() -> String? raise {
  if @fs.path_exists("render") &&
    @fs.kind("render", follow_symlink=false) != @fs.Regular {
    return Some("render")
  }
  let dir = bundled_path("render", "", directory=true)
  if dir == "" {
    None
  } else {
    Some(dir)
  }
}

///|
/// Resolve only bare, versioned card names below render/. Other paths
/// remain explicit inputs. Discovery and preview use the same directory.
fn render_path(path : String) -> String raise {
  guard path.strip_prefix("render/") is Some(name) &&
    name.contains("@") &&
    name.has_suffix(".json") &&
    !name.contains_any(chars="/:\\\u0000") else {
    return path
  }
  guard render_dir() is Some(dir) && dir != "render" else { return path }
  let input = dir + "/" + name.to_owned()
  if @fs.kind(dir, follow_symlink=false) == @fs.Directory &&
    preview_exists(input) &&
    @fs.kind(input, follow_symlink=false) == @fs.Regular {
    return input
  }
  path
}

///|
/// Separate local catalogs. Explicit lookups should not depend on unrelated
/// shelves, stale project recipes, or renderer availability.
fn creator_profiles(
  section : String,
  issues : Array[String],
) -> Array[Json] raise {
  let docs = []
  for
    pair in [
      ("工具", "tools"),
      ("资产", "scenes"),
      ("画风", "art"),
      ("渲染", "render"),
    ] {
    let (scope, dir) = pair
    if section != "auto" && scope != section {
      continue
    }
    if dir == "art" || dir == "scenes" {
      let extra = portable("cards", dir)
      if extra != "" && @json.parse(extra) is Array(cards) {
        docs.append(cards)
      }
    }
    let base = if dir == "render" {
      guard render_dir() is Some(base) else {
        for _, data in stock_lights {
          docs.push(@json.parse(data, reject_duplicate_keys=true))
        }
        continue
      }
      base
    } else {
      guard @fs.path_exists(dir) else { continue }
      dir
    }
    if @fs.kind(base, follow_symlink=false) != @fs.Directory {
      issues.push(dir)
      continue
    }
    let files = @fs.read_dir(base).to_owned()
    files.sort()
    for file in files {
      guard file.contains("@") && file.has_suffix(".json") else { continue }
      let path = base + "/" + file
      try {
        if base == dir {
          guard indexed_file(path, "creator") else { continue }
        } else if @fs.kind(path, follow_symlink=false) != @fs.Regular {
          raise @core.Invalid(path + ": expected bundled profile file")
        }
        let doc = read(path)
        let row = @recipe.creator_info(doc)
        let kind = match dir {
          "scenes" => "scene"
          "tools" => "tool"
          _ => dir
        }
        guard row["kind"] == Json::string(kind) &&
          row["id"] is String(id) &&
          id + ".json" == file else {
          raise @core.Invalid(path + ": creator version mismatch")
        }
        if row.get("recipe") is Some(String(source)) &&
          !indexed_file(source, "scene") {
          raise @core.Invalid(source + ": missing recipe")
        }
        docs.push(doc)
      } catch {
        _ => issues.push(path)
      }
    }
  }
  docs
}

///|
fn guide_creator(path : String, doc : Json) -> Json raise {
  let info = @recipe.creator_info(doc)
  guard doc is Object(m) else { raise @core.Invalid("expected profile") }
  if info["kind"] == "tool" {
    let provide : @core.Params = {
      "FILE": "含 forge/tree@1.0.0 的配方，如 examples/vegetation.json",
      "NEW": "新目录",
      "THREE": "three-0.174.0.tgz",
      "NEW.html": "新网页",
    }
    let viewer = branch_viewer(provide)
    return {
      "kind": "tool",
      "currentInput": path,
      "scope": "branch profile only",
      "unchecked": ["source version", "Node", "Three.js", "budget"],
      "next": ["pack", "FILE", "NEW"],
      "viewer": [
        "python3", viewer, "NEW/pack.json", "--three", "THREE", "--branches", path,
        "-o", "NEW.html",
      ],
      "provide": Json::object(provide),
      "hint": "可选近景分枝。生成时需 Node 与 three@0.188.0。只替换预览网格，保留原包。",
      "more": "docs/branches.md",
    }
  }
  if info.get("recipe") is Some(String(file)) {
    guard scene_available(file) else {
      raise @core.Invalid(file + ": missing recipe")
    }
    guard @recipe.recipe_source(read(file)) is Object(source) &&
      source.get("scene") is Some(Array(_)) &&
      source.get("assets") is Some(Array(_)) &&
      !source.contains("zones") else {
      raise @core.Invalid(file + ": expected a scene recipe")
    }
    let card : @core.Params = {
      "kind": "scene",
      "currentInput": file,
      "scope": "recipe fields only",
      "unchecked": ["references", "layout", "geometry"],
      "more": "docs/quick.md",
    }
    recipe_steps(card, file, source, scene=true)
    return Json::object(card)
  }
  let art = info["kind"] == "art"
  let flag = if art { "--art" } else { "--render" }
  let card : @core.Params = {
    "kind": info["kind"],
    "currentInput": path,
    "scope": "profile only",
    "unchecked": ["model", "settings", "preview dependencies"],
    "next": ["build", "输入", "NEW", flag, path],
    "provide": {
      "输入": "草稿、配方或已有模型",
      "NEW": "新目录",
    },
    "more": "docs/look.md",
  }
  if art {
    card["shape"] = m["shape"]
    card["focus"] = m["focus"]
    if m.contains("lighting") {
      let live : Json = ["pack", "输入", "NEW", "--art", path]
      card["interactive"] = live
      if portable("enabled", "") == "" {
        card["next"] = live
        card["provide"] = {
          "输入": "草稿、配方或 pack.json。依赖 Python 3 与 Three.js r174 归档",
          "NEW": "新目录，打开 preview.html",
        }
      }
      card["hint"] = "源码交互稿点「调材质」检查同槽混用，点件可只改一件或同名组。views.json 用 finishPaths 按完整路径换表面，weathering 调新旧与斑点，weathering.detail 调近景纹理，weathering.gloss 增强金属光泽（裸板用 sheetMetal，镀锌管用 steel，喷漆壳用 paintedMetal），facadeVariation 调楼间差异。表面可选 concrete、wetConcrete、chippedPaint、steel、sheetMetal、paintedMetal、oxidizedSteel、glass、clearGlass、interior、lightStrip、fabric、rubber、apartments、curtainWall。近景窗用 clearGlass 透光，lightStrip 照亮 interior。静帧只看配色与形体。"
      card["viewsExample"] = {
        "finishes": { "default": "chippedPaint" },
        "weathering": { "age": 0.4, "spots": 0.2 },
      }
      card["more"] = "docs/real.md"
    }
  } else {
    card["effect"] = m["effect"]
  }
  Json::object(card)
}
