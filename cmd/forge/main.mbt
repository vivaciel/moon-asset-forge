///|
fn execute(args : Array[String]) -> Unit raise {
  let book = @library.catalog()
  match args {
    [_, "yard", width] =>
      println(
        @courtyard.recipe(
          @core.number(@json.parse(width), "yard.width", 5.76, 12),
        ).stringify(indent=2, escape_slash=false),
      )
    [_, "list", ..] => {
      let q = if args.length() > 2 { args[2] } else { "" }
      for _, e in book {
        let info = e.describe().stringify(escape_slash=false)
        if info.contains(q) {
          println(info)
        }
      }
    }
    [_, "show", id] =>
      println(
        @core.lookup(book, id, "show")
        .describe(full=true)
        .stringify(indent=2, escape_slash=false),
      )
    [_, "check" | "layout" | "build" as op, file, ..] => {
      if args.length() > 4 {
        raise @core.Invalid("too many arguments")
      }
      let dir = if args.length() == 4 { args[3] } else { "out" }
      let data = @json.parse(
        @fs.read_file_to_string(file),
        reject_duplicate_keys=true,
      )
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
        "forge yard WIDTH | list [query] | show ID | check FILE | (layout|build) FILE [DIR]",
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
