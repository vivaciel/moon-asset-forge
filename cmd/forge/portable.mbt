///|
/// Only the single-file Node distribution supplies this host. Normal
/// MoonBit builds, including unbundled JS, never contact the network.
#cfg(target="js")
extern "js" fn portable(op : String, value : String) -> String =
  #| (op, value) => typeof __mafHost === 'undefined' ? '' : __mafHost.request(op, value)

///|
#cfg(not(target="js"))
fn portable(_op : String, _value : String) -> String {
  ""
}

///|
#cfg(target="js")
extern "js" fn prepare(
  args : String,
  inventory : () -> String,
  proceed : () -> Unit,
) -> Unit =
  #| (args, local, resume) => typeof __mafHost === 'undefined' ? resume() : __mafHost.start(JSON.parse(args), local, resume)

///|
#cfg(target="js")
fn launch(args : Array[String], sketch? : Json) -> Unit {
  prepare(Json::array(args.map(Json::string)).stringify(), inventory, () => {
    run_cli(args, sketch?)
  })
}

///|
#cfg(not(target="js"))
fn launch(args : Array[String], sketch? : Json) -> Unit {
  run_cli(args, sketch?)
}

///|
fn discover(missing? : Array[String]) -> @recipe.Project raise {
  let project = local_project(missing?)
  let extra = if portable("browsing", "") == "" {
    portable("recipes", "")
  } else {
    portable("index", Json::array(project.search("", Map([]))).stringify())
  }
  if extra != "" && @json.parse(extra) is Array(records) {
    for item in records {
      guard item is [String(path), String(name), doc] else {
        raise @core.Invalid("invalid portable catalog")
      }
      project.add(doc, name, path)
    }
  }
  project
}

///|
fn scene_available(file : String) -> Bool raise {
  indexed_file(file, "scene") || portable("data", file) != ""
}

///|
fn portable_rows(dir : String) -> Array[@core.Params] raise {
  let extra = portable("cards", dir)
  let rows = []
  if extra != "" && @json.parse(extra) is Array(cards) {
    for card in cards {
      if card is Object(row) {
        rows.push(row)
      }
    }
  }
  rows
}

///|
#cfg(target="js")
fn inventory() -> String {
  let project = local_project(missing=[]) catch { _ => return "" }
  Json::array(project.search("", Map([]))).stringify()
}

///|
/// A sheet can consume only known, read-only examples. A search result
/// never becomes a command to run, and no draft or OBJ is written.
#cfg(target="js")
fn thumbnail_obj(
  book : @core.Catalog,
  hit : @core.Params,
  page : @core.Params,
) -> String raise {
  let doc = match (hit.get("kind"), hit.get("next")) {
    (Some("art" | "render"), _) => @recipe.code_example("studio/yard@1", book)
    (Some("scene"), Some(["guide", "--short", String(path)])) =>
      read_recipe_piece(path)
    (Some("kept"), Some(["shelf", String(key)])) => {
      let kept = @recipe.Kept::open(shelf_record(key), book)
      let empty : Json = { "format": 1, "seed": 42, "assets": [], "scene": [] }
      let item = kept.place(
        @recipe.Project::new(),
        empty,
        { "id": "item" },
        book,
      )
      guard item.copy is Some(recipe) else {
        raise @core.Invalid("需要先摆放收录件")
      }
      recipe
    }
    (_, Some(["show", String(id), "--example"])) =>
      asset_example(
        if id.contains(":") {
          discover()
        } else {
          @recipe.Project::new()
        },
        id,
        book,
      )
    (_, Some(["show", String(id), "--draft"])) =>
      discover().draft_example([id], book)
    (_, Some(["show", String(id), "--example", "--with", String(unit)])) if !unit.has_prefix(
        "@",
      ) => discover().example_with(id, Json::string(unit), book)
    (_, Some(["search", String(term)])) => {
      guard @recipe.Project::new().discover_short(term, book) is Object(tips) &&
        tips.get("example") is Some(sketch) else {
        return ""
      }
      sketch
    }
    _ => {
      guard page.get("example") is Some(sketch) else { return "" }
      sketch
    }
  }
  let (_, scene) = drawing_scene(doc, book)
  @recipe.export_obj(scene.mesh())
}

///|
#cfg(target="js")
extern "js" fn render_sheet(
  page : String,
  lights : String,
  catalog : () -> String,
  draw : (Int32) -> String,
) -> Unit =
  #| (page, lights, catalog, draw) => __mafHost.sheet(JSON.parse(page), JSON.parse(lights), catalog, draw)

///|
#cfg(target="js")
fn show_thumbnails(book : @core.Catalog, result : Json) -> Unit raise {
  guard portable("enabled", "") != "" &&
    result is Object(page) &&
    page.get("hits") is Some(Array([_, ..] as hits)) else {
    raise @core.Invalid(
      "轻量包中先选有结果的主题或分类，再加 --preview。",
    )
  }
  let lighting : Json = { "stock": stock_lights }
  render_sheet(result.stringify(), lighting.stringify(), inventory, fn(i) {
    guard hits[i] is Object(hit) else { return "" }
    thumbnail_obj(book, hit, page) catch {
      @core.Invalid(message) => message
      err => err.to_string()
    }
  })
}

///|
#cfg(not(target="js"))
fn show_thumbnails(_book : @core.Catalog, _result : Json) -> Unit raise {
  raise @core.Invalid(
    "本页缩略图请用 Node 轻量包。原生版可用 --out 新稿.json --preview 看单稿。",
  )
}
