///|
fn shelf_path(key : String) -> String raise {
  guard key.split("@").collect() is [name, version] &&
    name != "" &&
    version != "" &&
    !key.contains_any(chars=".:/\\ \n\t\r\u0000") &&
    key.length() <= 96 else {
    raise @core.Invalid("expected name@version without path separators")
  }
  let path = "shelf/" + key + ".json"
  ignore(indexed_file(path, "shelf"))
  path
}

///|
fn shelf_record(key : String) -> Json raise {
  let path = shelf_path(key)
  if !@fs.path_exists(path) && portable("data", path) == "" {
    raise @core.Invalid(
      key +
      ": missing kept version. Run guide to check cwd, then copy the selected shelf/NAME@VERSION.json and supply its compiled implementations",
    )
  }
  let record = read(path)
  guard record is Object(m) &&
    m.get("format") == Some(1) &&
    m.get("info") is Some(Object(info)) &&
    info.get("id") == Some(Json::string(key)) else {
    raise @core.Invalid(path + ": invalid or mismatched kept version")
  }
  record
}

///|
fn keep_item(
  book : @core.Catalog,
  input : String,
  key : String,
  flags : ArrayView[String],
) -> Unit raise {
  let path = shelf_path(key)
  ensure_new(path)
  let mut style = None
  let mut about = None
  let mut i = 0
  while i + 1 < flags.length() {
    match flags[i] {
      "--style" if style is None => style = Some(read(flags[i + 1]))
      "--about" if about is None =>
        about = Some(@json.parse(flags[i + 1], reject_duplicate_keys=true))
      _ => break
    }
    i += 2
  }
  if i != flags.length() {
    raise @core.Invalid(
      "keep PICK_OR_INTENT NAME@VERSION [--style FILE] [--about JSON]",
    )
  }
  let saved = read(input)
  let (picked, id, file, edit, kind) = if saved is Object(m) &&
    m.contains("basis") {
    let (selection, id, file, look, patch) = read_intent(book, saved)
    (
      selection,
      id,
      file,
      if look {
        None
      } else {
        Some(patch)
      },
      if look {
        "overrides"
      } else {
        "intent"
      },
    )
  } else {
    let (selection, id, file) = resolve_pick(book, input, saved)
    (selection, id, file, None, "overrides")
  }
  let pick = if saved is Object(r) {
    r.get_or_default("pick", saved)
  } else {
    saved
  }
  style = selection_style(pick, style)
  let record = discover(missing=[]).keep(
    picked.scene,
    picked.template,
    picked.expanded,
    id,
    book,
    style?,
    edit?,
  )
  guard record is Object(m) && m.get("info") is Some(Object(info)) else {
    raise @core.Invalid("invalid record")
  }
  info["id"] = Json::string(key)
  info["kind"] = "kept"
  if picked.region is Some(region) {
    info["zone"] = Json::string(region.id)
    info["template"] = Json::string(region.file)
  }
  if picked.region is Some(_) || info.contains("mount") {
    info["styleInput"] = if style is Some(_) { "provided" } else { "default" }
  }
  info["version"] = Json::string(key.rev_after("@").unwrap().to_owned())
  info["editMode"] = Json::string(kind)
  info["origin"] = Json::string(
    if file.has_prefix("/") || file.contains("..") {
      file.rev_after("/").map(s => s.to_owned()).unwrap_or("recipe")
    } else {
      file
    },
  )
  if about is Some(data) {
    guard data is Object(meta) else {
      raise @core.Invalid("expected about object")
    }
    for k, v in meta {
      match k {
        "purpose" | "note" | "origin" if v is String(s) && s != "" =>
          info[k] = v
        "tags" if v is Array(a) && a.iter().all(x => x is String(s) && s != "") =>
          info[k] = v
        _ => raise @core.Invalid("expected purpose, tags, note or origin")
      }
    }
  }
  ignore(@recipe.Kept::open(record, book))
  make_dir("shelf")
  save_new(path, record)
  println(Json::object(info).stringify(escape_slash=false))
}

///|
fn shelf(book : @core.Catalog, query : String, offset : Int32) -> Unit raise {
  if offset < 0 {
    raise @core.Invalid("negative offset")
  }
  let hits : Array[Json] = []
  let words = query.to_lower().split(" ").map(s => s.to_owned()).collect()
  fn matches(v : Json) -> Bool {
    let text = v.stringify(escape_slash=false).to_lower()
    words.iter().all(w => text.contains(w))
  }
  let mut kept = 0
  for info in shelf_index() {
    guard info.get("id") is Some(String(key)) else {
      raise @core.Invalid("invalid shelf id")
    }
    if !matches(Json::object(info)) {
      continue
    }
    let row = info.copy()
    if info.get("requires") is Some(Array(codes)) {
      let missing = codes.filter(v => v is String(name) && !book.contains(name))
      if !missing.is_empty() {
        row["missingCode"] = Json::array(missing)
      }
    }
    row["place"] = ["place", key, "-", "NEW"]
    if info.get("materials") is Some(Array(names)) &&
      names.iter().any(v => v != Json::string("default")) {
      row["materials"] = Json::array(names[:names.length().min(6)].to_owned())
      if query != key && names.length() > 6 {
        row["moreMaterials"] = Json::number((names.length() - 6).to_double())
      }
      if query == key {
        row["materials"] = Json::array(names)
        if info.get("nodes") != Some(1) {
          row["parts"] = "locate FILE --under ID --material KEY --style STYLE"
        }
      }
    } else if query != key {
      row.remove("materials")
    }
    if query != key {
      for
        field in [
          "registeredAs", "requires", "source", "footprint", "editMode", "note",
          "mount",
        ] {
        row.remove(field)
      }
    } else {
      row["adopt"] = ["adopt", key, "FILE", "NEW", "--rule", "ID"]
      row["borrow"] = ["borrow", key, "FILE", "NEW", "--to", "PICK"]
    }
    hits.push(Json::object(row))
    kept += 1
  }
  let missing = []
  let project = discover(missing~)
  for item in project.search("", book) {
    if matches(item) {
      hits.push(item)
    }
  }
  let total = hits.length()
  let start = offset.min(total)
  let end = (start + 5).min(total)
  let report : Json = {
    "total": total,
    "kept": kept,
    "standard": total - kept,
    "missing": missing,
    "offset": offset,
    "hits": hits[start:end].to_owned(),
    "nextOffset": if end < total {
      Json::number(end.to_double())
    } else {
      Json::null()
    },
  }
  println(report.stringify(escape_slash=false))
}

///|
fn use_item(
  book : @core.Catalog,
  op : String,
  key : String,
  file : String,
  dir : String,
  flags : ArrayView[String],
) -> Unit raise {
  ensure_new(dir)
  let kept = @recipe.Kept::open(shelf_record(key), book)
  let mut i = 0
  let mut zone = None
  let mut copy = None
  let mut input_style = None
  let mut placement : Json = { "id": "item" }
  if op == "place" && flags.length() > 0 && !flags[0].has_prefix("--") {
    placement = @json.parse(flags[0], reject_duplicate_keys=true)
    i += 1
  }
  let mut style = None
  let mut look = true
  while i < flags.length() {
    match flags[i] {
      "--style" if style is None && i + 1 < flags.length() => {
        input_style = Some(flags[i + 1])
        style = Some(read(flags[i + 1]))
        i += 2
      }
      "--zone" if op == "borrow" && zone is None && i + 1 < flags.length() => {
        zone = Some(flags[i + 1])
        i += 2
      }
      "--copy" if op == "borrow" && copy is None && i + 1 < flags.length() => {
        copy = Some(flags[i + 1])
        i += 2
      }
      "--edit" if look && op == "borrow" => {
        look = false
        i += 1
      }
      _ => break
    }
  }
  let raw : Json = if file == "-" && op == "place" {
    { "format": 1, "seed": 42, "assets": [], "scene": [] }
  } else {
    read(file)
  }
  if op == "place" {
    if flags.length() != i {
      raise @core.Invalid(
        "place NAME@VERSION FILE|- NEW [PLACEMENT_JSON] [--style FILE]",
      )
    }
    let batch = kept.place(discover(missing=[]), raw, placement, book, style?)
    let file = if batch.style is Some(_) {
      Some(dir + "/style.json")
    } else {
      input_style
    }
    if batch.report is Object(r) && r.get("kind") == Some("plan") {
      r["next"] = ["world-plan", dir + "/result.json", "NEW"]
    } else if file is Some(path) &&
      batch.report is Object(r) &&
      r.get("id") is Some(String(root)) &&
      r.contains("partMaterials") {
      r["locate"] = [
        "locate",
        dir + "/result.json",
        "--under",
        root,
        "--material",
        "KEY",
        "--style",
        path,
        "--save",
        "PICK",
      ]
    }
    write_reuse(batch, key, dir, false)
  } else {
    guard i + 1 < flags.length() &&
      (
        flags[i] == "--ids" ||
        flags[i] == "--to" ||
        (flags[i] == "--set" && i + 2 == flags.length())
      ) else {
      raise @core.Invalid(
        "borrow NAME@VERSION FILE NEW [--zone KEY] [--copy NEW_WORLD.json] [--style FILE] [--edit] (--to PICK... | --ids ID... | --set SET)",
      )
    }
    if is_plan(raw) {
      raise @core.Invalid(
        "borrow needs a recipe or world manifest. Generate the plan with world-plan first, then borrow into WORLD --zone KEY",
      )
    }
    let region = match zone {
      Some(key) => Some(@recipe.World::new(raw).zone(key))
      None => {
        if raw is Object(doc) && doc.contains("zones") {
          raise @core.Invalid("borrow into a world with --zone KEY")
        }
        None
      }
    }
    let template = match region {
      Some(z) => read(folder(file) + z.file)
      None => raw
    }
    let expanded = expand_recipe(template)
    let scene = match region {
      Some(z) => z.build(expanded, book)
      None => @recipe.build(expanded, book)
    }
    apply_reuse(
      book,
      { raw, template, expanded, scene, input: file, zone, },
      "unit",
      if look {
        Json::empty_object()
      } else {
        kept.edit
      },
      look,
      style,
      flags[i:],
      key,
      dir,
      Some(kept),
      copy,
    )
  }
}

///|
fn shelf_offset(n : String) -> Int32 raise {
  let num = @core.number(@json.parse(n), "offset", 0, 100000000)
  if num.floor() != num {
    raise @core.Invalid("expected integer offset")
  }
  num.to_int()
}

///|
fn shelf_index() -> Array[@core.Params] raise {
  let entries = portable_rows("shelf")
  if @fs.path_exists("shelf") {
    if @fs.kind("shelf", follow_symlink=false) != @fs.Directory {
      raise @core.Invalid("expected shelf directory")
    }
    let files = @fs.read_dir("shelf").to_owned()
    files.sort()
    for file in files {
      guard file.strip_suffix(".json") is Some(base) else { continue }
      let key = base.to_owned()
      guard shelf_record(key) is Object(m) &&
        m.get("info") is Some(Object(info)) else {
        raise @core.Invalid(file)
      }
      entries.push(info)
    }
  }
  entries
}

///|
fn search(
  book : @core.Catalog,
  text : String,
  offset : Int32,
  short~ : Bool = false,
  section~ : String = "auto",
  with_asset? : String,
  output~ : Array[String] = [],
  placement~ : Array[String] = [],
  thumbnails~ : Bool = false,
) -> Unit raise {
  let sample = if short && text == "随便看看" {
    if !output.is_empty() || with_asset is Some(_) {
      raise @core.Invalid("随便看看只浏览，选定一项后再起稿。")
    }
    match @env.rand(3) {
      Some(b) => b[0].to_int() * 65536 + b[1].to_int() * 256 + b[2].to_int()
      None => @env.now().to_int()
    }
  } else {
    0
  }
  let missing = []
  let issues = []
  let invalid_cards = []
  let scope = @recipe.search_section(section)
  let visual = scope == "画风" || scope == "渲染"
  let profiles = if short { creator_profiles(scope, invalid_cards) } else { [] }
  let cards = if scope == "auto" || scope == "资产" {
    style_index(invalid_cards)
  } else {
    []
  }
  if scope == "auto" || scope == "工具" {
    cards.append(detail_index(invalid_cards))
  }
  let terms = @project.creator_terms()
  let needs_unit = with_asset is Some(_) ||
    (
      !terms.placements.contains(terms.aliases.get(text).unwrap_or(text)) &&
      (
        text.contains(" ") ||
        terms.placements.any(p => text.contains(p)) ||
        terms.aliases
        .keys()
        .any(k => {
          terms.placements.contains(terms.aliases[k]) && text.contains(k)
        })
      )
    )
  let project = if visual || (scope == "工具" && !needs_unit) {
    @recipe.Project::new()
  } else {
    discover(missing~)
  }
  let kept = if visual || scope == "工具" { [] } else { shelf_index() }
  let methods = if visual || scope == "工具" {
    []
  } else {
    method_index(issues)
  }
  let result = if short {
    project.discover_short(
      text,
      book,
      kept~,
      methods~,
      cards~,
      terms~,
      section=scope,
      tools=@project.creator_tools(),
      topics=@project.creator_topics(),
      sample~,
      profiles~,
      with_asset?,
      offset~,
    )
  } else {
    project.discover(text, book, kept~, methods~, cards~, offset~)
  }
  if result is Object(data) {
    if short &&
      scope == "画风" &&
      text == "" &&
      offset == 0 &&
      data.get("hits") is Some(Array([_, ..])) {
      data["gallery"] = "https://github.com/vivaciel/moon-asset-forge/blob/main/docs/looks/README.md"
    }
    method_warnings(data, issues)
    if !invalid_cards.is_empty() {
      data["invalidCards"] = {
        "total": invalid_cards.length(),
        "files": invalid_cards[:invalid_cards.length().min(3)].to_owned(),
      }
    }
    if !short {
      data["locate"] = ["locate", "FILE", text]
    }
    if !missing.is_empty() {
      data["missing"] = Json::array(
        missing[:missing.length().min(3)].map(s => Json::string(s)),
      )
      data["missingCount"] = Json::number(missing.length().to_double())
    }
  }
  if thumbnails {
    show_thumbnails(book, result)
    return
  }
  if short &&
    portable("enabled", "") != "" &&
    text == "" &&
    scope == "auto" &&
    result is Object(m) {
    m["hint"] = "可搜一句场景描述。search 随便看看 换一组。看小图用 search 自然植被 --preview 或 search 画风 古风 --preview，只取本页。"
  }
  if !output.is_empty() {
    draw_hit(result, output + placement)
    return
  }
  if !placement.is_empty() &&
    result is Object(page) &&
    page.get("hits") is Some(Array(hits)) {
    for hit in hits {
      if hit is Object(item) &&
        item.get("next")
        is Some(Array(["show", _, "--example", "--with", _] as next)) {
        item["next"] = Json::array(next + placement.map(Json::string))
      }
    }
  }
  println(result.stringify(escape_slash=false))
}

///|
/// The shell can pass a phrase in one argument or as two words. Interpret
/// options only after the query and keep asset names and paths unchanged.
fn short_search(
  book : @core.Catalog,
  text : String,
  flags : ArrayView[String],
  section~ : String = "auto",
) -> Unit raise {
  let cut = flags.iter().take_while(s => s != "--out").count()
  let output = flags[cut:].to_owned()
  let thumbnails = output.is_empty() && flags is [.., "--preview"]
  let flags = flags[:if thumbnails { cut - 1 } else { cut }]
  let (query, rest) = match flags {
    [second, .. rest] if !second.has_prefix("--") => (text + " " + second, rest)
    _ => (text, flags)
  }
  // Leave external drawings and explicit sizes to show. A text search
  // carries the author's selection in next without opening the drawing.
  let mut tail = rest
  let mut with_asset = None
  let mut offset = None
  let placement = []
  while !tail.is_empty() {
    match tail {
      ["--with", key, .. more] if with_asset is None && !key.has_prefix("--") => {
        with_asset = Some(key)
        tail = more
      }
      ["--offset", n, .. more] if offset is None => {
        offset = Some(shelf_offset(n))
        tail = more
      }
      ["--asset" | "--group" | "--id", key, .. more] if key != "" &&
        !key.has_prefix("--") => {
        placement.push(tail[0])
        placement.push(key)
        tail = more
      }
      ["--size", w, d, .. more] if !w.has_prefix("--") && !d.has_prefix("--") => {
        placement.append(["--size", w, d])
        tail = more
      }
      _ =>
        raise @core.Invalid(
          "search 关键词 [--with @文件 [--asset 定义名 | --group 组名]] [--offset N] [--out 新稿.json]",
        )
    }
  }
  if !placement.is_empty() && (with_asset is None || thumbnails) {
    raise @core.Invalid(
      "指定摆法请用 --with 对象。生成预览请加 --out 新稿.json。",
    )
  }
  let (domain, needle) = @recipe.creator_query(section, query)
  search(
    book,
    needle,
    offset.unwrap_or(0),
    short=true,
    section=domain,
    with_asset?,
    output~,
    placement~,
    thumbnails~,
  )
}

///|
fn scoped_search(
  book : @core.Catalog,
  name : String,
  rest : ArrayView[String],
) -> Unit raise {
  let section = @recipe.search_section(name)
  if section == "auto" {
    raise @core.Invalid("search --in 工具|资产|画风|渲染 [关键词]")
  }
  let flags = match rest {
    [.. flags, "--short"] => flags
    _ => rest
  }
  match flags {
    [text, .. tail] if !text.has_prefix("--") =>
      short_search(book, text, tail, section~)
    _ => short_search(book, "", flags, section~)
  }
}

///|
/// Only consume a ready sketch or a placement built by discover_short.
/// Do not run arbitrary next steps (guides, editing actions, placeholders).
fn draw_hit(result : Json, output : Array[String]) -> Unit raise {
  guard output is ["--out", file, ..] &&
    file.has_suffix(".json") &&
    !file.has_prefix("--") else {
    raise @core.Invalid("search 关键词 --out 新稿.json [--preview]")
  }
  ensure_new(file)
  guard result is Object(page) &&
    page.get("hits") is Some(Array([Object(hit), ..])) else {
    raise @core.Invalid("没有命中。去掉 --out 查看检索建议。")
  }
  if page.contains("topic") && hit.get("query") is Some(String(query)) {
    launch(["forge", "search", query] + output)
    return
  }
  match hit.get("next") {
    Some(["show", String(id), String("--example" | "--draft" as mode)]) =>
      launch(["forge", "show", id, mode] + output)
    Some(["guide", "--short", String(path)]) if hit.get("kind") == Some("scene") =>
      launch(["forge", "show", "@" + path] + output)
    Some(["show", String(id), "--example", "--with", String(unit)]) =>
      launch(["forge", "show", id, "--example", "--with", unit] + output)
    Some(["build" | "world-plan", "草稿.json", ..]) if hit.get("kind") ==
      Some("technique") &&
      page.get("example") is Some(Object(_) as doc) =>
      launch(["forge", "show", "example"] + output, sketch=doc)
    _ =>
      raise @core.Invalid(
        "首项没有可直接生成的配方。去掉 --out 看 next。",
      )
  }
}

///|
fn draw_sketch(args : Array[String], doc : Json) -> Unit raise {
  let book = @project.catalog()
  let file = args[4]
  let view = drawing_options(args)
  guard args.length() == 5 else {
    raise @core.Invalid("草稿只支持 --out 新稿.json 和预览选项")
  }
  if view is None {
    ignore(drawing_scene(doc, book))
  }
  let summary : @core.Params = {
    "saved": file,
    "next": ["build", file, "NEW", "--preview"],
    "provide": { "NEW": "新目录" },
  }
  if is_plan(doc) && view is None {
    summary["next"] = ["world-plan", file, "NEW"]
    summary["hint"] = "搜索时加 --preview 即可看图。多区导出按 world-plan 继续。"
  }
  finish_drawing(book, file, doc, summary, view, false)
  println(Json::object(summary).stringify(escape_slash=false))
}
