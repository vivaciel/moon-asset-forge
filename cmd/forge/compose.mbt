///|
/// A scene search returns a profile path. Follow only an indexed project
/// recipe, exactly as the existing creator guide does.
fn read_piece(
  path : String,
  index : @recipe.Project,
  book : @core.Catalog,
  group : String?,
  picks : Array[String],
) -> Json raise {
  let input = read_recipe_piece(path)
  if group is Some(name) {
    index.group_piece(input, name, book, ids=picks)
  } else {
    input
  }
}

///|
fn read_recipe_piece(path : String) -> Json raise {
  let data = read(path)
  if data is Object(m) && m.get("format") == Some("forge-scene@1") {
    guard @recipe.creator_info(data).get("recipe") is Some(String(file)) &&
      scene_available(file) else {
      raise @core.Invalid(path + ": missing scene recipe")
    }
    return read(file)
  }
  data
}

///|
/// Keep --example and --draft composable. Only --out writes a file, and
/// it never overwrites the source or registers an unreviewed catalog entry.
fn show_recipe(
  book : @core.Catalog,
  args : ArrayView[String],
  view : Preview?,
) -> Unit raise {
  let usage = "show ID [--params JSON|@FILE] | show ID ... --draft | show RULE --with ID|@FILE [--asset NAME] [--size WIDTH DEPTH] | show @FILE [--asset NAME | --group NAME]. 可加 --into FILE [--at X Y Z 或 部件名.top] --out NEW.json [--preview]"
  let ids : Array[String] = []
  let mut rest = args
  while rest is [id, .. tail] && !id.has_prefix("--") {
    ids.push(id)
    rest = tail
  }
  guard ids is [first, ..] else { raise @core.Invalid(usage) }
  let flags : Map[String, String] = Map([])
  let mut size = None
  let picks : Array[String] = []
  let mut shift = None
  let mut attach = None
  while rest is [flag, ..] {
    if flag != "--id" && flags.contains(flag) {
      raise @core.Invalid("duplicate " + flag)
    }
    flags[flag] = ""
    match rest {
      ["--example" | "--draft", .. tail] => rest = tail
      [
        "--out"
        | "--into"
        | "--with"
        | "--asset"
        | "--params"
        | "--group"
        | "--id",
        key,
        .. tail,
      ] if key != "" && !key.has_prefix("--") => {
        if flag == "--id" {
          picks.push(key)
        }
        flags[flag] = key
        rest = tail
      }
      ["--size", w, d, .. tail] => {
        size = Some(
          (
            @core.number(@json.parse(w), "width", 0, 10000),
            @core.number(@json.parse(d), "depth", 0, 10000),
          ),
        )
        rest = tail
      }
      ["--at", target, .. tail] if target.contains(".") &&
        (tail is [] || (tail is [option, ..] && option.has_prefix("--"))) => {
        attach = Some(target)
        rest = tail
      }
      ["--at", x, y, z, .. tail] => {
        shift = Some(
          @core.vector(
            [@json.parse(x), @json.parse(y), @json.parse(z)],
            "--at",
            -100000,
            100000,
          ),
        )
        rest = tail
      }
      ["--group", ..] =>
        raise @core.Invalid(
          "--group 后填组名。整份 parts 草稿可以省去 --group。",
        )
      ["--asset", ..] =>
        raise @core.Invalid("--asset 后填要单取的定义名。")
      _ => raise @core.Invalid(usage)
    }
  }
  let patch = flags.get("--params")
  let group = flags.get("--group")
  let draft = flags.contains("--draft")
  let selected = flags.get("--asset")
  let with_asset = flags.get("--with")
  let into = flags.get("--into")
  let out = flags.get("--out")
  if (
      draft &&
      (
        with_asset is Some(_) ||
        flags.contains("--example") ||
        first.has_prefix("@")
      )
    ) ||
    (
      patch is Some(_) &&
      (draft || first.has_prefix("@") || with_asset is Some(_))
    ) ||
    (!draft && ids.length() != 1) ||
    (size is Some(_) && with_asset is None) ||
    ((shift is Some(_) || attach is Some(_)) && into is None) ||
    (
      !picks.is_empty() &&
      group is None &&
      (patch is None || picks.length() != 1)
    ) ||
    (
      group is Some(_) &&
      (
        selected is Some(_) ||
        !(first.has_prefix("@") || (with_asset is Some(k) && k.has_prefix("@")))
      )
    ) ||
    (selected is Some(_) && !first.has_prefix("@") && with_asset is None) ||
    (with_asset is Some(_) && first.has_prefix("@")) {
    raise @core.Invalid(usage)
  }
  if out is Some(file) {
    ensure_new(file)
    check_destination(file)
  }
  // Plain compiled samples still work without reading project catalogs.
  let index = if draft ||
    into is Some(_) ||
    with_asset is Some(_) ||
    first.contains(":") ||
    first.has_prefix("@") {
    discover()
  } else {
    @recipe.Project::new()
  }
  let target = match into {
    Some(file) => Some(recipe_input(read(file), book, project=index))
    None => None
  }
  let doc = if draft {
    index.draft_example(ids, book)
  } else if patch is Some(value) {
    let params = @recipe.shape_params(first, read_params(value))
    let name = flags.get("--id").unwrap_or("unit")
    let unit : Json = if first.contains(":") {
      { "id": name, "ref": first, "params": params }
    } else {
      { "id": name, "source": first, "params": params }
    }
    let example = index.piece_example(unit, book)
    if flags.get("--id") is Some(key) &&
      example is Object(m) &&
      m.get("scene") is Some(Array([Object(row)])) {
      row["id"] = Json::string(key)
      ignore(@recipe.build(index.expand(example), book))
    }
    example
  } else if with_asset is Some(key) {
    if key == "@" {
      raise @core.Invalid(usage)
    }
    let asset = if key.strip_prefix("@") is Some(file) {
      let input = read_piece(file.to_owned(), index, book, group, picks)
      guard input is Object(_) else {
        raise @core.Invalid(
          "--with @FILE expects a single JSON asset object or a recipe",
        )
      }
      input
    } else {
      Json::string(key)
    }
    index.example_with(first, asset, book, size?, selected?)
  } else if first.strip_prefix("@") is Some(file) {
    let input = read_piece(file.to_owned(), index, book, group, picks)
    let source = recipe_input(input, book, project=index)
    if selected is Some(_) || !(source is Object(m) && m.contains("scene")) {
      index.piece_example(source, book, selected?)
    } else {
      if group is None &&
        target is None &&
        !(input is Object(d) && d.contains("parts") && d.contains("repeat")) {
        ignore(@recipe.build(index.expand(source), book))
      }
      source
    }
  } else {
    asset_example(index, first, book)
  }
  let result = if target is Some(base) {
    index.append_scene(
      base,
      doc,
      book,
      offset=shift.unwrap_or(@core.vec(0, 0, 0)),
      attach?,
    )
  } else {
    doc
  }
  guard out is Some(file) else {
    println(result.stringify(escape_slash=false))
    return
  }
  let summary : @core.Params = {
    "saved": file,
    "next": ["build", file, "NEW"],
    "provide": { "NEW": "新目录。想直接看图可加 --preview" },
  }
  if draft {
    summary["next"] = ["build", file, "NEW", "--draft"]
  }
  if patch is Some(_) &&
    target is None &&
    doc is Object(piece) &&
    piece.get("scene") is Some(Array([Object(call)])) {
    summary["placements"] = [call["id"]]
    if first == "forge/sweep@1" && call.get("id") is Some(String(id)) {
      summary["hint"] = Json::string(
        "用 locate 配方 --children " +
        id +
        " 找端面和侧边，可分开调色。",
      )
    }
  }
  if target is Some(Object(base)) &&
    base.get("scene") is Some(Array(old)) &&
    result is Object(current) &&
    current.get("scene") is Some(Array(rows)) {
    let start = old.length()
    let end = (start + 3).min(rows.length())
    summary["added"] = Json::number((rows.length() - start).to_double())
    summary["placements"] = Json::array(
      rows[start:end].map(x => {
        if x is Object(r) {
          r["id"]
        } else {
          Json::null()
        }
      }),
    )
    summary["hint"] = "保留原场景。新增排布用目标种子和新 ID，可能重新采样。按需改位置，未检查相互遮挡。"
  }
  if first.has_prefix("@") &&
    target is None &&
    group is None &&
    doc is Object(source) &&
    source.get("scene") is Some(Array(calls)) &&
    calls.length() > 1 {
    summary["hint"] = "只改一处用 locate。要一起复用，给 show @文件 加 --group 名称。"
  }
  if group is Some(name) {
    summary["group"] = Json::string(name)
    summary["hint"] = if with_asset is Some(_) || target is Some(_) {
      "已用组合摆放。随机部件按新路径重新取种。"
    } else {
      "已整理为普通组合。用 --with @文件 复用，随机部件按新路径重新取种。"
    }
  }
  if result is Object(saved) && saved.contains("repeat") {
    summary["hint"] = "改 parts 会更新整组。只改其中一件，用 locate 找到它的 ID。"
  }
  finish_drawing(book, file, result, summary, view, draft)
  println(Json::object(summary).stringify(escape_slash=false))
}

///|
fn asset_example(
  index : @recipe.Project,
  id : String,
  book : @core.Catalog,
) -> Json raise {
  if !id.contains(":") {
    return @recipe.code_example(id, book)
  }
  guard index.show(id, book) is Object(m) && m.get("example") is Some(example) else {
    raise @core.Invalid("missing project example")
  }
  example
}
