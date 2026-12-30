///|
/// Forward only named options to the existing renderer. No subprocesses
/// for ordinary builds, layout-only use or library calls.
priv struct Preview {
  viewer : Bool
  python : String
  script : String
  flags : Array[String]
}

///|
#cfg(target="native")
#borrow(data)
extern "C" fn spawn_preview(data : Bytes, size : Int32) -> Int32 = "forge_preview_spawn"

///|
#cfg(not(target="native"))
fn spawn_preview(_data : Bytes, _size : Int32) -> Int32 {
  -1
}

///|
fn preview_exists(path : String) -> Bool {
  @fs.is_file(path) catch {
    _ => false
  }
}

///|
fn preview_file(path : String, file : String) -> String raise {
  let resolved = if @fs.path_exists(path) && @fs.is_dir(path) {
    path + "/" + file
  } else {
    path
  }
  guard preview_exists(resolved) else {
    raise @core.Invalid(resolved + ": missing preview input")
  }
  resolved
}

///|
/// Normalize build / pack preview flags before the existing dispatch.
/// Raw build and pack syntax stays available, including trailing --draft.
fn preview_options(
  args : Array[String],
  draft : Bool,
) -> (Bool, Preview?) raise {
  guard args is [_, "build" | "pack" as op, _, dir, .. tail] else {
    return (draft, None)
  }
  if dir.has_prefix("--") {
    raise @core.Invalid(op + " FILE DIR [--preview] 需要输出目录")
  }
  let viewer = op == "pack"
  let mut index = 4
  if viewer && tail is [style, ..] && !style.has_prefix("--") {
    index += 1
  }
  if args.length() == index {
    return (draft, None)
  }
  let mut rest = args[index:]
  let flags : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  let mut rough = draft
  let mut previous = None
  while rest is [key, ..] {
    if seen.contains(key) &&
      !(viewer && ["--art", "--render", "--keep"].contains(key)) {
      raise @core.Invalid("duplicate " + key)
    }
    seen[key] = true
    match rest {
      ["--draft", .. tail] if !rough => {
        rough = true
        rest = tail
      }
      ["--preview", .. tail] => rest = tail
      ["--art" | "--render", name, .. tail] => {
        let folder = if key == "--art" { "art/" } else { "render/" }
        let path = if name.has_suffix(".json") || (name == "none" && !viewer) {
          name
        } else {
          folder + name + ".json"
        }
        if path != "none" && !preview_exists(path) {
          raise @core.Invalid(
            path + ": missing profile, use an exact ID or JSON file",
          )
        }
        flags.push(key + "=" + path)
        rest = tail
      }
      ["--eye", x, y, z, .. tail] if !viewer => {
        ignore(
          @core.vector(
            [@json.parse(x), @json.parse(y), @json.parse(z)],
            "--eye",
            -1.0e12,
            1.0e12,
          ),
        )
        flags.append(["--eye", x, y, z])
        rest = tail
      }
      ["--like", path, .. tail] if !viewer => {
        flags.push("--like=" + preview_file(path, "preview.json"))
        rest = tail
      }
      ["--compare", path, .. tail] if !viewer => {
        flags.push("--compare=" + preview_file(path, "scene.obj"))
        if @fs.is_dir(path) && preview_exists(path + "/preview.json") {
          previous = Some(path + "/preview.json")
        }
        rest = tail
      }
      ["--keep" | "--three" | "--views", value, .. tail] if viewer => {
        if key != "--keep" && !preview_exists(value) {
          raise @core.Invalid(value + ": missing " + key + " input")
        }
        flags.push(key + "=" + value)
        rest = tail
      }
      ["--model", .. tail] if viewer => {
        flags.push(key)
        rest = tail
      }
      _ =>
        raise @core.Invalid(
          "unknown or incomplete " + key + ", see " + op + " --help",
        )
    }
  }
  if previous is Some(path) && !seen.contains("--like") {
    flags.push("--like=" + path)
  }
  if viewer && seen.contains("--keep") && !seen.contains("--art") {
    raise @core.Invalid(
      "--keep ID 需要 --art，只保留选定实例的底色",
    )
  }
  if viewer && !seen.contains("--three") {
    let archive = @env.get_env_var("FORGE_THREE").unwrap_or(
      "out/review/three-0.174.0.tgz",
    )
    guard preview_exists(archive) else {
      raise @core.Invalid(
        "交互预览需要 --three three-0.174.0.tgz 或 FORGE_THREE。仅生成包时省略预览选项。",
      )
    }
    flags.push("--three=" + archive)
  }
  let provide : @core.Params = Map([])
  let script = preview_script(provide, viewer~)
  if !provide.is_empty() {
    raise @core.Invalid(
      "未找到随工具提供的预览脚本。可在工具仓库构建 native 版，或单独导出后运行预览脚本。",
    )
  }
  let python = @env.get_env_var("FORGE_PYTHON").unwrap_or(
    short_script("out/viewer/bin/python", "python3"),
  )
  ensure_new(dir + (if viewer { "/preview.html" } else { "/preview.png" }))
  if !viewer {
    ensure_new(dir + "/preview.json")
  }
  // Leave only the existing build or pack operands for dispatch.
  while args.length() > index {
    ignore(args.pop())
  }
  (rough, Some({ viewer, python, script, flags, }))
}

///|
fn Preview::render(
  self : Preview,
  input : String,
  dir : String,
  report : @core.Params,
) -> Unit raise {
  let output = dir +
    (if self.viewer { "/preview.html" } else { "/preview.png" })
  let argv = [self.python, "-B", "--", self.script]
  argv.append(self.flags)
  if self.viewer {
    argv.push("--quiet")
  } else {
    argv.push("--save-view=" + dir + "/preview.json")
  }
  argv.append(["--output=" + output, "--", input])
  let data = @utf8.encode(argv.join("\u0000") + "\u0000")
  let code = spawn_preview(data, data.length())
  if code != 0 || !preview_exists(output) {
    raise @core.Invalid(
      input +
      ": 模型已保留，预览未完成（" +
      code.to_string() +
      "）。检查 Python 环境 FORGE_PYTHON 与预览依赖。可直接用已有模型重试。",
    )
  }
  report["preview"] = Json::string(output)
  if !self.viewer {
    report["view"] = Json::string(dir + "/preview.json")
    report["hint"] = "下一稿用 --like 上次目录 沿用机位与画法。只换画面时直接传 OBJ。"
  }
}

///|
/// Existing render inputs need neither the project catalog nor a rebuild.
fn Preview::reuse(
  self : Preview,
  input : String,
  dir : String,
  draft : Bool,
  has_style : Bool,
) -> Bool raise {
  let directory = @fs.path_exists(input) && @fs.is_dir(input)
  if !directory &&
    !input.to_lower().has_suffix(".obj") &&
    !(self.viewer &&
    input.has_suffix(".json") &&
    read(input) is Object(m) &&
    m.contains("packVersion")) {
    return false
  }
  if draft || has_style || (self.viewer && input.to_lower().has_suffix(".obj")) {
    raise @core.Invalid(
      "已有模型不能重新换件或套用材质。静帧用 build OBJ，交互稿用 pack 清单。",
    )
  }
  let path = preview_file(
    input,
    if self.viewer {
      "pack.json"
    } else {
      "scene.obj"
    },
  )
  make_dir(dir)
  let report : @core.Params = { "input": path, "rebuilt": false }
  self.render(path, dir, report)
  println(Json::object(report).stringify(escape_slash=false))
  true
}
