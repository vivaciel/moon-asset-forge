///|
/// A scene search returns a profile path. Follow only an indexed project
/// recipe, exactly as the existing creator guide does.
fn read_piece(path : String) -> Json raise {
  let data = read(path)
  if data is Object(m) && m.get("format") == Some("forge-scene@1") {
    guard @recipe.creator_info(data).get("recipe") is Some(String(file)) &&
      indexed_file(file, "scene") else {
      raise @core.Invalid(path + ": missing scene recipe")
    }
    return read(file)
  }
  data
}

///|
/// Keep --example and --draft composable. Only --out writes a file, and
/// it never overwrites the source or registers an unreviewed catalog entry.
fn show_recipe(book : @core.Catalog, args : ArrayView[String]) -> Unit raise {
  let usage = "show ID [--params JSON|@FILE] | show ID ... --draft | show RULE --with ID|@FILE [--asset NAME] [--size WIDTH DEPTH] | show @FILE [--asset NAME]. 可加 --into FILE [--at X Y Z] --out NEW.json"
  let ids : Array[String] = []
  let mut rest = args
  while rest is [id, .. tail] && !id.has_prefix("--") {
    ids.push(id)
    rest = tail
  }
  guard ids is [first, ..] else { raise @core.Invalid(usage) }
  let flags : Map[String, String] = Map([])
  let mut size = None
  let mut shift = None
  while rest is [flag, ..] {
    if flags.contains(flag) {
      raise @core.Invalid("duplicate " + flag)
    }
    flags[flag] = ""
    match rest {
      ["--example" | "--draft", .. tail] => rest = tail
      ["--out" | "--into" | "--with" | "--asset" | "--params", key, .. tail] if key !=
        "" &&
        !key.has_prefix("--") => {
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
      _ => raise @core.Invalid(usage)
    }
  }
  let patch = flags.get("--params")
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
    (shift is Some(_) && into is None) ||
    (selected is Some(_) && !first.has_prefix("@") && with_asset is None) ||
    (with_asset is Some(_) && first.has_prefix("@")) {
    raise @core.Invalid(usage)
  }
  if out is Some(file) {
    ensure_new(file)
    check_destination(file)
  }
  let target = match into {
    Some(file) => Some(read(file))
    None => None
  }
  // Plain compiled samples still work without reading project catalogs.
  let index = if draft ||
    target is Some(_) ||
    with_asset is Some(_) ||
    first.contains(":") ||
    first.has_prefix("@") {
    discover()
  } else {
    @recipe.Project::new()
  }
  let doc = if draft {
    index.draft_example(ids, book)
  } else if patch is Some(value) {
    let params = @recipe.shape_params(first, read_params(value))
    let unit : Json = if first.contains(":") {
      { "id": "unit", "ref": first, "params": params }
    } else {
      { "id": "unit", "source": first, "params": params }
    }
    index.piece_example(unit, book)
  } else if with_asset is Some(key) {
    if key == "@" {
      raise @core.Invalid(usage)
    }
    let asset = if key.strip_prefix("@") is Some(file) {
      let input = read_piece(file.to_owned())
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
    let source = read_piece(file.to_owned())
    if selected is Some(_) || !(source is Object(m) && m.contains("scene")) {
      index.piece_example(source, book, selected?)
    } else {
      if target is None {
        ignore(@recipe.build(index.expand(source), book))
      }
      source
    }
  } else if first.contains(":") {
    guard index.show(first, book) is Object(m) &&
      m.get("example") is Some(example) else {
      raise @core.Invalid("missing project example")
    }
    example
  } else {
    @recipe.code_example(first, book)
  }
  let result = if target is Some(base) {
    index.append_scene(
      base,
      doc,
      book,
      offset=shift.unwrap_or(@core.vec(0, 0, 0)),
    )
  } else {
    doc
  }
  guard out is Some(file) else {
    println(result.stringify(escape_slash=false))
    return
  }
  save_new(file, result)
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
  println(Json::object(summary).stringify(escape_slash=false))
}
