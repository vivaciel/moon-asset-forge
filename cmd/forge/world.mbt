///|
fn make_dir(path : String) -> Unit raise {
  if !@fs.path_exists(path) {
    @fs.create_dir(path)
  }
}

///|
fn zone_data(file : String, z : @recipe.Zone) -> Json raise {
  let dir = match file.rev_before("/") {
    Some(p) => p.to_owned() + "/"
    None => ""
  }
  load_recipe(dir + z.file)
}

///|
/// Read each referenced template once, materialise one zone at a time.
/// Single-zone exports never overwrite the full index.
fn world_export(
  book : @core.Catalog,
  file : String,
  dir : String,
  key : String?,
  mesh : Bool,
  draft : Bool,
  subset? : String,
) -> Unit raise {
  let world = @recipe.World::new(read(file))
  let zones = match key {
    None =>
      if subset is Some(path) {
        guard read(path) is Array(keys) && !keys.is_empty() else {
          raise @core.Invalid("expected nonempty array of zone names")
        }
        let seen = Map([])
        let parts = []
        for item in keys {
          guard item is String(id) && !seen.contains(id) else {
            raise @core.Invalid("expected unique zone names")
          }
          seen[id] = true
          parts.push(world.zone(id))
        }
        parts
      } else {
        world.zones
      }
    Some(id) => [world.zone(id)]
  }
  let templates : Map[String, Json] = Map([])
  let records = []
  let mut count = 0
  make_dir(dir)
  for zone in zones {
    let data = match templates.get(zone.file) {
      Some(data) => data
      None => {
        let data = zone_data(file, zone)
        templates[zone.file] = data
        data
      }
    }
    let scene = zone.build(data, book, draft~)
    let target = dir + "/" + zone.id
    make_dir(target)
    if mesh {
      @fs.write_string_to_file(
        target + "/scene.obj",
        @recipe.export_obj(scene.mesh()),
      )
    }
    @fs.write_string_to_file(
      target + "/layout.json",
      scene.layout().stringify(escape_slash=false),
    )
    records.push(zone.record(scene, mesh~))
    count += scene.count()
  }
  let report : Json = {
    "format": 1,
    "unit": "m",
    "up": "+Y",
    "forward": "-Z",
    "handedness": "right",
    "rotation": "XYZW",
    "seed": world.seed,
    "zones": records,
    "instances": count,
  }
  let index = dir +
    "/" +
    (match key {
      Some(id) => "index-" + id + ".json"
      None => if subset is Some(_) { "subset.json" } else { "index.json" }
    })
  @fs.write_string_to_file(
    index,
    report.stringify(indent=2, escape_slash=false),
  )
  let summary : Json = {
    "index": index,
    "instances": count,
    "zones": zones.length(),
  }
  println(summary.stringify(escape_slash=false))
}

///|
fn world_find(
  book : @core.Catalog,
  file : String,
  id : String,
  query : String,
  exact : Bool,
) -> Unit raise {
  let zone = @recipe.World::new(read(file)).zone(id)
  let raw = read(folder(file) + zone.file)
  let scene = zone.build(expand_recipe(raw), book)
  let hits = find_hits(scene, query, exact, raw, book, frame=zone.frame)
  if hits.is_empty() {
    raise @core.Invalid(id + ": no instance matches " + query)
  }
  for hit in hits {
    let row : Json = { "zone": id, "instance": hit }
    println(row.stringify(escape_slash=false))
  }
}

///|
fn world_impact(
  book : @core.Catalog,
  file : String,
  key : String,
  field : String,
  raw : String,
  flags : ArrayView[String],
) -> Unit raise {
  let mut geometry = true
  let mut all = false
  for flag in flags {
    match flag {
      "--layout" if geometry => geometry = false
      "--all" if !all => all = true
      _ => raise @core.Invalid("unexpected world-impact option " + flag)
    }
  }
  let world = @recipe.World::new(read(file))
  let project = discover()
  let value = @json.parse(raw, reject_duplicate_keys=true)
  let report = project.world_impact(
    world,
    key,
    field,
    value,
    book,
    (name, origin) => {
      let path = folder(file) + name
      (read(path), @fs.identity(path) == @fs.identity(origin))
    },
    geometry~,
    all~,
  )
  println(report.stringify(escape_slash=false))
}
