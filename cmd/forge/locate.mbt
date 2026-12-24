///|
fn locate_help() -> Unit {
  println(
    "forge locate FILE [TEXT] [--zone Z] [--labels STORY] [--in NAME]... [--under ID | --children ID] [--id ID] [--offset N] [--limit N] [--save PICK.json]",
  )
  println(
    "按可见名、项目标签或实例路径找现场对象。--in 逐级限定唯一名称。--id 精查，只有唯一命中才保存。",
  )
  println("借用库定义用 list TEXT | show ID --brief | show ID --example")
  println(
    "精修用 focus FILE ID WORK | world-focus FILE Z ID WORK | focus-scope WORK | focus-review WORK ROUND | focus-apply WORK",
  )
}

///|
priv struct Located {
  result : Json
  selection : Selection?
  pick : Json?
}

///|
fn locate_request(
  book : @core.Catalog,
  file : String,
  zone : String?,
  labels : String?,
  request : Json,
  save : Bool,
) -> Located raise {
  let source = read(file)
  let region = match zone {
    Some(key) => Some(@recipe.World::new(source).zone(key))
    None => {
      if source is Object(m) && m.contains("zones") {
        raise @core.Invalid("locate a world with --zone KEY")
      }
      None
    }
  }
  let raw = match region {
    Some(z) => read(folder(file) + z.file)
    None => source
  }
  let project = if raw is Object(doc) &&
    doc.get("assets") is Some(Array(assets)) &&
    assets.any(item => item is Object(m) && m.contains("ref")) {
    discover(missing=[])
  } else {
    @recipe.Project::new()
  }
  let expanded = project.expand(raw)
  let scene = match region {
    Some(z) => z.build(expanded, book)
    None => @recipe.build(expanded, book)
  }
  let names = match labels {
    None => Json::empty_object()
    Some(path) => {
      guard read(path) is Object(story) &&
        story.get("labels") is Some(Object(m)) else {
        raise @core.Invalid(path + ": expected labels object")
      }
      Json::object(m)
    }
  }
  let roles = match optional_doc("forge.labels.json") {
    None => Json::empty_object()
    Some(Object(m)) if m.get("roles") is Some(v) && m.length() == 1 => v
    _ => raise @core.Invalid("expected forge.labels.json with roles")
  }
  let result = project.locate(
    scene,
    raw,
    book,
    request,
    zone?=region,
    labels=names,
    roles~,
  )
  if save &&
    result is Object(r) &&
    r["status"] == "unique" &&
    r["hits"] is Array([Object(hit)]) &&
    hit["id"] is String(id) {
    let selected = make_selection(
      file, source, raw, expanded, scene, region, id,
    )
    let pick : Json = {
      "format": 1,
      "query": request,
      "trail": r.get_or_default("trail", []),
      "labels": labels,
      "hit": Json::object(hit),
      "context": selected.context,
    }
    { result, selection: Some(selected), pick: Some(pick), }
  } else {
    { result, selection: None, pick: None, }
  }
}

///|
fn locate(
  book : @core.Catalog,
  file : String,
  args : ArrayView[String],
) -> Unit raise {
  let q : @core.Params = Map([])
  let options : Map[String, String] = Map([])
  let names : Array[String] = []
  let mut i = 0
  if args.length() > 0 && !args[0].has_prefix("--") {
    q["text"] = Json::string(args[0])
    i = 1
  }
  while i < args.length() {
    let flag = args[i]
    guard i + 1 < args.length() && !options.contains(flag) else {
      raise @core.Invalid("missing value or duplicate option " + flag)
    }
    let value = args[i + 1]
    if flag != "--in" {
      options[flag] = value
    }
    match flag {
      "--zone" | "--labels" | "--save" => ()
      "--in" => names.push(value)
      "--under" | "--children" | "--id" =>
        q[flag[2:].to_owned()] = Json::string(value)
      "--limit" | "--offset" => q[flag[2:].to_owned()] = @json.parse(value)
      _ => raise @core.Invalid("unknown option " + flag)
    }
    i += 2
  }
  if !names.is_empty() {
    q["in"] = Json::array(names.map(Json::string))
  }
  let dest = options.get("--save")
  if dest is Some(path) {
    ensure_new(path)
    check_destination(path)
  }
  let found = locate_request(
    book,
    file,
    options.get("--zone"),
    options.get("--labels"),
    Json::object(q),
    dest is Some(_),
  )
  if dest is Some(path) &&
    found.selection is Some(_) &&
    found.pick is Some(pick) &&
    found.result is Object(r) {
    save_new(path, pick)
    r["saved"] = Json::string(path)
  }
  println(found.result.stringify(escape_slash=false))
}
