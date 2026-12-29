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
    if (section != "auto" && scope != section) || !@fs.path_exists(dir) {
      continue
    }
    if @fs.kind(dir, follow_symlink=false) != @fs.Directory {
      issues.push(dir)
      continue
    }
    let files = @fs.read_dir(dir).to_owned()
    files.sort()
    for file in files {
      guard file.contains("@") && file.has_suffix(".json") else { continue }
      let path = dir + "/" + file
      try {
        guard indexed_file(path, "creator") else { continue }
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
    return {
      "kind": "tool",
      "currentInput": path,
      "scope": "branch profile only",
      "unchecked": ["source version", "Node", "Three.js", "budget"],
      "next": ["pack", "FILE", "NEW"],
      "viewer": [
        "python3", "scripts/inspector/preview_pack.py", "NEW/pack.json", "--three",
        "THREE", "--branches", path, "-o", "NEW.html",
      ],
      "provide": {
        "FILE": "含 forge/tree@1.0.0 的配方，如 examples/vegetation.json",
        "NEW": "新目录",
        "THREE": "three-0.174.0.tgz",
        "NEW.html": "新网页",
      },
      "hint": "可选近景分枝。生成时需 Node 与 three@0.188.0。只替换预览网格，保留原包。",
      "more": "docs/branches.md",
    }
  }
  if info.get("recipe") is Some(String(file)) {
    guard indexed_file(file, "scene") else {
      raise @core.Invalid(file + ": missing recipe")
    }
    return {
      "kind": "scene",
      "currentInput": file,
      "scope": "recipe path only",
      "unchecked": ["references", "layout"],
      "next": ["build", file, "NEW", "--draft"],
      "refine": ["build", file, "OTHER"],
      "provide": { "NEW": "草稿目录" },
      "hint": "编辑配方副本后用 refine 出细稿，OTHER 换新目录。search --in 画风 选画法。",
      "more": "docs/quick.md",
    }
  }
  let art = info["kind"] == "art"
  let flag = if art { "--art" } else { "--render" }
  let card : @core.Params = {
    "kind": info["kind"],
    "currentInput": path,
    "scope": "profile only",
    "unchecked": ["Python packages", "OBJ", "settings"],
    "next": [
      "python3", "scripts/preview.py", "OBJ", flag, path, "--output", "NEW.png",
    ],
    "hint": if art {
      "可用 search --in 渲染 另选光影。viewer 可用 --keep ID 保色。"
    } else {
      "可追加 --art 画风文件。"
    },
    "more": "docs/look.md",
  }
  card["viewer"] = [
    "python3", "scripts/inspector/preview_pack.py", "PACK", "--three", "THREE", flag,
    path, "-o", "NEW.html",
  ]
  card["provide"] = {
    "OBJ": "scene.obj",
    "NEW.png": "新图片",
    "PACK": "pack.json",
    "THREE": "three-0.174.0.tgz",
    "NEW.html": "新网页",
  }
  if art {
    card["shape"] = m["shape"]
    card["focus"] = m["focus"]
  } else {
    card["effect"] = m["effect"]
  }
  Json::object(card)
}
