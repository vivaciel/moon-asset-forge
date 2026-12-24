///|
fn export_pack(
  scene : @recipe.Scene,
  dir : String,
  style : String?,
  zone? : @recipe.Zone,
) -> Unit raise {
  let bindings = match style {
    None => Json::empty_object()
    Some(f) => read(f)
  }
  let pack = scene.pack(style=bindings, zone?)
  make_dir(dir)
  make_dir(dir + "/meshes")
  let mut created = 0
  for key, raw in pack.meshes {
    let file = dir + "/meshes/" + key + ".json"
    if @fs.path_exists(file) {
      if @fs.read_file_to_string(file) != raw {
        raise @core.Invalid(file + ": prototype content mismatch")
      }
    } else {
      @fs.write_string_to_file(file, raw)
      created += 1
    }
  }
  let suffix = match zone {
    None => ""
    Some(z) => "-" + z.id
  }
  let path = dir + "/pack" + suffix + ".json"
  @fs.write_string_to_file(path, pack.manifest.stringify(escape_slash=false))
  let report : Json = {
    "pack": path,
    "instances": scene.count(),
    "prototypes": pack.meshes.length(),
    "created": created,
    "warnings": scene.warnings,
  }
  println(report.stringify(escape_slash=false))
}
