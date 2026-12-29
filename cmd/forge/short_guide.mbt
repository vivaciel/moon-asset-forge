///|
/// Recognize the input only. Never discover libraries, sample a rule or
/// reconstruct scenes to offer a next step.
fn guide_short(file : String?) -> Json raise {
  guard file is Some(path) else {
    return {
      "kind": "project",
      "status": "start",
      "currentInput": null,
      "scope": "entry only",
      "unchecked": ["project files", "dependencies"],
      "next": ["search", "--short", "关键词"],
      "provide": {
        "关键词": "物件或做法，如 松树 林地。限定一类用 search --in 工具|资产|画风|渲染 [词]",
      },
      "model": ["mount", "--example"],
      "plan": ["land", "--example"],
      "hint": "按第一条 next 走。有稿用 guide --short FILE。layout FILE DIR 取点位，build FILE DIR 出模型。每稿用新目录。",
      "more": "docs/quick.md",
    }
  }
  guard @fs.path_exists(path) else {
    raise @core.Invalid(path + ": missing guide input")
  }
  if @fs.is_dir(path) {
    return short_directory(path)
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
      path + ": expected recipe, plan, world or adoption record",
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
    card["build"] = ["build", path, "NEW"]
    card["hint"] = "NEW 换成新目录。用 search --in 画风 选画法。"
    if m.get("refine") is Some(Array([_, ..])) {
      card["draft"] = ["build", path, "DRAFT", "--draft"]
      card["hint"] = "改 scene 的 position 和 yaw（度），draft 看占位，build 按 refine 换件。DRAFT、NEW 各用新目录。locate FILE 部位 查单件。search --in 画风 选画法。"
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
        .any(name => @fs.path_exists(base + name)) &&
        (@fs.is_file(base + "layout.json") catch { _ => false }) &&
        (@fs.is_file(obj) catch { _ => false }) {
        let script = short_script("scripts/preview.py", "PREVIEW_PY")
        let provide : @core.Params = { "NEW.png": "新图片路径" }
        if script == "PREVIEW_PY" {
          provide["PREVIEW_PY"] = "工具仓库内 scripts/preview.py 的路径"
        }
        return {
          "kind": "build",
          "status": "output",
          "currentInput": null,
          "scope": "layout.json and scene.obj paths only",
          "unchecked": ["layout", "geometry", "Python packages"],
          "next": ["python3", script, obj, "--output", "NEW.png"],
          "provide": Json::object(provide),
          "hint": "改形请回到作者的源配方，另选新目录 build。预览需 NumPy、Pillow 和 trimesh。",
          "more": "docs/quick.md",
        }
      }
      raise @core.Invalid(
        dir +
        ": expected trial, record, style, atlas or build directory (layout.json + scene.obj)",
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
fn short_script(path : String, fallback : String) -> String {
  match
    @env.args()[0].strip_suffix("_build/native/debug/build/cmd/forge/forge.exe") {
    Some(root) if @fs.path_exists(root.to_owned() + path) =>
      root.to_owned() + path
    // A consumer may put the binary beside the supplied scripts.
    // Only inspect the executable's own directory, never guess from a
    // separate project that happens to have a similarly named file.
    _ =>
      if @env.args()[0].rev_before("/") is Some(parent) {
        let base = parent.to_owned() + "/"
        if @fs.path_exists(base + "moon.mod") &&
          (@fs.is_file(base + path) catch { _ => false }) {
          base + path
        } else {
          fallback
        }
      } else {
        fallback
      }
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
  let script = short_script("scripts/atlas.py", "ATLAS_PY")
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
