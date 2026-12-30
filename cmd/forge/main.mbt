///|
fn execute(args : Array[String]) -> Unit raise {
  match args {
    [
      _,
      "try-edit"
      | "focus-apply"
      | "check-edit"
      | "locate"
      | "take"
      | "reuse",
      ..,
      "--brief",
      file,
    ] => {
      ensure_new(file)
      check_destination(file)
      ignore(args.pop())
      ignore(args.pop())
      // Reserve before the real action. Main outputs use exclusive creates,
      // so aliases (including symlinked parents) cannot claim this name.
      let handle = @fs.create(file, allow_existing=false)
      defer handle.close()
      errdefer (@fs.remove_file(file) catch { _ => () })
      dispatch(args, Some({ path: file, handle, }))
    }
    _ => dispatch(args, None)
  }
}

///|
fn dispatch(args : Array[String], details : ReplyFile?) -> Unit raise {
  let draft = match args {
    [
      _,
      "pack"
      | "world-pack"
      | "world"
      | "world-build"
      | "layout"
      | "build"
      | "check"
      | "overview",
      _,
      ..,
      "--draft",
    ] => true
    _ => false
  }
  if draft {
    ignore(args.pop())
  }
  let book = @project.catalog()
  match args {
    [_] | [_, "search"] | [_, "search", "--short"] =>
      println(guide_short(None).stringify(escape_slash=false))
    [_, "surface", .. rest] => surface_command(book, rest)
    [_, "style", .. rest] => style_command(book, rest)
    [_, "detail", .. rest] => detail_command(book, rest)
    [_, "mount"] | [_, "mount", "--help"] => mount_help()
    [_, "method"] | [_, "method", "--help"] => method_help()
    [_, "mount", "--example"] => mount_example(book)
    [_, "frames", file, id, .. args] => read_frames(book, file, id, args)
    [_, "atlas-trial", file, zone, id, patch, dir] =>
      atlas_trial(book, file, zone, id, patch, dir)
    [_, "accept", work, pack, dir, .. flags] =>
      accept_work(book, work, pack, dir, flags)
    [_, "rebuild", record, input, dir, "--follow-mount"] =>
      rebuild_record(book, record, input, dir, follow_mount=true)
    [_, "rebuild", record, input, dir, "--follow-ground"] =>
      rebuild_record(book, record, input, dir, follow_ground=true)
    [_, "rebuild", record, input, dir] =>
      rebuild_record(book, record, input, dir)
    [_, "method-save", file, key, .. flags] =>
      method_save(book, file, key, flags)
    [_, "method-use", key, dir, .. flags] => method_use(book, key, dir, flags)
    [_, "method", key, "--deps"] | [_, "method", key, "--inputs"] => {
      let field = if args[3] == "--deps" { "dependencies" } else { "inputs" }
      guard read_method(key).get(field) is Some(v) else {
        raise @core.Invalid("expected construction method")
      }
      println(v.stringify(escape_slash=false))
    }
    [_, "method", key, "--plan"] =>
      println(read_method(key)["plan"].stringify(escape_slash=false))
    [_, "method", key, "--batch", name] => {
      guard read_method(key)["plan"] is Object(doc) &&
        doc.get("scene") is Some(Array(rows)) else {
        raise @core.Invalid("missing scene")
      }
      for row in rows {
        if row is Object(m) && m.get("id") == Some(Json::string(name)) {
          println(row.stringify(escape_slash=false))
          return
        }
      }
      raise @core.Invalid(key + ": missing batch " + name)
    }
    [_, "method", key] => {
      let saved = read_method(key)
      guard saved["info"] is Object(m) else {
        raise @core.Invalid("missing method info")
      }
      show_method(m, book, saved)
    }
    [_, "guide", "--help"] | [_, "guide", "--short", "--help"] =>
      println(
        "guide --short [路径] 接手配方、场景、OBJ、pack.json 或输出目录。按 provide 替换 next 里的占位词。python3 开头的预览命令可直接运行，也可跳过。guide [FILE] 详查项目和输入。",
      )
    [_, "guide", "--short"] =>
      println(guide_short(None).stringify(escape_slash=false))
    [_, "guide", "--short", path] =>
      println(guide_short(Some(path)).stringify(escape_slash=false))
    [_, "guide"] => guide(book, None)
    [_, "guide", file] => guide(book, Some(file))
    [_, "trace", file, id] => {
      let report = discover(missing=[]).trace_plan(read(file), id, book)
      println(report.stringify(escape_slash=false))
    }
    [_, "slots", "--example"] => slots_example(book)
    [_, "slots", file, batch] => {
      let result = discover(missing=[]).materialize_slots(
        read(file),
        batch,
        book,
      )
      println(result.stringify(escape_slash=false))
    }
    [_, "slots", ..] =>
      raise @core.Invalid("slots --example | slots FILE BATCH")
    [_, "--help"] => {
      println(creation_hint())
      println(
        "forge search 关键词 [做法]　如 search 松树 林地、search 提高完成度。",
      )
      println(
        "forge search --in 工具|资产|画风|渲染 [关键词]　只查一类。",
      )
      println(
        "forge guide --short 路径　接手配方、OBJ 或包。forge help 查看完整用法。",
      )
    }
    [_, "help"] | [_, "locate", "--help"] => locate_help()
    [_, "search", "--in", name, .. rest]
    | [_, "search", "--short", "--in", name, .. rest] =>
      scoped_search(book, name, rest)
    [_, "search", "--short", text, .. flags] | [_, "search", text, .. flags] if !text.has_prefix(
        "--",
      ) => short_search(book, text, flags)
    [_, "search", "--help"] | [_, "search", "--short", "--help"] =>
      println(
        "search 关键词 [做法]，也可搜 太平、太碎、出图。限定一类用 search --in 工具|资产|画风|渲染 [关键词]。用 --with ID|@FILE 指定排布对象。--offset N 翻页。旧版完整目录用 search --full 关键词。",
      )
    [_, "show", "--help"] =>
      println(
        "show ID --brief 查看说明。show ID [ID ...] --draft 生成已有占位和换件表的配方。show ID --example 取配方。对排布规则追加 --with 资产ID|@单件定义.json，可选 --size 宽 深（砌墙用宽 高）。",
      )
    [_, "layout" | "build" as op, "--help"] => {
      let result = if op == "layout" {
        "layout.json（含位置、旋转、缩放、种子）"
      } else {
        "layout.json 和 scene.obj。--draft 保留占位，next 是可选预览命令"
      }
      println(
        op +
        " FILE DIR 写入 " +
        result +
        "。每稿用新目录，省略 DIR 时会覆盖 out/ 下同名输出。",
      )
    }
    [_, "search", "--full", text] if !text.has_prefix("--") =>
      search(book, text, 0)
    [_, "search", "--full", text, "--offset", n] if !text.has_prefix("--") =>
      search(book, text, shelf_offset(n))
    [_, "search", ..] =>
      raise @core.Invalid(
        "search [--in 工具|资产|画风|渲染] TEXT [ACTION] [--with ID|@FILE] [--offset N] | search --full TEXT [--offset N]",
      )
    [_, "shelf"] => shelf(book, "", 0)
    [_, "shelf", query] => shelf(book, query, 0)
    [_, "shelf", "--offset", n] => shelf(book, "", shelf_offset(n))
    [_, "shelf", query, "--offset", n] => shelf(book, query, shelf_offset(n))
    [_, "keep", input, key, .. flags] => keep_item(book, input, key, flags)
    [_, "adopt", key, file, dir, "--rule", id, .. flags] => {
      ensure_new(dir)
      let style = match flags {
        [] => Json::empty_object()
        ["--style", path] => read(path)
        _ =>
          raise @core.Invalid(
            "adopt NAME@VERSION FILE NEW --rule ID [--style FILE]",
          )
      }
      let kept = @recipe.Kept::open(shelf_record(key), book)
      let batch = kept.adopt(discover(missing=[]), read(file), id, book, style~)
      write_reuse(batch, key, dir, true)
    }
    [_, "place" | "borrow" as op, key, file, dir, .. flags] =>
      use_item(book, op, key, file, dir, flags)
    [_, "take", pick, dest, "--look"] =>
      take_edit(book, pick, dest, Json::null(), look=true, details?)
    [_, "take", pick, dest] =>
      take_edit(book, pick, dest, Json::null(), details?)
    [_, "take", pick, dest, "--work", work] =>
      take_edit(book, pick, dest, Json::string(work), details?)
    [_, "reuse", path, dir, .. flags] =>
      reuse_edit(book, path, dir, flags, details?)
    [_, "try-edit", pick, patch, work] =>
      try_edit(book, pick, patch, work, details?)
    [_, "check-edit", work, pack] =>
      check_edit(book, work, pack, None, None, details?)
    [_, "check-edit", work, pack, style] =>
      check_edit(book, work, pack, Some(style), None, details?)
    [_, "check-edit", work, pack, "--copy", copy] =>
      check_edit(book, work, pack, None, Some(copy), details?)
    [_, "check-edit", work, pack, style, "--copy", copy] =>
      check_edit(book, work, pack, Some(style), Some(copy), details?)
    [_, "locate", file, .. flags] => locate(book, file, flags, details?)
    [_, "show", .. ids, "--draft"] => {
      let doc = discover().draft_example(ids.to_owned(), book)
      println(doc.stringify(escape_slash=false))
    }
    [_, "refine", "--help"] | [_, "refine", "--example"] =>
      raise @core.Invalid(
        "refine 是配方里的换件表。用 show ID [ID ...] --draft 生成配方，保存为 FILE 后看 guide --short FILE。",
      )
    [_, "show", rule, "--example", "--with", key, .. flags] => {
      if key == "" || key == "@" || key.has_prefix("--") {
        raise @core.Invalid(
          "--with 需要精确资产 ID 或 @单件定义.json",
        )
      }
      let asset = if key.strip_prefix("@") is Some(file) {
        let data = read(file.to_owned())
        guard data is Object(_) else {
          raise @core.Invalid("--with @FILE expects a single JSON asset object")
        }
        data
      } else {
        Json::string(key)
      }
      let size = match flags {
        [] => None
        ["--size", w, d] =>
          Some(
            (
              @core.number(@json.parse(w), "width", 0, 10000),
              @core.number(@json.parse(d), "depth", 0, 10000),
            ),
          )
        _ =>
          raise @core.Invalid(
            "show RULE --example --with ID|@FILE [--size WIDTH DEPTH]",
          )
      }
      let doc = discover().example_with(rule, asset, book, size?)
      println(doc.stringify(escape_slash=false))
    }
    [_, "show", _, "--example", _, ..] =>
      raise @core.Invalid(
        "show RULE --example --with ID|@FILE [--size WIDTH DEPTH]",
      )
    [_, "show", id, "--example"] => {
      let doc = if id.contains(":") {
        guard discover().show(id, book) is Object(m) &&
          m.get("example") is Some(doc) else {
          raise @core.Invalid("missing project example")
        }
        doc
      } else {
        @recipe.code_example(id, book)
      }
      println(doc.stringify(escape_slash=false))
    }
    [_, "reapply", old, fresh, copy] => reapply(book, old, fresh, copy)
    [_, "focus", file, id, work] => prepare_focus(book, file, None, id, work)
    [_, "world-focus", file, key, id, work] =>
      prepare_focus(book, file, Some(key), id, work)
    [_, "focus-scope", work] => scope_report(book, work, true, false)
    [_, "focus-scope", work, "--layout"] =>
      scope_report(book, work, false, false)
    [_, "focus-scope", work, "--all"] => scope_report(book, work, true, true)
    [_, "focus-scope", work, "--layout", "--all"]
    | [_, "focus-scope", work, "--all", "--layout"] =>
      scope_report(book, work, false, true)
    [_, "focus-retry", work, dir] => retry_focus(book, work, dir)
    [_, "focus-preview", work] => preview_focus(book, work, None)
    [_, "focus-preview", work, key] => preview_focus(book, work, Some(key))
    [_, "focus-options", work, plan, dir] =>
      focus_options(book, work, plan, dir, true)
    [_, "focus-options", work, plan, dir, "--layout"] =>
      focus_options(book, work, plan, dir, false)
    [_, "focus-review", work, dir] => apply_focus(book, work, None, review=dir)
    [_, "focus-review", work, dir, "--layout"] =>
      apply_focus(book, work, None, review=dir, geometry=false)
    [_, "focus-apply", work] => apply_focus(book, work, None, details?)
    [_, "focus-apply", work, copy] =>
      apply_focus(book, work, Some(copy), details?)
    [_, "overview", file] => {
      let data = read(file)
      let report = if is_plan(data) {
        plan_report(book, file, data, draft)
      } else if data is Object(m) && m.contains("zones") {
        @recipe.World::new(data).overview()
      } else {
        @recipe.build(expand_recipe(data), book, draft~).overview()
      }
      println(report.stringify(escape_slash=false))
    }
    [_, "overview", file, id] => {
      let zone = @recipe.World::new(read(file)).zone(id)
      let report = zone.build(zone_data(file, zone), book, draft~).overview()
      println(report.stringify(escape_slash=false))
    }
    [_, "pack", file, dir, ..] if args.length() <= 5 => {
      let style = if args.length() == 5 { Some(args[4]) } else { None }
      export_pack(@recipe.build(load_recipe(file), book, draft~), dir, style)
    }
    [_, "world-pack", file, dir, key, ..] if args.length() <= 6 => {
      let zone = @recipe.World::new(read(file)).zone(key)
      let style = if args.length() == 6 { Some(args[5]) } else { None }
      export_pack(
        zone.build(zone_data(file, zone), book, draft~),
        dir,
        style,
        zone~,
      )
    }
    [_, "world-impact", file, key, field, value, .. flags] =>
      world_impact(book, file, key, field, value, flags)
    [_, "world-diff", before, after] => {
      let report = discover(missing=[]).diff_plans(
        read(before),
        read(after),
        book,
      )
      println(report.stringify(escape_slash=false))
    }
    [_, "world-preserve", .. args] => world_preserve(book, args)
    [_, "world-audit", before, after, .. flags] =>
      world_audit(book, before, after, flags)
    [_, "land", "--example"] =>
      println(land_example().stringify(escape_slash=false))
    [_, "land", file, "--expand"] =>
      println(
        discover(missing=[])
        .expand_land(read(file), book)
        .stringify(escape_slash=false),
      )
    [_, "land", file, "--preflight"] =>
      println(
        discover(missing=[])
        .preflight(read(file), book)
        .stringify(escape_slash=false),
      )
    [_, "land", file, "--space", query] => {
      let request = if query.strip_prefix("@") is Some(path) {
        read(path.to_owned())
      } else {
        @json.parse(query, reject_duplicate_keys=true)
      }
      let report = discover(missing=[]).query_space(read(file), request, book)
      println(report.stringify(escape_slash=false))
    }
    [_, "land", file, "--candidates"] => {
      let report = discover(missing=[]).land_candidates(read(file), book)
      println(report.stringify(escape_slash=false))
    }
    [_, "land", file, .. flags] if !flags.is_empty() => {
      let report = discover(missing=[]).query_land(
        read(file),
        land_flags(flags),
        book,
      )
      println(report.stringify(escape_slash=false))
    }
    [_, "land", ..] =>
      raise @core.Invalid(
        "land --example | land FILE --preflight | land FILE --status blocked | land FILE --space @FILE | land FILE --expand | land FILE --candidates | land FILE --id BATCH/KEY | land FILE --near X Z R | land FILE --point X Z | world-plan FILE NEW",
      )
    [_, "world-plan", "--example"] =>
      println(world_plan_example().stringify(escape_slash=false))
    [_, "world-plan", "--grid-example"] =>
      println(world_plan_example(grid=true).stringify(escape_slash=false))
    [_, "world-plan", file, dir, "--snapshot"] => {
      ensure_new(dir)
      let (input, result, routes) = discover(missing=[]).plan_snapshot(
        read(file),
        book,
      )
      let report = write_plan(result, input, dir)
      guard result.index is Some(index) else {
        raise @core.Invalid("missing world plan index")
      }
      save_new(dir + "/routes.json", Json::array(routes))
      let path = dir + "/topology.json"
      save_new(path, index)
      if report is Object(m) {
        m["topology"] = Json::string(path)
      }
      println(report.stringify(escape_slash=false))
    }
    [_, "world-plan", file, dir] => world_plan(book, file, dir)
    [_, "world", file, dir, "--zones", subset] =>
      world_export(book, file, dir, None, false, draft, subset~)
    [_, "world", file, dir] => world_export(book, file, dir, None, false, draft)
    [_, "world", file, dir, key] =>
      world_export(book, file, dir, Some(key), false, draft)
    [_, "world-build", file, dir, key] =>
      world_export(book, file, dir, Some(key), true, draft)
    [_, "world-find", file, key, q] | [_, "world-find", file, key, "--id", q] =>
      world_find(book, file, key, q, args.length() == 6)
    [_, "yard", width] =>
      println(
        @project.yard_recipe(
          book,
          @core.number(@json.parse(width), "yard.width", 5.76, 12),
        ).stringify(indent=2, escape_slash=false),
      )
    [_, "list", ..] => {
      let mut any = false
      let q = if args.length() > 2 { args[2] } else { "" }
      if args.length() > 4 {
        raise @core.Invalid("list [query] [recipe]")
      }
      if args.length() == 4 {
        let data = load_recipe(args[3])
        let scene = @recipe.build(data, book)
        let assets = scene.asset_table()
        for group in [true, false] {
          for a in assets {
            guard a is Object(m) else { continue }
            if (m.get("source") is Some(String("recipe/group@1"))) != group {
              continue
            }
            let line = a.stringify(escape_slash=false)
            if line.contains(q) {
              any = true
              println(line)
            }
          }
        }
      }
      if args.length() < 4 {
        for item in discover().search(q, book) {
          any = true
          println(item.stringify(escape_slash=false))
        }
      }
      for _, e in book {
        let info = e.describe().stringify(escape_slash=false)
        if info.to_lower().contains(q.to_lower()) {
          any = true
          println(info)
        }
      }
      if !any && q != "" {
        // Keep stdout as JSON lines. The hint is optional on hosts without /dev/stderr.
        @fs.write_file(
          "/dev/stderr",
          @utf8.encode(
            "试用 forge search 关键词 查构造方法、技术和收录版本。\n",
          ),
          append=true,
          create_mode=OpenExisting,
        ) catch {
          _ => ()
        }
      }
    }
    [_, "show", id] | [_, "show", id, "--brief"] => {
      let detail = if id.contains(":") {
        discover().show(id, book)
      } else {
        @core.lookup(book, id, "show").describe(full=true)
      }
      if args.length() == 4 && detail is Object(item) {
        for key in ["assets", "definition", "generator", "rules"] {
          item.remove(key)
        }
        println(detail.stringify(escape_slash=false))
      } else {
        println(detail.stringify(indent=2, escape_slash=false))
      }
    }
    [_, "find", file, query] | [_, "find", file, "--id", query] => {
      let raw = read(file)
      let scene = @recipe.build(expand_recipe(raw), book)
      let found = find_hits(scene, query, args.length() == 5, raw, book)
      if found.is_empty() {
        raise @core.Invalid("no instance matches " + query)
      }
      for hit in found {
        println(hit.stringify(escape_slash=false))
      }
    }
    [_, "collect", file, scope, ..] => {
      let dest = match args {
        [_, "collect", _, _, .., "--out", path] => {
          ensure_new(path)
          ignore(args.pop())
          ignore(args.pop())
          Some(path)
        }
        _ => None
      }
      let library = discover().collect(
        read(file),
        scope,
        args[4:].to_owned(),
        book,
      )
      if dest is Some(file) &&
        library is Object(m) &&
        m.get("assets") is Some(Array(assets)) {
        save_new(file, library)
        let summary : Json = {
          "saved": file,
          "namespace": scope,
          "roots": args[4:].to_owned(),
          "assets": assets.length(),
        }
        println(summary.stringify(escape_slash=false))
      } else {
        println(library.stringify(indent=2, escape_slash=false))
      }
    }
    [_, "freeze", file] => {
      let expanded = load_recipe(file)
      ignore(@recipe.build(expanded, book))
      println(expanded.stringify(indent=2, escape_slash=false))
    }
    [_, "check" | "layout" | "build" as op, file, ..] => {
      if args.length() > 4 || (op == "check" && args.length() > 3) {
        raise @core.Invalid("too many arguments")
      }
      let dir = if args.length() == 4 { args[3] } else { "out" }
      let raw = read(file)
      if is_plan(raw) {
        if op != "check" {
          raise @core.Invalid(
            "use world-plan " + file + " NEW before exporting a plan",
          )
        }
        println(
          plan_report(book, file, raw, draft).stringify(escape_slash=false),
        )
        return
      }
      if raw is Object(m) && m.contains("zones") {
        ignore(@recipe.World::new(raw))
        raise @core.Invalid(
          "use overview " +
          file +
          " for the manifest, world " +
          file +
          " DIR to check all zone layouts",
        )
      }
      let data = expand_recipe(raw)
      let scene = @recipe.build(data, book, draft~)
      let report : @core.Params = {
        "instances": scene.count(),
        "warnings": scene.warnings,
      }
      if op != "check" && !@fs.path_exists(dir) {
        @fs.create_dir(dir)
      }
      if op != "layout" {
        let mesh = scene.mesh()
        report["bounds"] = @recipe.bounds(mesh)
        report["vertices"] = Json::number(mesh.vertices.length().to_double())
        report["triangles"] = Json::number(mesh.faces.length().to_double())
        if op == "build" {
          let path = dir + "/scene.obj"
          @fs.write_string_to_file(path, @recipe.export_obj(mesh))
          report["obj"] = Json::string(path)
          obj_preview(report, path)
          report["hint"] = "预览可选。加 --compare 另一稿.obj 同机位对照，或用 search --in 渲染 试光。"
          if draft {
            if data is Object(m) && m.get("refine") is Some(Array([_, ..])) {
              report["refine"] = ["build", file, "NEW"]
              report["hint"] = "可先试光看轮廓。要换实物用 refine，NEW 换新目录。"
            } else {
              report["hint"] = "没有换件表，去掉 --draft 不会自动补细节。可先试光，或搜 提高完成度。"
            }
          }
        }
      }
      if op != "check" {
        let path = dir + "/layout.json"
        @fs.write_string_to_file(
          path,
          scene.layout().stringify(escape_slash=false),
        )
        report["layout"] = Json::string(path)
      }
      println(Json::object(report).stringify(escape_slash=false))
    }
    _ =>
      raise @core.Invalid(
        "forge help | locate FILE [TEXT] [--zone KEY] [--in NAME] | focus FILE ID WORK | world-focus WORLD ZONE ID WORK | focus-scope WORK [--layout] [--all] | focus-retry WORK NEW | focus-preview WORK [KEY] | focus-options WORK PLAN DIR [--layout] | focus-review WORK DIR [--layout] | focus-apply WORK [COPY.json] | reapply OLD NEW COPY.json | overview FILE [ZONE] | pack FILE DIR [STYLE] | world-impact WORLD ID FIELD JSON [--layout] [--all] | world-pack FILE DIR ZONE [STYLE] | world FILE DIR [ZONE | --zones LIST.json] | world-build FILE DIR ZONE | world-find FILE ZONE (QUERY | --id ID) | yard WIDTH | list [query] [recipe] | show ID [--brief] | find FILE (QUERY | --id ID) | collect FILE NAMESPACE ASSET [ASSET ...] | freeze FILE | check FILE | (layout|build) FILE [DIR]. Append --draft for overview, check, layout, build, pack, world, world-build or world-pack.",
      )
  }
}

///|
#cfg(target="js")
fn cli_args(raw : Array[String]) -> Array[String] {
  // Node 提供 [node, script, ...]，保留 script 作为命令名。
  match raw {
    [_, .. args] => args.to_owned()
    [] => []
  }
}

///|
#cfg(not(target="js"))
fn cli_args(raw : Array[String]) -> Array[String] {
  raw
}

///|
#cfg(target="js")
test "Node keeps the script as the single prefix before the forge command" {
  assert_eq(cli_args(["node", "forge.js", "list", "双砖"]), [
    "forge.js", "list", "双砖",
  ])
  assert_eq(cli_args([]), [])
}

///|
fn main {
  execute(cli_args(@env.args())) catch {
    @core.Invalid(msg) => {
      println("error: " + msg)
      @env.exit(1)
    }
    err => {
      println("error: " + err.to_string())
      @env.exit(1)
    }
  }
}
