///|
/// Only use built-in lighting when neither the project nor the tool has
/// a render directory. An empty project render/ deliberately opts out.
let stock_lights : Map[String, String] = {
  "render/flat@1.json": embedded_flat,
  "render/ink@1.json": embedded_ink,
  "render/relief@1.json": embedded_relief,
}

///|
fn stock_light(path : String) -> String? raise {
  if stock_lights.contains(path) && render_dir() is None {
    stock_lights.get(path)
  } else {
    None
  }
}

///|
#cfg(target="native")
extern "C" fn preview_tmp() -> Bytes = "forge_preview_tmp"

///|
#cfg(not(target="native"))
fn preview_tmp() -> Bytes {
  b""
}

///|
/// Unpack just the selected renderer into a private directory for one
/// subprocess. Search, guide, exports and the SDK never extract anything.
fn Preview::spawn(
  self : Preview,
  tail : Array[String],
  face_ranges? : Array[(Int32, String)],
) -> Int32 raise {
  let files : Map[String, String] = Map([])
  if face_ranges is Some(ranges) {
    // Never infer object identities from a neighbouring layout or raw OBJ.
    files["ranges.json"] = Json::array(ranges.map(pair => [pair.0, pair.1])).stringify()
  }
  if self.script == "" {
    files["print_profiles.py"] = embedded_profiles
    if self.viewer {
      files["inspector/preview_pack.py"] = embedded_viewer
      files["inspector/inspect.html"] = embedded_html
      files["inspector/inspect.mjs"] = embedded_inspect
      files["inspector/lod.mjs"] = embedded_lod
      files["inspector/wind.mjs"] = embedded_wind
      files["inspector/shore.mjs"] = embedded_shore
      files["inspector/pbr.mjs"] = embedded_pbr
      files["inspector/interior.mjs"] = embedded_interior
      files["inspector/finishes.json"] = embedded_finishes
      files["inspector/finish_options.mjs"] = embedded_finish_options
      files["inspector/finish_editor.mjs"] = embedded_finish_editor
      files["inspector/pbr_finish.mjs"] = embedded_pbr_finish
      files["inspector/skylight.mjs"] = embedded_skylight
      files["inspector/print_look.mjs"] = embedded_look
    } else {
      files["preview.py"] = embedded_preview
      files["print_shading.py"] = embedded_shading
    }
  }
  let lights : Map[Int32, String] = Map([])
  for i, arg in self.flags {
    if arg.strip_prefix("--render=") is Some(path) &&
      stock_light(path.to_owned()) is Some(data) {
      let name = path.rev_after("/").unwrap().to_owned()
      files[name] = data
      lights[i] = name
    }
  }
  fn launch(script : String, flags : Array[String]) -> Int32 {
    let argv = [self.python, "-B", "--", script]
    argv.append(flags)
    argv.append(tail)
    let data = @utf8.encode(argv.join("\u0000") + "\u0000")
    spawn_preview(data, data.length())
  }
  if files.is_empty() {
    return launch(self.script, self.flags)
  }
  let tmp = @utf8.decode(preview_tmp())
  guard tmp != "" else {
    raise @core.Invalid(
      "独立预览需要 macOS 或 Linux native 版和可写的临时目录",
    )
  }
  defer {
    for name, _ in files {
      @fs.remove_file(tmp + "/" + name) catch {
        _ => ()
      }
    }
    if self.viewer {
      @fs.remove_dir(tmp + "/inspector") catch {
        _ => ()
      }
    }
    @fs.remove_dir(tmp) catch {
      _ => ()
    }
  }
  if self.viewer {
    @fs.create_dir(tmp + "/inspector")
  }
  for name, data in files {
    @fs.write_file(
      tmp + "/" + name,
      @utf8.encode(data),
      create_mode=@fs.CreateNew,
    )
  }
  let script = if self.script != "" {
    self.script
  } else if self.viewer {
    tmp + "/inspector/preview_pack.py"
  } else {
    tmp + "/preview.py"
  }
  let flags = self.flags.copy()
  if files.contains("ranges.json") {
    flags.push("--face-ranges=" + tmp + "/ranges.json")
  }
  for i, name in lights {
    flags[i] = "--render=" + tmp + "/" + name
  }
  launch(script, flags)
}
