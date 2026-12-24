///|
fn execute(args : Array[String]) -> Unit raise {
  let book = @project.catalog()
  match args {
    [_, "pack", file, dir, ..] if args.length() <= 5 => {
      let style = if args.length() == 5 { Some(args[4]) } else { None }
      export_pack(@recipe.build(load_recipe(file), book), dir, style)
    }
    [_, "world-pack", file, dir, key, ..] if args.length() <= 6 => {
      let zone = @recipe.World::new(read(file)).zone(key)
      let style = if args.length() == 6 { Some(args[5]) } else { None }
      export_pack(zone.build(zone_data(file, zone), book), dir, style, zone~)
    }
    [_, "world", file, dir] => world_export(book, file, dir, None, false)
    [_, "world", file, dir, key] =>
      world_export(book, file, dir, Some(key), false)
    [_, "world-build", file, dir, key] =>
      world_export(book, file, dir, Some(key), true)
    [_, "world-find", file, key, q] => world_find(book, file, key, q)
    [_, "yard", width] =>
      println(
        @project.yard_recipe(
          book,
          @core.number(@json.parse(width), "yard.width", 5.76, 12),
        ).stringify(indent=2, escape_slash=false),
      )
    [_, "list", ..] => {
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
              println(line)
            }
          }
        }
      }
      if args.length() < 4 {
        for item in discover().search(q, book) {
          println(item.stringify(escape_slash=false))
        }
      }
      for _, e in book {
        let info = e.describe().stringify(escape_slash=false)
        if info.to_lower().contains(q.to_lower()) {
          println(info)
        }
      }
    }
    [_, "show", id] => {
      let detail = if id.contains(":") {
        discover().show(id, book)
      } else {
        @core.lookup(book, id, "show").describe(full=true)
      }
      println(detail.stringify(indent=2, escape_slash=false))
    }
    [_, "find", file, query] => {
      let scene = @recipe.build(load_recipe(file), book)
      let found = scene.find(query)
      if found.is_empty() {
        raise @core.Invalid("no instance matches " + query)
      }
      for hit in found {
        println(hit.stringify(escape_slash=false))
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
      let data = load_recipe(file)
      let scene = @recipe.build(data, book)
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
        "forge pack FILE DIR [STYLE] | world-pack FILE DIR ZONE [STYLE] | world FILE DIR [ZONE] | world-build FILE DIR ZONE | world-find FILE ZONE QUERY | yard WIDTH | list [query] [recipe] | show ID | find FILE QUERY | freeze FILE | check FILE | (layout|build) FILE [DIR]",
      )
  }
}

///|
fn main {
  execute(@env.args()) catch {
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
