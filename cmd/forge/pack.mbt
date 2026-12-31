///|
fn export_pack(
  scene : @recipe.Scene,
  dir : String,
  style : String?,
  zone? : @recipe.Zone,
  preview~ : Preview? = None,
) -> Unit raise {
  let bindings = match style {
    None => Json::empty_object()
    Some(f) => read(f)
  }
  let pack = scene.pack(style=bindings, zone?)
  let suffix = match zone {
    None => ""
    Some(z) => "-" + z.id
  }
  let (path, created) = write_pack(
    pack,
    dir,
    suffix,
    exclusive=preview is Some(_),
  )
  let report : Json = {
    "pack": path,
    "instances": scene.count(),
    "prototypes": pack.meshes.length(),
    "created": created,
    "encoded": pack.encoded,
    "reused": pack.reused,
    "warnings": scene.warnings,
  }
  if report is Object(fields) {
    let mut views = None
    if preview is Some(request) {
      for flag in request.flags {
        if flag.strip_prefix("--views=") is Some(file) {
          views = Some(read(file.to_owned()))
        }
      }
    }
    finish_report(pack.manifest, bindings, fields, views)
    if preview is Some(request) {
      request.render(path, dir, fields)
    } else {
      pack_preview(fields, path)
    }
  }
  println(report.stringify(escape_slash=false))
}

///|
fn write_pack(
  pack : @recipe.Pack,
  dir : String,
  suffix : String,
  exclusive~ : Bool = false,
) -> (String, Int32) raise {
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
      @fs.write_file(file, @utf8.encode(raw), create_mode=CreateNew)
      created += 1
    }
  }
  let path = dir + "/pack" + suffix + ".json"
  let raw = pack.manifest.stringify(escape_slash=false)
  write_export(path, raw, exclusive)
  (path, created)
}

///|
fn write_export(path : String, raw : String, exclusive : Bool) -> Unit raise {
  if exclusive {
    @fs.write_file(path, @utf8.encode(raw), create_mode=CreateNew)
  } else {
    @fs.write_string_to_file(path, raw)
  }
}
