///|
/// Forward only named options to the existing renderer. No subprocesses
/// for ordinary builds, layout-only use or library calls.
priv struct Preview {
  viewer : Bool
  dir : String
  python : String
  script : String
  flags : Array[String]
  closeup : Bool
  target : (String, Json)?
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
/// A look-only preview may refer back to the neighbouring build or an OBJ
/// in its parent. Never follow arbitrary paths or recipe metadata.
fn nearby_model(meta : Json) -> String? {
  guard meta is Object(m) &&
    m.get("format") == Some("forge-preview@1") &&
    m.get("model") is Some(String(name)) &&
    !name.contains_any(chars=":\\\u0000") &&
    name.to_lower().has_suffix(".obj") else {
    return None
  }
  match name.split("/").map(s => s.to_owned()).collect() {
    ["..", file] if file != "" => Some(name)
    ["..", dir, "scene.obj"] if !["", ".", ".."].contains(dir) => Some(name)
    _ => None
  }
}

///|
fn prior_model(dir : String) -> String raise {
  let view = dir + "/preview.json"
  if preview_exists(view) &&
    preview_exists(dir + "/preview.png") &&
    !@fs.path_exists(dir + "/layout.json") &&
    @fs.kind(view, follow_symlink=false) == @fs.Regular &&
    nearby_model(read(view)) is Some(name) {
    let path = dir + "/" + name
    if preview_exists(path) &&
      @fs.kind(path.rev_before("/").unwrap().to_owned(), follow_symlink=false) ==
      @fs.Directory &&
      @fs.kind(path, follow_symlink=false) == @fs.Regular {
      return path
    }
  }
  raise @core.Invalid(
    dir +
    ": 找不到原模型。请直接传原 OBJ，用 --like 预览目录 沿用画法。",
  )
}

///|
fn preview_file(path : String, file : String) -> String raise {
  let resolved = if @fs.path_exists(path) && @fs.is_dir(path) {
    let candidate = path + "/" + file
    if file == "scene.obj" && !@fs.path_exists(candidate) {
      return prior_model(path)
    }
    candidate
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
      key != "--keep" &&
      !(viewer && ["--art", "--render"].contains(key)) {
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
        } else if key == "--render" {
          render_path(folder + name + ".json")
        } else {
          folder + name + ".json"
        }
        if path != "none" &&
          !preview_exists(path) &&
          !(key == "--art" && portable("data", path) != "") &&
          !(key == "--render" && stock_light(path) is Some(_)) {
          raise @core.Invalid(
            path + ": missing profile, use an exact ID or JSON file",
          )
        }
        flags.push(key + "=" + path)
        rest = tail
      }
      ["--mist", value, .. tail] if !viewer => {
        let amount = @core.number(@json.parse(value), "--mist", 0, 1)
        flags.push("--mist=" + amount.to_string())
        rest = tail
      }
      ["--keep", id, .. tail] if !viewer && id != "" && !id.has_prefix("--") => {
        flags.push("--keep=" + id)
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
  // A look-only directory is itself the requested view. Raw builds keep
  // the existing default of showing original colours.
  let input = args[2]
  if !viewer &&
    !seen.contains("--compare") &&
    !seen.contains("--like") &&
    preview_exists(input + "/preview.json") &&
    !@fs.path_exists(input + "/scene.obj") {
    previous = Some(input + "/preview.json")
  }
  if previous is Some(path) && !seen.contains("--like") {
    flags.push("--like=" + path)
  }
  if viewer && portable("enabled", "") != "" {
    raise @core.Invalid(
      "交互查看请用原生版。静帧用 build 配方 新目录 --preview。",
    )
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
  let script = bundled_path(
    if viewer {
      "scripts/inspector/preview_pack.py"
    } else {
      "scripts/preview.py"
    },
    "",
  )
  let python = @env.get_env_var("FORGE_PYTHON").unwrap_or(
    bundled_path("out/viewer/bin/python", "python3"),
  )
  ensure_new(dir + (if viewer { "/preview.html" } else { "/preview.png" }))
  if !viewer {
    ensure_new(dir + "/preview.json")
  }
  // Leave only the existing build or pack operands for dispatch.
  while args.length() > index {
    ignore(args.pop())
  }
  (
    rough,
    Some({ viewer, dir, python, script, flags, closeup: false, target: None, }),
  )
}

///|
fn Preview::render(
  self : Preview,
  input : String,
  dir : String,
  report : @core.Params,
  source? : String,
  face_ranges? : Array[(Int32, String)],
) -> Unit raise {
  let output = dir +
    (if self.viewer { "/preview.html" } else { "/preview.png" })
  let argv = []
  if self.viewer {
    argv.push("--quiet")
  } else {
    argv.push("--save-view=" + dir + "/preview.json")
    if source is Some(file) {
      argv.push("--recipe=" + file)
    }
  }
  argv.append(["--output=" + output, "--", input])
  let code = if portable("enabled", "") == "" {
    self.spawn(argv, face_ranges?)
  } else {
    let job : Json = {
      "input": input,
      "output": output,
      "view": dir + "/preview.json",
      "recipe": source.unwrap_or(""),
      "flags": self.flags,
      "lights": stock_lights,
      "ranges": face_ranges
      .unwrap_or([])
      .map(pair => Json::array([pair.0, pair.1])),
    }
    let error = portable("preview", job.stringify())
    if error != "" {
      raise @core.Invalid(input + " 已保留。预览未完成，" + error)
    }
    0
  }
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
    let view = dir + "/preview.json"
    report["view"] = Json::string(view)
    if face_ranges is Some(_) &&
      @fs.kind(view, follow_symlink=false) == @fs.Regular &&
      read(view) is Object(meta) {
      for key in ["occlusion", "visibility"] {
        if meta.get(key) is Some(value) {
          report[key] = value
        }
      }
    }
    let has_art = self.flags.any(flag => {
      flag.has_prefix("--art=") && flag != "--art=none"
    })
    let hint = if has_art {
      "改稿后加 --like " + dir + " 沿用机位和画法。"
    } else if portable("enabled", "") != "" || @fs.path_exists("art") {
      "下一稿加 --compare " +
      dir +
      " 同机位对照。想换画风可搜 search 画风。"
    } else {
      "下一稿加 --compare " + dir + " 同机位对照。"
    }
    report["hint"] = Json::string(hint)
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

///|
/// show/locate may pass their output straight to the existing static build.
/// Reuse build's parser and keep the extras out of selection and shape fields.
fn drawing_options(args : Array[String]) -> Preview? raise {
  guard args is [_, "show" | "locate", _, .. rest] else { return None }
  let forwarded : Array[String] = []
  let keep = args[:3].to_owned()
  let mut tail = rest
  let mut output = None
  let mut closeup = false
  while tail is [key, .. after] {
    if key == "--local" && args[1] == "locate" {
      guard !closeup else { raise @core.Invalid("duplicate --local") }
      closeup = true
      tail = after
      continue
    }
    let count = match key {
      "--preview" => 1
      "--art" | "--render" | "--compare" | "--like" | "--mist" | "--keep" => 2
      "--eye" => 4
      _ => 0
    }
    if count > 0 {
      guard tail.length() >= count else {
        raise @core.Invalid("缺少预览参数 " + key)
      }
      forwarded.append(tail[:count].to_owned())
      tail = tail[count:]
    } else {
      if key == "--out" && after is [path, ..] {
        output = Some(path)
      }
      keep.push(key)
      tail = after
    }
  }
  if forwarded.is_empty() {
    guard closeup else { return None }
    forwarded.push("--preview")
  }
  let inspect = closeup && !keep.contains("--params")
  guard output is Some(file) &&
    !file.has_prefix("--") &&
    file.has_suffix(".json") != inspect else {
    if inspect {
      raise @core.Invalid(
        "局部看图加 --out 新目录。要改件则用 --params JSON --out 新稿.json",
      )
    }
    raise @core.Invalid("加 --out 新稿.json，预览写入同名新目录")
  }
  let dir = if inspect {
    file
  } else {
    file.strip_suffix(".json").unwrap().to_owned()
  }
  guard !dir.is_empty() && !dir.has_suffix("/") else {
    raise @core.Invalid("--out 需要新文件名或目录名")
  }
  ensure_new(dir)
  let build_args = [args[0], "build", file, dir]
  build_args.append(forwarded)
  let (_, request) = preview_options(build_args, false)
  args.clear()
  args.append(keep)
  request.map(req => { ..req, closeup, })
}

///|
fn finish_drawing(
  book : @core.Catalog,
  file : String,
  doc : Json,
  summary : @core.Params,
  view : Preview?,
  draft : Bool,
) -> Unit raise {
  save_new(file, doc)
  guard view is Some(request) else { return }
  let report = export_recipe(book, "build", file, request.dir, doc, draft, view) catch {
    @core.Invalid(message) =>
      raise @core.Invalid("配方已保存到 " + file + "。" + message)
    err =>
      raise @core.Invalid(
        "配方已保存到 " + file + "。预览未完成，" + err.to_string(),
      )
  }
  summary.remove("next")
  summary.remove("provide")
  preview_summary(summary, report, request.dir)
  if report.contains("refine") {
    summary["provide"] = { "NEW": "换件后对照用的新目录" }
  }
  if !summary.contains("hint") && report.get("hint") is Some(hint) {
    summary["hint"] = hint
  }
}

///|
fn preview_summary(
  summary : @core.Params,
  report : @core.Params,
  dir : String,
) -> Unit {
  for
    key in [
      "preview", "view", "refine", "warnings", "occlusion", "visibility", "localBounds",
    ] {
    if report.get(key) is Some(value) {
      summary[key] = value
    }
  }
  summary["dir"] = Json::string(dir)
}

///|
/// Preview a single planned zone directly from the same resolved recipe
/// as world-build. Never guess a zone or draw a partial multi-zone plan.
fn drawing_scene(
  raw : Json,
  book : @core.Catalog,
  draft~ : Bool = false,
) -> (Json, @recipe.Scene) raise {
  if !is_plan(raw) {
    let data = expand_recipe(raw, draft~)
    return (data, @recipe.build(data, book, draft~))
  }
  guard !draft else {
    raise @core.Invalid("world-plan does not support --draft")
  }
  let plan = discover(missing=[]).world_plan(raw, book)
  guard @recipe.World::new(plan.world).zones is [zone] else {
    raise @core.Invalid(
      "多区计划请用 world-plan 文件 NEW 后选区，不能只预览其中一块。",
    )
  }
  let data = plan.recipes[zone.file]
  (data, zone.build(data, book))
}

///|
fn export_recipe(
  book : @core.Catalog,
  op : String,
  file : String,
  dir : String,
  raw : Json,
  draft : Bool,
  preview : Preview?,
) -> @core.Params raise {
  let (data, scene) = drawing_scene(raw, book, draft~)
  let input = if draft && raw is Object(m) && m.contains("parts") {
    raw
  } else {
    data
  }
  export_scene(op, file, dir, input, draft, preview, scene)
}

///|
/// Fit only the selected triangles. Send one orthographic window to both
/// renderers, leaving the complete mesh available for shadows and overlaps.
fn Preview::frame_local(
  self : Preview,
  mesh : @core.Mesh,
  ranges : Array[(Int32, String)],
  id : String,
  context : Json,
) -> Json raise {
  let mut lo = @core.vec(1.0e30, 1.0e30, 1.0e30)
  let mut hi = lo.times(-1)
  fn include_point(v : @core.Vec) -> Unit {
    lo = @core.vec(lo.x.min(v.x), lo.y.min(v.y), lo.z.min(v.z))
    hi = @core.vec(hi.x.max(v.x), hi.y.max(v.y), hi.z.max(v.z))
  }
  let mut start = 0
  for pair in ranges {
    let (end, owner) = pair
    if owner == id {
      for i in start..<end {
        let (a, b, c) = mesh.faces[i]
        include_point(mesh.vertices[a])
        include_point(mesh.vertices[b])
        include_point(mesh.vertices[c])
      }
    }
    start = end
  }
  guard lo.x <= hi.x else {
    raise @core.Invalid(
      id + " 没有可预览的面，请选有几何的部件或组合。",
    )
  }
  let bounds : Json = [lo.to_json(), hi.to_json()]
  // For a move or resize keep the pre-edit footprint in frame as well.
  if self.flags.any(s => s.has_prefix("--compare=")) &&
    context is Object(m) &&
    m.get("box") is Some(Array([a, b])) {
    include_point(@core.vector(a, id, -1.0e30, 1.0e30))
    include_point(@core.vector(b, id, -1.0e30, 1.0e30))
  }
  let span = hi.plus(lo.times(-1))
  let width = 2.0 * (span.x * span.x + span.y * span.y + span.z * span.z).sqrt()
  let frame : Json = {
    "id": id,
    "center": lo.plus(hi).times(0.5).to_json(),
    "width": width.max(1.0e-6),
  }
  self.flags.push("--detail-view=" + frame.stringify(escape_slash=false))
  bounds
}

///|
fn export_scene(
  op : String,
  file : String,
  dir : String,
  data : Json,
  draft : Bool,
  preview : Preview?,
  scene : @recipe.Scene,
) -> @core.Params raise {
  let report : @core.Params = {
    "instances": scene.count(),
    "warnings": scene.warnings,
  }
  if op != "check" && !@fs.path_exists(dir) {
    @fs.create_dir(dir)
  }
  let face_ranges = if preview is Some(_) { Some([]) } else { None }
  if op != "layout" {
    let focus = if preview is Some(req) && req.target is Some((id, _)) {
      Some(id)
    } else {
      None
    }
    let mesh = scene.mesh(face_ranges?, focus?)
    if preview is Some(req) &&
      req.target is Some((id, context)) &&
      face_ranges is Some(ranges) {
      report["localBounds"] = req.frame_local(mesh, ranges, id, context)
    }
    report["bounds"] = @recipe.bounds(mesh)
    report["vertices"] = Json::number(mesh.vertices.length().to_double())
    report["triangles"] = Json::number(mesh.faces.length().to_double())
    if op == "build" {
      let path = dir + "/scene.obj"
      write_export(path, @recipe.export_obj(mesh), preview is Some(_))
      report["obj"] = Json::string(path)
      if preview is None {
        obj_preview(report, path)
      }
      report["hint"] = "已导出模型。按需用 next 看图。"
      if draft {
        if data is Object(m) && m.get("accents") == Some(true) {
          report["accents"] = ["build", file, "NEW"]
          report["hint"] = "已跳过自动细化。去掉 --draft 查看适用的接头和收边，NEW 换新目录。"
        } else if data is Object(m) && m.get("refine") is Some(Array([_, ..])) {
          report["refine"] = ["build", file, "NEW"]
          report["hint"] = "可先试光看轮廓。要换实物用 refine，NEW 换新目录。"
        } else {
          report["hint"] = "未开启细化。自由草稿搜 自动细化，占位换件搜 细化。"
        }
      }
    }
  }
  if op != "check" {
    let path = dir + "/layout.json"
    write_export(
      path,
      scene.layout().stringify(escape_slash=false),
      preview is Some(_),
    )
    report["layout"] = Json::string(path)
  }
  if preview is Some(request) {
    // Isolated plants read from the side. Never replace an explicit camera,
    // a saved view, or the framing of an assembled scene.
    if scene.count() == 1 &&
      !request.flags.any(flag => {
        flag == "--eye" ||
        flag.has_prefix("--like=") ||
        flag.has_prefix("--compare=")
      }) &&
      scene.asset_table() is [Object(a)] {
      match a.get("source") {
        Some(
          "forge/tree@1.2.0"
          | "forge/tree@1.3.0"
          | "forge/tree@1.4.0"
          | "forge/tree@1.5.0",
        ) => request.flags.append(["--eye", "0.22", "0.11", "1"])
        Some("forge/grass@1.1.0") =>
          request.flags.append(["--eye", "0.4", "0.28", "1"])
        _ => ()
      }
    }
    request.render(dir + "/scene.obj", dir, report, source=file, face_ranges?)
    if report.contains("refine") {
      report["refine"] = ["build", file, "NEW", "--compare", dir]
      report["hint"] = "需要换件时，refine 用同一机位和画法对比两稿。NEW 用新目录。"
    } else if report.contains("accents") {
      report["accents"] = ["build", file, "NEW", "--compare", dir]
      report["hint"] = "已跳过自动细化。用 accents 同机位对照接头和收边，NEW 换新目录。"
    } else if draft {
      report["hint"] = "未开启细化。自由草稿搜 自动细化，占位换件搜 细化。改形后用 --compare 旧目录 对照。"
    }
  }
  report
}
