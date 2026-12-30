///|
fn locate_help() -> Unit {
  println(
    "从物件到做法用 search \"树 林地\"。已有资产用 search 做法 --with ID|@FILE，跟随 next 取配方。",
  )
  println(
    "曲面装配 surface，造型和材质 style，远近细节 detail。各命令用 --help 查参数、--example 取示例。",
  )
  println(
    "forge guide --short [PATH] 只看下一步，guide [FILE] 详查项目及输入。trace PLAN ID 追查全局摆位。",
  )
  println(
    "locate WORLD [TEXT | --id ID] 默认跨区分页。按 --zone KEY 限域、查子件、材质或存整批。",
  )
  println(
    "限定一类用 search --in 工具|资产|画风|渲染 [关键词]。旧版完整检索用 search --full 关键词 [--offset N]。method-save FILE 名称@版本 收录，method-use 名称@版本 NEW [@PATCH] 重算",
  )
  println(
    "adopt 名称@版本 FILE NEW --rule 摆位ID [--style FILE] 让新增位置沿用这一版",
  )
  println(
    "沿曲线装配 mount 短用法，mount --example，frames FILE ID 0.2 0.8 取局部和世界姿态。",
  )
  println(
    "配方共用同级前序规则的槽位可写 follow，示例见 docs/layers.md",
  )
  println(
    "show forge/field@1 --example 野外散布，show forge/mask@1 --example 规则空位",
  )
  println(
    "slots FILE BATCH 只把一条顶层规则展开成可编辑点位，输出完整配方或计划",
  )
  println(
    "slots --example 自写算法将 key 和 position 写入摆位的 slots，可继续用 follow",
  )
  println(
    "world-plan --example | world-plan PLAN.json NEW 全程布点并分区 | world NEW/world.json DIR [区键]",
  )
  println(
    "world-diff PLAN NEXT_PLAN 对比两个全局计划的物件进出、姿态、选型、种子和换区。",
  )
  println(
    "world-audit BEFORE.json AFTER.json [--follow] [--all] 检查世界编辑漂移，按 ok 和 complete 判断",
  )
  println("keep PICK或INTENT 名称@版本 [--style FILE] [--about JSON]")
  println(
    "place 名称@版本 FILE或- NEW [摆位JSON] [--style FILE] | borrow 名称@版本 FILE NEW [--style FILE] [--edit] (--to PICK... | --ids ID... | --set SET)",
  )
  println(
    "forge locate FILE [TEXT] [--zone Z] [--labels STORY] [--batch RULE_PATH] [--in NAME]... [--under ID | --children ID] [--id ID] [--material KEY --style FILE] [--offset N] [--limit N] [--save PICK.json | --save-set SET]",
  )
  println(
    "--in 逐级按名称限域，--id 精查。--save 只存唯一命中，--save-set 存全部命中。",
  )
  println(
    "locate 配方 部位名 --params JSON|@文件 --out 新稿.json 只改唯一命中的一件，加 --preview 或 --compare 旧目录 看图",
  )
  println(
    "locate 配方 --id ID --local --out 新目录 看这件和周围。改件时加 --local --compare 旧目录 局部对照。",
  )
  println("locate FILE --check-set SET 只读复验整批选择")
  println("try-edit PICK.json '{\"color\":[10,60,90]}' WORK 先预览")
  println(
    "focus-apply WORK 生成副本 | check-edit WORK 原包清单 [STYLE] [--copy COPY]",
  )
  println(
    "take PICK INTENT [--work WORK | --look] | reuse INTENT NEW [--style FILE] [--file FILE] (--to PICK... | --ids ID... | --set SET)",
  )
  println(
    "大图用 python3 scripts/atlas.py index PLAN NEW，edit 局部试改，diff --local 同链复查，verify 全量采用，见 docs/atlas.md。world-plan --grid-example 自动分区。locate FILE [TEXT] --near X Z 半径 按世界坐标查锚点。",
  )
  println(
    "land PLAN --road ID 查实际路线，space 引用道路，land.bands 筛选渐变。land PLAN --preflight 预检，land.intent 指定 onFail 和可选 try。--status blocked 查阻断，resolved 查退让。land PLAN --space @FILE 按 size 和 points 或 rect 试放。land --example 取地形、道路与跨区避让计划。land FILE --expand 展开高度和路线，land FILE --id BATCH/KEY 查冲突，--near X Z R [--skipped] 查附近，--point X Z 查地面，--candidates 导出全部。world-plan FILE NEW 分区。",
  )
  println("list TEXT | show ID --brief | show ID --example")
}

///|
priv struct Located {
  result : Json
  selection : Selection?
  pick : Json?
}

///|
fn locate_request(
  book : @core.Catalog,
  file : String,
  zone : String?,
  labels : String?,
  request : Json,
  save : Bool,
  members~ : Bool = false,
) -> Located raise {
  let source = read(file)
  let names = match labels {
    None => Json::empty_object()
    Some(path) => {
      guard read(path) is Object(story) &&
        story.get("labels") is Some(Object(m)) else {
        raise @core.Invalid(path + ": expected labels object")
      }
      Json::object(m)
    }
  }
  let roles = match optional_doc("forge.labels.json") {
    None => Json::empty_object()
    Some(Object(m)) if m.get("roles") is Some(v) && m.length() == 1 => v
    _ => raise @core.Invalid("expected forge.labels.json with roles")
  }
  if is_plan(source) {
    raise @core.Invalid(
      "先用 world-plan " +
      file +
      " NEW 生成世界，再 locate NEW/world.json",
    )
  }
  if zone is None && source is Object(doc) && doc.contains("zones") {
    if members {
      raise @core.Invalid("--save-set requires --zone KEY for worlds")
    }
    let result = discover(missing=[]).locate_world(
      @recipe.World::new(source),
      book,
      request,
      name => read(folder(file) + name),
      labels=names,
      roles~,
    )
    if save &&
      result is Object(m) &&
      m["status"] == "unique" &&
      m["zone"] is String(key) {
      // Use the ordinary zone pick. Mark it so try-edit also rechecks
      // uniqueness in the same spatial scope, even for a one-row page.
      let one = locate_request(book, file, Some(key), labels, request, true)
      guard one.pick is Some(Object(p)) &&
        one.selection is Some(selected) &&
        selected.source == source &&
        m["hits"] is Array([Object(hit)]) else {
        raise @core.Invalid("world changed during selection")
      }
      let expected = hit.copy()
      expected.remove("zone")
      if p.get("hit") != Some(Json::object(expected)) {
        raise @core.Invalid("world changed during selection")
      }
      p["worldSearch"] = true
      return { ..one, result, }
    }
    return { result, selection: None, pick: None, }
  }
  let region = match zone {
    Some(key) => Some(@recipe.World::new(source).zone(key))
    None => None
  }
  let input = match region {
    Some(z) => read(folder(file) + z.file)
    None => source
  }
  let project = input_project(input)
  let raw = recipe_input(input, book, project~)
  let expanded = project.expand(raw)
  let scene = match region {
    Some(z) => z.build(expanded, book)
    None => @recipe.build(expanded, book)
  }
  guard request is Object(q) else {
    raise @core.Invalid("expected locate query")
  }
  let filter = q.copy()
  let style = match q.get("style") {
    Some(String(path)) => {
      filter.remove("style")
      Some(read(path))
    }
    None => None
    _ => raise @core.Invalid("expected style file")
  }
  // A verified adoption pins the pack style even for a group without a
  // material of its own. It is evidence for reuse, not a material filter.
  let mut criteria = style
  if filter.get("pin") == Some(true) &&
    filter.contains("id") &&
    style is Some(_) {
    filter.remove("pin")
    criteria = None
  }
  let result = project.locate(
    scene,
    raw,
    book,
    Json::object(filter),
    style?=criteria,
    zone?=region,
    labels=names,
    roles~,
    members~,
  )
  if !save &&
    !members &&
    source is Object(doc) &&
    doc.get("parts") is Some(Object(parts)) &&
    result is Object(r) &&
    r.get("status") == Some("unique") &&
    r.get("hits") is Some(Array([Object(hit)])) &&
    hit.get("id") is Some(String(id)) &&
    parts.get(id) is Some(Object(part)) &&
    !part.contains("ref") {
    r["editHint"] = if !part.contains("source") &&
      !part.contains("asset") &&
      part.get("back") is Some(String(front)) {
      Json::string(
        "背面沿用 \{front}。只改本面用 --params JSON --out 新稿.json，删掉例外字段可恢复跟随。",
      )
    } else if part.contains("asset") ||
      parts
      .values()
      .any(v => v is Object(p) && p.get("asset") == Some(Json::string(id))) {
      "这件复用了形状。只改它用 --params JSON --out 新稿.json。一起改请编辑 parts 中的原型。"
    } else if parts
      .values()
      .any(v => {
        v is Object(p) &&
        !p.contains("source") &&
        !p.contains("ref") &&
        !p.contains("asset") &&
        p.get("back") == Some(Json::string(id))
      }) {
      "用 --params JSON --out 新稿.json 修改，背面未单独指定的字段会跟着变。只改背面用它自己的 ID。"
    } else {
      "直接改草稿 parts 里的同名部件，或加 --params JSON --out 新稿.json。"
    }
  }
  if members {
    if result is Object(r) && r.get("members") is Some(ids) {
      r.remove("members")
      let snapshot : Json = {
        "format": 1,
        "file": file,
        "query": request,
        "labels": labels,
        "names": names,
        "roles": roles,
        "ids": ids,
        "source": source,
        "expanded": if expanded == source {
          Json::null()
        } else {
          expanded
        },
        "layout": scene.layout(),
      }
      if snapshot is Object(m) && region is Some(z) {
        m["zone"] = Json::string(z.id)
        m["template"] = raw
      }
      if snapshot is Object(m) && style is Some(bindings) {
        m["style"] = bindings
      }
      return { result, selection: None, pick: Some(snapshot), }
    }
    return { result, selection: None, pick: None, }
  }
  if save &&
    result is Object(r) &&
    r["status"] == "unique" &&
    r["hits"] is Array([Object(hit)]) &&
    hit["id"] is String(id) {
    let selected = make_selection(
      file, source, raw, expanded, scene, region, id,
    )
    let pick : Json = {
      "format": 1,
      "query": request,
      "trail": r.get_or_default("trail", []),
      "labels": labels,
      "hit": Json::object(hit),
      "context": selected.context,
    }
    if pick is Object(m) && style is Some(bindings) {
      m["styleDigest"] = Json::string(snapshot_digest(bindings))
    }
    { result, selection: Some(selected), pick: Some(pick), }
  } else {
    { result, selection: None, pick: None, }
  }
}

///|
fn locate(
  book : @core.Catalog,
  file : String,
  args : ArrayView[String],
  view : Preview?,
  details? : ReplyFile,
) -> Unit raise {
  if args is ["--check-set", path] {
    let ids = resolve_set(book, path, read(path), file, read(file))
    let report : Json = {
      "checked": path,
      "total": ids.length(),
      "geometry": false,
    }
    reply(report, details)
    return
  }
  let q : @core.Params = Map([])
  let options : Map[String, String] = Map([])
  let names : Array[String] = []
  let mut i = 0
  if args.length() > 0 && !args[0].has_prefix("--") {
    q["text"] = Json::string(args[0])
    i = 1
  }
  while i < args.length() {
    let flag = args[i]
    guard i + 1 < args.length() && !options.contains(flag) else {
      raise @core.Invalid("missing value or duplicate option " + flag)
    }
    let value = args[i + 1]
    if flag != "--in" {
      options[flag] = value
    }
    match flag {
      "--zone" | "--labels" | "--save" | "--save-set" | "--params" | "--out" =>
        ()
      "--in" => names.push(value)
      "--under"
      | "--children"
      | "--batch"
      | "--id"
      | "--material"
      | "--style" => q[flag[2:].to_owned()] = Json::string(value)
      "--near" => {
        guard i + 3 < args.length() else {
          raise @core.Invalid("--near requires X Z RADIUS")
        }
        q["near"] = Json::array([
          @json.parse(value),
          @json.parse(args[i + 2]),
          @json.parse(args[i + 3]),
        ])
        i += 2
      }
      "--limit" | "--offset" => q[flag[2:].to_owned()] = @json.parse(value)
      _ => raise @core.Invalid("unknown option " + flag)
    }
    i += 2
  }
  if !names.is_empty() {
    q["in"] = Json::array(names.map(Json::string))
  }
  let edit = options.get("--params")
  let output = options.get("--out")
  let closeup = view is Some(request) && request.closeup
  if edit is Some(_) || output is Some(_) {
    guard output is Some(path) &&
      (
        (edit is Some(_) && path.has_suffix(".json")) ||
        (closeup && edit is None)
      ) &&
      !options.contains("--save") &&
      !options.contains("--save-set") &&
      !options.contains("--zone") &&
      !options.contains("--offset") &&
      !options.contains("--style") &&
      details is None &&
      !q.is_empty() &&
      !(q.length() == 1 && q.contains("limit")) else {
      raise @core.Invalid(
        "普通配方用 locate FILE 部位名或 --id ID --params JSON|@文件 --out 新稿.json。分区或外观绑定用 --save 和 try-edit",
      )
    }
    ensure_new(path)
    check_destination(path)
  }
  let members = options.contains("--save-set")
  if members &&
    (
      options.contains("--save") ||
      q.contains("offset") ||
      q.is_empty() ||
      (q.length() == 1 && q.contains("limit"))
    ) {
    raise @core.Invalid(
      "--save-set needs a recipe filter without --save or --offset",
    )
  }
  let dest = options.get(if members { "--save-set" } else { "--save" })
  if dest is Some(path) {
    ensure_new(path)
    check_destination(path)
  }
  let found = locate_request(
    book,
    file,
    options.get("--zone"),
    options.get("--labels"),
    Json::object(q),
    dest is Some(_) || output is Some(_),
    members~,
  )
  if output is Some(copy) {
    guard found.result is Object(r) && r.get("zone") is Some(Null) else {
      raise @core.Invalid("分区世界请用 --save 和 try-edit")
    }
    if found.selection is Some(original) &&
      r.get("hits") is Some(Array([Object(hit)])) &&
      hit.get("id") is Some(String(id)) {
      let context = r.get_or_default("context", Json::empty_object())
      let view = if view is Some(req) && req.closeup {
        Some({ ..req, target: Some((id, context)), })
      } else {
        view
      }
      if edit is Some(value) {
        reply(
          edit_one(book, original, hit, read_params(value), copy, view),
          details,
        )
        return
      }
      let report = export_scene(
        "build",
        file,
        copy,
        original.expanded,
        false,
        view,
        original.scene,
      )
      preview_summary(r, report, copy)
      r["geometry"] = true
      r["hint"] = Json::string(
        "改件时加 --compare " +
        copy +
        " 沿用这个局部机位。去掉 --local 和 --out 可查完整参数。",
      )
      // Keep expanded curves and long profiles out of a visual check.
      // Leave ordinary locate and saved patch templates untouched.
      reply(compact_reply(found.result), details)
      return
    } else {
      r["saved"] = Json::null()
      if !r.contains("hint") {
        r["hint"] = match r.get("status") {
          Some(String("external")) =>
            "外部模型请改原始资产，未写文件。"
          Some(String("stale")) =>
            "标签已过期，未写文件。请用 --id 指定目标。"
          Some(String("none")) =>
            "没有命中，未写文件。试物件名、零件名或 --id。"
          _ =>
            "没有唯一命中，未写文件。加 --in 缩小范围或改用 --id。"
        }
      }
    }
  }
  if dest is Some(path) &&
    (members || found.selection is Some(_)) &&
    found.pick is Some(pick) &&
    found.result is Object(r) {
    save_new(path, if members { compact_set(pick) } else { pick })
    r[if members { "savedSet" } else { "saved" }] = Json::string(path)
  }
  if found.result is Object(r) && q.get("style") is Some(path) {
    r["style"] = path
  }
  if dest is None &&
    details is None &&
    found.result is Object(r) &&
    r.get("zone") is Some(Null) &&
    !r.contains("hint") {
    match r.get("status") {
      Some(String("unique")) if q.contains("id") =>
        r["hint"] = "看这件和周围可加 --local --out 新目录。"
      Some(String("multiple")) =>
        r["hint"] = "加 --in 区域或父件名 缩小范围，或用 --id 精确查看。edited 为 true 表示已有单件修改。"
      Some(String("none")) if !q.contains("id") =>
        r["hint"] = "试物件名或部位名。颜色描述可能没写进名称，guide --short 配方 可查看首条 edits。"
      _ => ()
    }
  }
  // Keep the saved hit stable. Only sparse overrides belong in edits, and
  // an abbreviated numeric array from --brief is not a usable parameter.
  if !members &&
    details is None &&
    found.result is Object(r) &&
    !r.contains("editHint") &&
    r.get("zone") is Some(Null) &&
    r.get("status") == Some("unique") &&
    r.get("hits") is Some(Array([Object(hit)])) {
    r["edits"] = [
      { "id": hit["id"], "asset": hit["asset"], "params": hit["edit"] },
    ]
    // Offer only the colour labels that may be confused with each other.
    // Generator-specific semantics stay in its own field descriptions.
    if hit.get("source") is Some(String(id)) &&
      book.get(id) is Some(entry) &&
      hit.get("params") is Some(Object(params)) {
      let colors : @core.Params = Map([])
      for key, field in entry.fields {
        if field.kind is RGB && params.contains(key) {
          colors[key] = Json::string(field.help)
        }
      }
      if colors.length() > 1 {
        r["colorHelp"] = Json::object(colors)
      }
    }
    r["editHint"] = "加 --params JSON --out 新稿.json，只填变化字段。独立部件也能改形和位置。手动改可合并 edits。"
    if hit.get("source") == Some("forge/block@1") &&
      hit.get("parent") is Some(Null) &&
      hit.get("edit") is Some(Object(edit)) &&
      edit.keys().all(k => k == "color") &&
      !hit.contains("placement") {
      r["editHint"] = "只改这一件可加 --params JSON或@文件 --out 新稿.json。填 bevel 可把这个白盒换成同尺寸圆角体，半径小于最短边一半。"
    }
  }
  reply(found.result, details)
}

///|
/// Re-run the same query. Compare complete recipe inputs, layout and all
/// matches, including those omitted from the page shown by locate.
fn resolve_set(
  book : @core.Catalog,
  path : String,
  saved : Json,
  file : String,
  source : Json,
  expected_zone? : String,
) -> Array[String] raise {
  guard saved is Object(m) &&
    m.get("file") == Some(Json::string(file)) &&
    (m.get("format") == Some(1) || m.get("format") == Some(2)) &&
    m.get("query") is Some(query) &&
    m.get("ids") is Some(Array(ids)) else {
    raise @core.Invalid(
      path + ": stale or different recipe, run locate --save-set again",
    )
  }
  let labels = if m.get("labels") is Some(Array([String(s)])) {
    Some(s)
  } else {
    None
  }
  let zone = if m.get("zone") is Some(String(key)) { Some(key) } else { None }
  if expected_zone is Some(_) && expected_zone != zone {
    raise @core.Invalid(path + ": set belongs to another zone")
  }
  let current = locate_request(
    book,
    file,
    zone,
    labels,
    query,
    false,
    members=true,
  )
  guard current.pick is Some(full) &&
    full is Object(snapshot) &&
    snapshot.get("source") == Some(source) &&
    (if m["format"] == 2 { compact_set(full) } else { full }) == saved else {
    raise @core.Invalid(path + ": stale set, run locate --save-set again")
  }
  let targets = []
  for value in ids {
    guard value is String(id) else { raise @core.Invalid("invalid set member") }
    targets.push(id)
  }
  targets
}
