///|
fn style_card(key : String) -> Json raise {
  if key.strip_prefix("@") is Some(file) {
    return read(file.to_owned())
  }
  if key.has_suffix(".json") {
    return read(key)
  }
  let path = "styles/" + key + ".json"
  if key.contains_any(chars="/:\\\u0000") ||
    (!indexed_file(path, "style") && portable("data", path) == "") {
    raise @core.Invalid(
      path +
      ": missing style card, copy NAME@VERSION.json into styles/ or supply a JSON file",
    )
  }
  let card = read(path)
  if @recipe.style_info(card)["id"] != Json::string(key) {
    raise @core.Invalid(path + ": style version mismatch")
  }
  card
}

///|
/// Ignore unrelated project stylesheets. A malformed candidate is a search
/// diagnostic only and cannot disable other catalog results.
fn style_index(issues : Array[String]) -> Array[@core.Params] raise {
  let rows = portable_rows("styles")
  if !@fs.path_exists("styles") ||
    @fs.kind("styles", follow_symlink=false) != @fs.Directory {
    return rows
  }
  let files = @fs.read_dir("styles").to_owned()
  files.sort()
  for file in files {
    guard file.contains("@") && file.has_suffix(".json") else { continue }
    let path = "styles/" + file
    try {
      if indexed_file(path, "style") &&
        read(path) is Object(card) &&
        card.get("format") == Some("forge-style@1") {
        let info = @recipe.style_info(Json::object(card))
        guard info.get("id") is Some(String(key)) && file == key + ".json" else {
          raise @core.Invalid(path + ": style version mismatch")
        }
        rows.push(info)
      }
    } catch {
      _ => issues.push(path)
    }
  }
  rows
}

///|
fn style_save(
  dir : String,
  output : @recipe.StyleResult,
  card : Json,
) -> Json raise {
  guard output.report is Object(m) &&
    card is Object(s) &&
    m.get("changed") is Some(Array(changed)) &&
    m.get("protectedEdits") is Some(Array(blocked)) &&
    m.get("moved") is Some(Array(moved)) else {
    raise @core.Invalid("invalid style report")
  }
  let report = m.copy()
  report["requires"] = s["requires"]
  report["info"] = s["info"]
  let result = dir + "/result.json"
  let style = dir + "/style.json"
  let path = dir + "/report.json"
  save_new(dir + "/input.json", output.input)
  save_new(result, output.recipe)
  save_new(style, output.style)
  save_new(path, Json::object(report))
  {
    "copy": result,
    "style": style,
    "report": path,
    "changed": changed.length(),
    "sampleChanged": Json::array(changed[:changed.length().min(3)].to_owned()),
    "protectedEdits": blocked.length(),
    "sampleProtected": Json::array(blocked[:blocked.length().min(3)].to_owned()),
    "moved": moved.length(),
    "next": ["pack", result, "NEW", style],
  }
}

///|
fn style_command(book : @core.Catalog, rest : ArrayView[String]) -> Unit raise {
  let rules = @project.style_rules()
  let response : Json = match rest {
    [] | ["--help"] =>
      {
        "start": "forge style --example > card.json && forge style examples/luggage.json card.json trial",
        "use": "forge style FILE_OR_WORLD CARD_OR_NAME@VERSION NEW [--base PACK_STYLE.json]",
        "look": "forge style --list | forge style NAME@VERSION | forge style --example NAME@VERSION",
        "inspect": "forge style --explain trial/report.json pair/r0c1/body",
        "export": "forge pack trial/result.json output trial/style.json",
        "world": "forge world-pack NEW/world.json output ZONE NEW/ZONE/style.json",
        "order": "世界、区、资产或材质槽、under 子树、id 单件。各层按字段后写优先。原 edits 和 base.paths 的材质优先，keep:true 保护整支。",
        "extend": "project/style.mbt → StyleRules.register，详见 docs/style.md",
      }
    ["--list"] => {
      let issues = []
      let rows = style_index(issues)
      { "cards": Json::array(rows.map(Json::object)), "issues": issues }
    }
    ["--example"] =>
      {
        "format": "forge-style@1",
        "id": "glaze@1",
        "purpose": "圆角与漆面",
        "example": "examples/luggage.json",
        "materials": { "glaze": { "roughness": 0.25 } },
        "layers": [
          { "source": "studio/case@1", "params": { "bevel": 0.016 } },
          { "slot": "lacquer", "material": "glaze" },
        ],
      }
    ["--example", name] => style_card(name)
    ["--explain", report, key] => {
      guard read(report) is Object(m) &&
        m.get("info") is Some(info) &&
        m.get("instances") is Some(Object(items)) &&
        items.get(key) is Some(Object(row)) else {
        raise @core.Invalid(report + ": unknown style target " + key)
      }
      let sources = match m.get("sources") {
        Some(Object(map)) => map
        _ => Map([])
      }
      let implementation = match row.get("source") {
        Some(String(source)) => sources.get_or_default(source, Json::null())
        _ => Json::null()
      }
      {
        "id": key,
        "info": info,
        "instance": Json::object(row),
        "implementation": implementation,
      }
    }
    [name] => {
      let card = style_card(name)
      let data = rules.describe(card, book)
      if data is Object(m) && m.get("info") is Some(Object(info)) {
        let file = info.get_or_default("example", "FILE")
        m["next"] = ["style", file, name, "NEW"]
      }
      data
    }
    [file, name, dir, .. flags] => {
      ensure_new(dir)
      let base = match flags {
        [] => Json::empty_object()
        ["--base", path] => read(path)
        _ => raise @core.Invalid("style FILE CARD NEW [--base PACK_STYLE.json]")
      }
      let card = style_card(name)
      let description = rules.describe(card, book)
      let source = read(file)
      if source is Object(m) && m.contains("zones") {
        let result = rules.apply_world(
          card,
          source,
          book,
          path => load_recipe(folder(file) + path),
          base~,
        )
        @fs.create_dir(dir)
        let zones : @core.Params = Map([])
        for id, part in result.zones {
          let output = dir + "/" + id
          @fs.create_dir(output)
          zones[id] = style_save(output, part, description)
        }
        let world = dir + "/world.json"
        let report = dir + "/report.json"
        save_new(world, result.world)
        if result.world is Object(w) && w.get("zones") is Some(Array(rows)) {
          let prior = w.copy()
          let old = []
          for row in rows {
            guard row is Object(z) && z.get("id") is Some(String(id)) else {
              raise @core.Invalid("expected zone id")
            }
            let original = z.copy()
            original["recipe"] = Json::string(id + "/input.json")
            old.push(Json::object(original))
          }
          prior["zones"] = Json::array(old)
          save_new(dir + "/input.json", Json::object(prior))
        }
        save_new(report, {
          "zones": Json::object(zones),
          "definition": description,
        })
        save_new(dir + "/card.json", card)
        save_new(dir + "/base.json", base)
        {
          "world": world,
          "zones": zones.length(),
          "report": report,
          "next": ["world-pack", world, "NEW", "ZONE", dir + "/ZONE/style.json"],
        }
      } else {
        let input = expand_recipe(source)
        let result = rules.apply(card, input, book, base~)
        @fs.create_dir(dir)
        save_new(dir + "/card.json", card)
        save_new(dir + "/base.json", base)
        style_save(dir, result, description)
      }
    }
    _ =>
      raise @core.Invalid(
        "style FILE CARD NEW [--base PACK_STYLE.json] | style --help",
      )
  }
  println(response.stringify(escape_slash=false))
}
