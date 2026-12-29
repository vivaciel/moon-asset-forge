///|
/// Four destinations in the short view. An appearance recipe (style) is
/// reusable content, not an art direction or a rendering implementation.
pub fn search_section(name : String) -> String raise {
  match name {
    "auto" => "auto"
    "工具" | "tools" => "工具"
    "资产" | "积累" | "assets" => "资产"
    "画风" | "art" => "画风"
    "渲染" | "render" => "渲染"
    _ =>
      raise @forge.Invalid(
        "search --in 工具|资产|画风|渲染 [关键词]",
      )
  }
}

///|
/// Route a plain-language request consistently for both SDK and CLI.
pub fn creator_query(
  section : String,
  query : String,
) -> (String, String) raise {
  let scope = search_section(section)
  if scope != "auto" {
    return (scope, query)
  }
  match query {
    "工具" | "资产" | "积累" | "渲染" => (search_section(query), "")
    "改色" | "换色" | "改颜色" | "换颜色" | "换个颜色" =>
      ("工具", query)
    "配色"
    | "调色"
    | "画风"
    | "换画风"
    | "风格"
    | "换风格"
    | "美术风格" => ("画风", "")
    _ => {
      for name in ["工具", "资产", "画风", "渲染"] {
        if query.strip_prefix(name + " ") is Some(word) {
          return (name, word.to_owned())
        }
      }
      ("auto", query)
    }
  }
}

///|
/// Profiles carry data only. Construct next steps here from known verbs,
/// never from an executable or an argument list supplied by a document.
pub fn creator_info(doc : Json) -> @forge.Params raise {
  let row = obj(doc, "creator", "")
  let format = str(row, "format", "creator")
  let kind = match format {
    "forge-scene@1" => "scene"
    "forge-branches@1" => "tool"
    "forge-art@1" => "art"
    "forge-render@1" => "render"
    _ => raise @forge.Invalid("unknown creator format " + format)
  }
  let id = identifier(row, kind)
  style_key(id, kind)
  if id.has_prefix("-") {
    raise @forge.Invalid("invalid creator ID")
  }
  let title = str(row, "purpose", id)
  let tags = arr(row, "tags", id)
  for tag in tags {
    guard tag is String(t) && t != "" && t.length() <= 80 else {
      raise @forge.Invalid(id + ": expected short tags")
    }
  }
  let info : Obj = {
    "kind": kind,
    "id": id,
    "purpose": title,
    "tags": Json::array(tags.copy()),
  }
  if kind == "scene" {
    let path = str(row, "recipe", id)
    if !path.has_suffix(".json") ||
      path.has_prefix("-") ||
      path.contains_any(chars=":\\\u0000") ||
      path.split("/").any(s => s == "" || s == "." || s == "..") {
      raise @forge.Invalid(id + ": expected project-relative .json recipe")
    }
    info["recipe"] = Json::string(path)
  } else if kind == "art" {
    ignore(str(row, "shape", id))
    ignore(str(row, "focus", id))
    guard row.get("palette") is Some(Object(_)) else {
      raise @forge.Invalid(id + ": missing palette")
    }
  } else {
    if kind == "render" {
      ignore(str(row, "effect", id))
    }
    guard row.get("settings") is Some(Object(_)) else {
      raise @forge.Invalid(id + ": missing settings")
    }
  }
  info
}

///|
fn creator_section(kind : String, id : String, tools : Array[String]) -> String {
  match kind {
    "art" => "画风"
    "render" => "渲染"
    "rule" | "technique" | "detail" | "tool" => "工具"
    _ => if tools.contains(id) { "工具" } else { "资产" }
  }
}

///|
/// An unlabelled child may be useful on its own. Keep local name and exact
/// ID lookup, but don't fill browsing pages with its implementation details.
fn Project::internal_parts(self : Project) -> Map[String, Bool] {
  let parts : Map[String, Bool] = Map([])
  let public_names : Map[String, Bool] = Map([])
  for _, def in self.entries {
    for name in child_assets(def.raw) {
      parts[def.scope + ":" + name + "@" + def.version] = true
    }
    if def.raw.get("ref") is Some(String(link)) {
      public_names[link] = true
    }
  }
  for key, def in self.entries {
    if def.exposed || public_names.contains(key) || !def.raw.contains("source") {
      parts.remove(key)
    }
  }
  parts
}
