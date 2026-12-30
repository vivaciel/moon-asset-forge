///|
fn creation_hint() -> String {
  "先看轮廓和空隙，粗稿就能试光。挑重点细化，按需跳步。"
}

///|
/// Recognize the input only. Never discover libraries, sample a rule or
/// reconstruct scenes to offer a next step.
fn guide_short(file : String?) -> Json raise {
  let card = guide_input(file)
  if card is Object(m) &&
    m.get("more") is Some(String(path)) &&
    bundled_path(path, "") == "" {
    m["more"] = Json::string(
      "https://github.com/vivaciel/moon-asset-forge/blob/main/" + path,
    )
  }
  card
}

///|
fn guide_input(file : String?) -> Json raise {
  guard file is Some(path) else {
    let start = portable("intro", "")
    if start != "" {
      return @json.parse(start)
    }
    return {
      "kind": "project",
      "status": "start",
      "hint": "直接 search 看全貌，search 随便看看 换一组。有稿用 guide --short 路径。",
      "currentInput": null,
      "scope": "entry only",
      "unchecked": ["project files", "dependencies"],
      "next": ["search", "--short", "关键词"],
      "provide": {
        "关键词": "自由起形、树 林地 或 提高完成度",
      },
      "more": "docs/quick.md",
    }
  }
  let path = render_path(path)
  if portable("data", path) != "" {
    return guide_creator(path, read(path))
  }
  if stock_light(path) is Some(data) {
    return guide_creator(path, @json.parse(data, reject_duplicate_keys=true))
  }
  guard @fs.path_exists(path) else {
    raise @core.Invalid(path + ": missing guide input")
  }
  if @fs.is_dir(path) {
    return short_directory(path)
  }
  if path.to_lower().has_suffix(".obj") && @fs.is_file(path) {
    return short_obj(path, paired=false)
  }
  // A generated input may still be a local draft or an unresolved candidate.
  // Look up its owner before reading a potentially large plan or world.
  let name = path.rev_after("/").map(v => v.to_owned()).unwrap_or(path)
  if ["world.json", "plan.json", "result.json", "record.json"].contains(name) {
    let base = folder(path)
    if @fs.path_exists(base + "atlas/root") ||
      @fs.path_exists(base + "atlas/overview") ||
      @fs.path_exists(base + "record.json") {
      let dir = if base == "/" {
        base
      } else {
        base[:base.length() - 1].to_owned()
      }
      return short_directory(dir, entry=name)
    }
    if optional_doc(base + "report.json") is Some(Object(meta)) {
      if meta.get("format") == Some("author-result@1") {
        raise @core.Invalid(base + ": unresolved candidate or missing record")
      }
      if (name == "world.json" || name == "result.json") &&
        short_styled(base, meta) is Some(card) {
        return card
      }
    }
  }
  let doc = read(path)
  guard doc is Object(m) else {
    raise @core.Invalid(path + ": expected JSON object")
  }
  if m.get("parts") is Some(Object(parts)) &&
    !m.contains("assets") &&
    !parts.is_empty() {
    return {
      "kind": "sketch",
      "status": "input",
      "currentInput": path,
      "scope": if m.contains("repeat") {
        "named parts and placement"
      } else {
        "named parts only"
      },
      "unchecked": ["parameters", "links", "layout", "geometry"],
      "next": ["build", path, "NEW", "--preview"],
      "provide": { "NEW": "新目录" },
      "hint": if m.contains("repeat") {
        "改 parts 更新原型，一组用 repeat 里的 override，单件用 locate。"
      } else {
        "直接改 parts。下一稿把 --preview 换成 --compare 旧目录。"
      },
      "more": "docs/quick.md",
    }
  }
  if m.get("format") == Some("forge-preview@1") {
    return saved_preview_guide(path, None, doc~)
  }
  if m.contains("packVersion") {
    return short_pack(path, doc)
  }
  if m.get("format") is Some(String(fmt)) &&
    ["forge-art@1", "forge-render@1", "forge-scene@1", "forge-branches@1"].contains(
      fmt,
    ) {
    return guide_creator(path, doc)
  }
  if m.get("format") == Some("forge-record@1") {
    return short_record(path, doc)
  }
  if m.get("format") == Some("forge-style@1") ||
    m.get("format") == Some("forge-detail@1") {
    let style = m.get("format") == Some("forge-style@1")
    return {
      "kind": if style {
        "style"
      } else {
        "detail"
      },
      "status": "definition",
      "currentInput": path,
      "scope": "format only",
      "unchecked": ["dependencies", "target", "budget"],
      "next": if style {
        ["style", "FILE", "@" + path, "NEW"]
      } else {
        ["detail", "FILE", "NEW", "--level", "far", "--policy", "@" + path]
      },
      "provide": {
        "FILE": if style {
          "配方或世界"
        } else {
          "配方，有材质再加 --style STYLE"
        },
        "NEW": "新目录",
      },
      "more": "docs/creator-upgrades.md",
    }
  }
  guard m.get("format") == Some(1) && m.get("seed") is Some(Number(_, ..)) else {
    raise @core.Invalid(
      path + ": expected recipe, plan, world, adoption record or pack",
    )
  }
  let is_scene = m.get("assets") is Some(Array(_)) &&
    m.get("scene") is Some(Array(_))
  let (kind, next) : (String, Json) = if is_plan(doc) {
    guard is_scene &&
      (
        (
          m.get("zones") is Some(Object(grid)) &&
          grid.contains("width") &&
          grid.contains("depth") &&
          grid.contains("columns") &&
          grid.contains("rows")
        ) ||
        (
          m.get("zones") is Some(Array(rows)) &&
          !rows.is_empty() &&
          rows.iter().all(z => z is Object(zone) && !zone.contains("recipe"))
        )
      ) else {
      raise @core.Invalid(path + ": incomplete plan or mixed world and plan")
    }
    ("plan", ["land", path, "--preflight"])
  } else if m.contains("zones") {
    guard m.get("zones") is Some(Array(rows)) &&
      rows is [Object(zone), ..] &&
      zone.get("id") is Some(String(key)) &&
      rows
      .iter()
      .all(z => z is Object(row) && row.get("recipe") is Some(String(_))) else {
      raise @core.Invalid(path + ": missing world zone or recipe")
    }
    ("world", ["locate", path, "--zone", key, "--limit", "3"])
  } else {
    guard is_scene else {
      raise @core.Invalid(path + ": expected recipe assets and scene")
    }
    ("recipe", ["locate", path, "--limit", "3"])
  }
  let card : @core.Params = {
    "kind": kind,
    "status": "input",
    "currentInput": path,
    "scope": "input shape only",
    "unchecked": ["dependencies", "planning", "layout", "geometry", "adoption"],
    "next": next,
    "more": "docs/quick.md",
  }
  if kind == "recipe" {
    recipe_steps(card, path, m, scene=false)
  }
  Json::object(card)
}

///|
/// The replacement table and local overrides are author intent. A scan of
/// the source does not resolve assets, prove IDs exist or evaluate geometry.
fn recipe_steps(
  card : @core.Params,
  path : String,
  m : @core.Params,
  scene~ : Bool,
) -> Unit {
  let swaps = m.get("refine") is Some(Array([_, ..]))
  let build : Json = ["build", path, "NEW"]
  if !scene {
    card["build"] = build
  }
  if scene && swaps {
    // Preserve the original scene shortcut and its two distinct destinations.
    card["next"] = ["build", path, "NEW", "--draft"]
    card["refine"] = ["build", path, "OTHER"]
    card["provide"] = { "NEW": "新草稿目录" }
    card["hint"] = "改配方副本的 position 和 yaw（度）。先看占位，或用 refine 直接出实物，OTHER 换新目录。"
  } else if swaps {
    let draft : Json = ["build", path, "DRAFT", "--draft"]
    card["draft"] = draft
    card["next"] = draft
    card["provide"] = { "DRAFT": "新草稿目录" }
    card["hint"] = "改副本的 position 和 yaw（度）。draft 看占位，build 按 refine 换件。可直接出实物，各用新目录。"
  } else {
    let blocks = m.get("assets") is Some(Array(assets)) &&
      !assets.is_empty() &&
      assets
      .iter()
      .all(a => {
        a is Object(asset) && asset.get("source") == Some("forge/block@1")
      })
    if scene || blocks {
      card["next"] = ["build", path, "NEW", "--preview"]
      card["provide"] = { "NEW": "新目录" }
    }
    card["hint"] = if blocks {
      "改 size、position 和 yaw（度）看比例。需要细化再搜「提高完成度」。"
    } else if scene {
      "先看轮廓和留白，按需改配方副本。"
    } else {
      "next 找部件。build 加 --preview 看图，NEW 用新目录。"
    }
  }
  if m.get("edits") is Some(Array(edits)) &&
    edits is [Object(first), ..] &&
    first.get("id") is Some(String(id)) {
    card["editCount"] = Json::number(edits.length().to_double())
    let edit : @core.Params = { "id": id }
    if first.get("params") is Some(Object(params)) &&
      params.get("color")
      is Some(Array([Number(_, ..), Number(_, ..), Number(_, ..)])) {
      edit["color"] = params["color"]
    }
    card["firstEdit"] = Json::object(edit)
    let inspect : Json = ["locate", path, "--id", id]
    if scene {
      card["inspect"] = inspect
    } else {
      card["next"] = inspect
      card.remove("provide")
      card["hint"] = if swaps {
        "next 查第一处 edits。也可改 position 和 yaw（度），draft 看占位，build 按 refine 换件。各用新目录。"
      } else {
        "next 查第一处 edits。加 --params JSON --out 新稿.json 只改这一件。build 直接出当前造型，NEW 用新目录。"
      }
    }
  }
}

///|
/// The optional Node branch workflow uses the standalone viewer script.
fn branch_viewer(provide : @core.Params) -> String {
  let path = "scripts/inspector/preview_pack.py"
  let key = "VIEWER_PY"
  let script = bundled_path(path, key)
  if script == key {
    provide[key] = Json::string("工具仓库内 " + path + " 的路径")
  }
  if script == "./" + path ||
    (@env.current_dir() is Some(cwd) && script == cwd + "/" + path) {
    return path
  }
  script
}

///|
fn obj_preview(card : @core.Params, obj : String) -> Unit {
  card["next"] = ["build", obj, "NEW", "--preview"]
  card["provide"] = { "NEW": "新目录" }
}

///|
fn short_obj(obj : String, paired~ : Bool) -> Json {
  let card : @core.Params = {
    "kind": "build",
    "status": "output",
    "currentInput": null,
    "scope": if paired {
      "layout.json and scene.obj paths only"
    } else {
      "OBJ path only"
    },
    "unchecked": if portable("enabled", "") == "" {
      ["layout", "geometry", "Python packages"]
    } else {
      ["layout", "geometry"]
    },
    "hint": "只换画面可沿用模型，改形请回草稿或配方。",
    "more": "docs/quick.md",
  }
  obj_preview(card, obj)
  Json::object(card)
}

///|
fn pack_preview(card : @core.Params, path : String) -> Unit {
  if portable("enabled", "") != "" {
    card["hint"] = "静帧用原配方 build 配方 新目录 --preview。交互查看可用原生版。"
    return
  }
  card["next"] = ["pack", path, "NEW", "--preview", "--three", "THREE"]
  card["provide"] = { "NEW": "新目录", "THREE": "three-0.174.0.tgz 路径" }
  card["hint"] = "打开交互预览，可选画风和渲染。"
}

///|
fn short_pack(path : String, doc : Json) -> Json raise {
  guard doc is Object(m) &&
    m.get("packVersion") == Some(1) &&
    m.get("rotation") == Some("XYZW") &&
    m.get("unit") == Some("m") &&
    m.get("meshes") is Some(Object(_)) &&
    m.get("materials") is Some(Object(_)) &&
    m.get("instances") is Some(Array(_)) else {
    raise @core.Invalid(path + ": expected a Forge pack manifest")
  }
  let card : @core.Params = {
    "kind": "pack",
    "status": "output",
    "currentInput": null,
    "scope": "manifest shape only",
    "unchecked": ["meshes", "bindings", "viewer dependencies"],
    "more": "docs/look.md",
  }
  pack_preview(card, path)
  Json::object(card)
}

///|
fn saved_preview_guide(
  path : String,
  model : String?,
  doc? : Json,
) -> Json raise {
  let meta = if doc is Some(data) { data } else { read(path) }
  let base = folder(path)
  let compare = model is Some(_) ||
    (
      path.rev_after("/").map(s => s.to_owned()).unwrap_or(path) ==
      "preview.json" &&
      (
        nearby_model(meta) is Some(_) ||
        (meta is Object(m) && m.get("model") == Some("scene.obj"))
      )
    )
  let card : @core.Params = {
    "kind": "preview",
    "status": "output",
    "currentInput": null,
    "scope": "preview paths only",
    "unchecked": ["camera", "profiles", "model", "source"],
    "next": if compare {
      ["build", "FILE", "NEW", "--compare", base]
    } else {
      ["build", "FILE", "NEW", "--like", path]
    },
    "provide": { "FILE": "新稿或已有 OBJ", "NEW": "新目录" },
    "hint": if compare {
      "改完源稿再对照。只试画法可用当前目录作输入，加 --render 或 --art。"
    } else {
      "沿用机位和画法，模型路径请自行核对。"
    },
    "more": "docs/quick.md",
  }
  if meta is Object(m) && m.get("format") == Some("forge-preview@1") {
    // The guide only names the selected directory. It opens neither hint.
    for key in ["recipe", "model"] {
      if m.get(key) is Some(String(name)) &&
        !name.has_prefix("/") &&
        !name.contains("\u0000") {
        card[key + "Hint"] = Json::string(folder(path) + name)
      }
    }
  }
  Json::object(card)
}

///|
fn short_directory(dir : String, entry? : String) -> Json raise {
  let base = dir + "/"
  let record = base + "record.json"
  let markers = [
    @fs.path_exists(record),
    @fs.path_exists(base + "context.json"),
    @fs.path_exists(base + "atlas/root") ||
    @fs.path_exists(base + "atlas/overview"),
  ]
  match markers {
    [true, false, false] => {
      let doc = read(record)
      if entry is Some(name) && name != "record.json" {
        guard doc is Object(m) &&
          (
            (m.get("kind") == Some("recipe") && name == "result.json") ||
            (
              m.get("kind") == Some("world") &&
              (name == "plan.json" || name == "world.json")
            )
          ) else {
          raise @core.Invalid(dir + ": ambiguous record and input")
        }
      }
      return short_record(
        record,
        doc,
        report=optional_doc(base + "report.json"),
      )
    }
    [false, true, false] => short_trial(dir)
    [false, false, true] if entry != Some("result.json") => short_atlas(dir)
    [false, false, false] => {
      if @fs.path_exists(base + "input.json") &&
        optional_doc(base + "report.json") is Some(Object(report)) &&
        short_styled(base, report) is Some(card) {
        return card
      }
      // A partial workspace must not silently turn into a plain export.
      let obj = base + "scene.obj"
      if !["input.json", "report.json", "style.json", "edit.json", "atlas"]
        .iter()
        .any(name => @fs.path_exists(base + name)) {
        if (@fs.is_file(base + "layout.json") catch { _ => false }) &&
          (@fs.is_file(obj) catch { _ => false }) {
          if preview_exists(base + "preview.json") &&
            preview_exists(base + "preview.png") {
            return saved_preview_guide(base + "preview.json", Some(obj))
          }
          return short_obj(obj, paired=true)
        }
        if preview_exists(base + "preview.json") &&
          preview_exists(base + "preview.png") &&
          !@fs.path_exists(obj) &&
          !@fs.path_exists(base + "layout.json") {
          return saved_preview_guide(base + "preview.json", None)
        }
        let manifest = base + "pack.json"
        if (@fs.is_file(manifest) catch { _ => false }) {
          return short_pack(manifest, read(manifest))
        }
      }
      raise @core.Invalid(
        dir +
        ": expected trial, record, style, atlas, pack or build directory (layout.json + scene.obj)",
      )
    }
    _ => raise @core.Invalid(dir + ": ambiguous guide directory")
  }
}

///|
/// Use the local pair even after a move. Historical paths in a report may
/// still resolve to another project's assets.
fn short_styled(base : String, report : @core.Params) -> Json? raise {
  let world = report.get("definition") is Some(Object(def)) &&
    def.get("info") is Some(Object(info)) &&
    info.get("kind") == Some("style")
  if !world &&
    !(report.get("info") is Some(Object(m)) && m.get("kind") == Some("style")) {
    return None
  }
  let result = base + (if world { "world.json" } else { "result.json" })
  let input = base + "input.json"
  let style = base + "style.json"
  guard @fs.path_exists(input) &&
    @fs.path_exists(result) &&
    (world || @fs.path_exists(style)) else {
    raise @core.Invalid(
      base + ": incomplete style output, check input, result and materials",
    )
  }
  Some({
    "kind": if world {
      "styled-world"
    } else {
      "styled-recipe"
    },
    "status": "copy",
    "currentInput": result,
    "original": input,
    "restyle": if @fs.path_exists(base + "base.json") {
      ["style", input, "CARD", "NEW", "--base", base + "base.json"]
    } else {
      Json::null()
    },
    "scope": "style output files only",
    "unchecked": ["dependencies", "layout", "material bindings"],
    "next": if world {
      ["guide", "--short", "ZONE_DIR"]
    } else {
      ["detail", result, "NEW", "--style", style]
    },
    "provide": if world {
      { "ZONE_DIR": base + "区名" }
    } else {
      { "NEW": "新目录，远景追加 --level far" }
    },
    "more": "docs/creator-upgrades.md",
  })
}

///|
/// A portable journal remains replayable after the old project disappears.
/// Never use the historical source as a fallback for an absent current input.
fn short_record(
  path : String,
  doc : Json,
  report~ : Json? = None,
) -> Json raise {
  let history = read_history(doc)
  let m = history.meta
  if report is Some(data) {
    guard data is Object(r) &&
      r.get("format") == Some("author-result@1") &&
      r.get("ok") == Some(true) &&
      r.get("conflicts") == Some(0) &&
      r.get("complete") != Some(false) &&
      r.get("verification") is Some(Object(proof)) &&
      proof.get("ok") == Some(true) &&
      proof.get("issues") == Some([]) &&
      r.get("recordDigest") == m.get("sha256") &&
      r.get("copy") == m.get("copy") else {
      raise @core.Invalid(path + ": inconsistent adoption report")
    }
  }
  let world = history.kind == "world"
  let input = m.get_or_default(
    "currentInput",
    if world {
      Json::null()
    } else {
      m["copy"]
    },
  )
  let present = input is String(name) &&
    (@fs.is_file(name) catch { _ => false })
  {
    "kind": "record",
    "type": if world {
      "plan"
    } else {
      "recipe"
    },
    "status": if present {
      "recorded"
    } else {
      "record-only"
    },
    "rounds": history.rounds.length(),
    "currentInput": if present {
      input
    } else {
      Json::null()
    },
    "scope": "record digest, order and input path only",
    "unchecked": ["input contents", "dependencies", "pack", "replay"],
    "next": ["rebuild", path, "NEXT_INPUT", "NEW"],
    "provide": {
      "NEXT_INPUT": if world {
        "作者的下一版计划"
      } else {
        "作者的下一版配方"
      },
      "NEW": "作者指定的新目录",
    },
    "require": "只续接 ok、complete 同为 true 且返回 record 的结果",
    "more": "docs/accept.md",
  }
}

///|
fn short_trial(dir : String) -> Json raise {
  guard read(dir + "/context.json") is Object(c) &&
    c.get("file") is Some(String(source)) &&
    @fs.path_exists(source) &&
    @fs.is_file(source) &&
    (c.get("zone") is Some(String(_)) || c.get("zone") is Some(Null)) &&
    c.get("focus") is Some(Object(focus)) &&
    focus.get("id") is Some(String(id)) &&
    focus.get("format") == Some(1) &&
    focus.get("selected") is Some(Object(selected)) &&
    selected.get("id") == Some(Json::string(id)) &&
    @fs.path_exists(dir + "/base/pack.json") &&
    read(dir + "/edit.json") is Object(edits) else {
    raise @core.Invalid(dir + ": incomplete trial or missing source")
  }
  let swap = @fs.path_exists(dir + "/swap.json")
  let changed = swap ||
    edits.values().any(v => v is Object(params) && !params.is_empty())
  let preview = @fs.path_exists(dir + "/preview/pack.json")
  let next : Json = if !changed || !preview {
    if swap || @fs.path_exists(dir + "/report.json") {
      ["focus-review", dir, "NEW"]
    } else {
      ["focus-preview", dir]
    }
  } else {
    trial_next(dir, c)
  }
  let card : @core.Params = {
    "kind": "trial",
    "currentInput": source,
    "status": "workspace",
    "target": id,
    "zone": c["zone"],
    "scope": "trial structure only",
    "unchecked": ["changes", "source consistency", "preview", "pack"],
    "next": next,
    "more": "docs/accept.md",
  }
  if next is Array([String("accept"), ..]) {
    card["provide"] = {
      "ORIGINAL_PACK": "作者提供原场景或原区包清单，有样式时追加 --style 原样式文件",
      "NEW": "作者指定的新目录",
    }
    card["require"] = "先核对预览，采用后确认 ok、complete 和 record"
  } else if next is Array([String("focus-review"), ..]) {
    card["provide"] = { "NEW": "作者指定的新目录" }
  } else if next is Array([String("focus-apply"), ..]) {
    card["hint"] = "只写副本，另用 check-edit 核包"
  } else {
    card["hint"] = "作者先改 edit.json，再预览"
  }
  Json::object(card)
}

///|
fn bundled_path(
  path : String,
  fallback : String,
  directory~ : Bool = false,
) -> String {
  fn present(full : String) -> Bool {
    try {
      if directory {
        @fs.is_dir(full)
      } else {
        @fs.is_file(full)
      }
    } catch {
      _ => false
    }
  }
  let exe = @env.args()[0]
  let built = match
    exe.strip_suffix("_build/native/debug/build/cmd/forge/forge.exe") {
    Some(root) => Some(root)
    None => exe.strip_suffix("_build/native/release/build/cmd/forge/forge.exe")
  }
  match built {
    Some(root) if present(root.to_owned() + path) => root.to_owned() + path
    // moon install may put forge inside an arbitrary project. Never
    // run a neighbouring script or interpreter based on moon.mod alone.
    _ => fallback
  }
}

///|
/// Read the same two small metadata files as Atlas overview. A valid
/// overview cannot certify a pack, a draft history, or the runtime.
fn short_atlas(dir : String) -> Json raise {
  let cache = dir + "/atlas/"
  let raw = @fs.read_file_to_string(cache + "overview")
  guard read(cache + "root") is Object(top) &&
    top.get("overview") ==
    Some(
      Json::string(
        @crypto.bytes_to_hex_string(@crypto.sha256(@utf8.encode(raw))),
      ),
    ) &&
    @json.parse(raw, reject_duplicate_keys=true) is Object(m) &&
    m.get("format") == Some(1) &&
    m.contains("zones") &&
    @fs.path_exists(cache + "manifest") &&
    @fs.path_exists(dir + "/plan.json") &&
    @fs.path_exists(dir + "/world.json") &&
    @fs.path_exists(cache + "draft") == m.contains("draftRounds") else {
    raise @core.Invalid(dir + ": incomplete or changed Atlas overview")
  }
  let draft = m.contains("draftRounds")
  let review = m.get("reviewRequired") == Some(true)
  let script = bundled_path("scripts/atlas.py", "ATLAS_PY")
  let card : @core.Params = {
    "kind": "atlas",
    "status": if review {
      "review"
    } else if draft {
      "draft"
    } else {
      "index"
    },
    "currentInput": dir + "/plan.json",
    "scope": "snapshot overview digest only, zero zones",
    "unchecked": [
      "runtime", "snapshot contents", "shards", "draft history", "global replay",
    ],
    "next": ["python3", script, "overview", dir],
    "more": "docs/atlas.md",
  }
  let provide : @core.Params = Map([])
  if draft && !review {
    card["next"] = ["python3", script, "verify", dir, "NEW"]
    provide["NEW"] = "作者指定的新目录"
    card["require"] = "仅局部草稿，全量复核后确认 ok、complete 和 record"
  }
  if review {
    card["require"] = "先核对精修冲突，从认可的计划另建索引"
  }
  if script == "ATLAS_PY" {
    provide["ATLAS_PY"] = "作者提供工具仓库内 scripts/atlas.py 的路径"
  }
  if !provide.is_empty() {
    card["provide"] = Json::object(provide)
  }
  Json::object(card)
}
