///|
/// Rules see an actual instance after earlier layers. They return sparse
/// {"params":{...},"material":"..."} values, never transforms or a mesh.
pub struct StyleTarget {
  zone : String?
  id : String
  asset : String
  source : String
  slot : String?
  seed : Int32
  params : @forge.Params
}

///|
pub(all) struct StyleRule {
  id : String
  implementation : String
  defaults : @forge.Params
  apply : (StyleTarget, @forge.Params) -> Json raise
}

///|
struct StyleRules {
  entries : Map[String, StyleRule]
}

///|
pub fn StyleRules::new() -> StyleRules {
  { entries: Map([]), }
}

///|
fn style_key(key : String, at : String) -> Unit raise {
  guard key.split("@").collect() is [name, version] &&
    name != "" &&
    version != "" &&
    !key.contains_any(chars=" :\n\t\r\\\u0000") else {
    raise @forge.Invalid(at + ": expected name@version, got " + key)
  }
}

///|
pub fn StyleRules::register(self : StyleRules, rule : StyleRule) -> Unit raise {
  style_key(rule.id, "style rule")
  if self.entries.contains(rule.id) || rule.implementation == "" {
    raise @forge.Invalid(rule.id + ": duplicate rule or missing implementation")
  }
  self.entries[rule.id] = rule
}

///|
priv struct StyleLayer {
  path : String
  rank : Int32
  selector : Obj
  patch : Obj
  keep : Bool
  mut hits : Int32
}

///|
priv struct StyleCard {
  info : Obj
  materials : Obj
  allow_overlap : Bool
  layers : Array[StyleLayer]
}

///|
fn style_card(input : Json) -> StyleCard raise {
  let m = obj(
    input, "card", "format id purpose tags example materials layers allowOverlap",
  )
  guard m.get("format") == Some("forge-style@1") else {
    raise @forge.Invalid("card.format: expected forge-style@1")
  }
  let id = identifier(m, "card")
  style_key(id, "card.id")
  let tags = if m.contains("tags") { arr(m, "tags", "card") } else { [] }
  for t in tags {
    guard t is String(text) && text != "" else {
      raise @forge.Invalid("card.tags: expected nonempty strings")
    }
  }
  let info : Obj = {
    "kind": "style",
    "id": id,
    "purpose": str(m, "purpose", "card"),
    "tags": Json::array(tags),
  }
  if m.contains("example") {
    info["example"] = Json::string(str(m, "example", "card"))
  }
  guard m.get_or_default("allowOverlap", false) is (true | false) else {
    raise @forge.Invalid("card.allowOverlap: expected boolean")
  }
  let allow_overlap = m.get("allowOverlap") == Some(true)
  let materials = params(m, "materials", "card")
  if materials.contains("default") {
    raise @forge.Invalid(
      "card.materials.default: choose a new name to avoid recoloring other instances",
    )
  }
  ignore(parse_materials(m))
  let rows = arr(m, "layers", "card")
  if rows.is_empty() || rows.length() > 128 {
    raise @forge.Invalid("card.layers: expected 1..128 layers")
  }
  let layers = []
  for i, row in rows {
    let path = "layers[\{i}]"
    let layer = obj(
      row, path, "zone source slot under asset id keep params material rule args",
    )
    if layer.contains("source") {
      match layer["source"] {
        Array(keys) => {
          if keys.is_empty() {
            raise @forge.Invalid(path + ".source: expected exact source IDs")
          }
          for key in keys {
            guard key is String(name) && name != "" else {
              raise @forge.Invalid(path + ".source: expected exact source IDs")
            }
          }
        }
        _ => ignore(str(layer, "source", path))
      }
    }
    for key in ["zone", "slot", "under", "asset", "id", "material", "rule"] {
      if layer.contains(key) {
        ignore(str(layer, key, path))
      }
    }
    if layer.contains("rule") {
      style_key(str(layer, "rule", path), path + ".rule")
      ignore(params(layer, "args", path))
    } else if layer.contains("args") {
      raise @forge.Invalid(path + ".args: expected rule")
    }
    let keep = layer.contains("keep")
    let patch = params(layer, "params", path)
    if keep {
      if layer.get("keep") != Some(true) ||
        !layer.contains("id") ||
        layer.contains("material") ||
        layer.contains("params") ||
        layer.contains("rule") {
        raise @forge.Invalid(
          path + ": keep:true requires exact id and no changes",
        )
      }
    } else if patch.is_empty() &&
      !layer.contains("material") &&
      !layer.contains("rule") {
      raise @forge.Invalid(path + ": expected params, material or rule")
    }
    // Stable scope order. Within one scope the later layer wins per key.
    let scope = if layer.contains("id") {
      8
    } else if layer.contains("under") {
      6
    } else if layer.contains("asset") || layer.contains("slot") {
      4
    } else {
      0
    }
    let order = scope + (if layer.contains("zone") { 1 } else { 0 })
    layers.push(StyleLayer::{
      path,
      rank: order * 128 + i,
      selector: layer,
      patch,
      keep,
      hits: 0,
    })
  }
  layers.sort_by_key(l => l.rank)
  { info, materials, allow_overlap, layers, }
}

///|
/// Discovery can list a card even when its project-specific code is absent.
pub fn style_info(input : Json) -> @forge.Params raise {
  style_card(input).info
}

///|
fn StyleRules::lookup(
  self : StyleRules,
  id : String,
  path : String,
) -> StyleRule raise {
  guard self.entries.get(id) is Some(rule) else {
    raise @forge.Invalid(
      path +
      ": missing style rule " +
      id +
      ", register in project/style.mbt and rebuild",
    )
  }
  rule
}

///|
fn StyleRules::dependencies(
  self : StyleRules,
  card : StyleCard,
  book : @forge.Catalog,
) -> Json raise {
  let rules : Obj = Map([])
  let sources : Obj = Map([])
  for layer in card.layers {
    let m = layer.selector
    match m.get("source") {
      Some(String(key)) => sources[key] = code_location(book, key)
      Some(Array(keys)) =>
        for item in keys {
          if item is String(key) {
            sources[key] = code_location(book, key)
          }
        }
      _ => ()
    }
    if m.get("rule") is Some(String(id)) {
      let rule = self.lookup(id, layer.path)
      let args = params(m, "args", layer.path)
      for key, _ in args {
        if !rule.defaults.contains(key) {
          raise @forge.Invalid(
            layer.path + ".args." + key + ": unknown field for " + id,
          )
        }
      }
      rules[id] = {
        "implementation": rule.implementation,
        "defaults": Json::object(rule.defaults),
      }
    }
  }
  { "sources": Json::object(sources), "rules": Json::object(rules) }
}

///|
pub fn StyleRules::describe(
  self : StyleRules,
  input : Json,
  book : @forge.Catalog,
) -> Json raise {
  let card = style_card(input)
  {
    "info": Json::object(card.info),
    "card": input,
    "requires": self.dependencies(card, book),
  }
}

///|
fn StyleLayer::matches(self : StyleLayer, node : StyleTarget) -> Bool {
  let m = self.selector
  if m.get("under") is Some(String(prefix)) &&
    node.id != prefix &&
    !node.id.has_prefix(prefix + "/") {
    return false
  }
  fn matches(key : String, text : String) -> Bool {
    !m.contains(key) || m.get(key) == Some(Json::string(text))
  }
  matches("id", node.id) &&
  matches("zone", node.zone.unwrap_or("")) &&
  matches("asset", node.asset) &&
  (match m.get("source") {
    Some(Array(keys)) => keys.contains(Json::string(node.source))
    _ => matches("source", node.source)
  }) &&
  matches("slot", node.slot.unwrap_or(""))
}

///|
fn StyleCard::finish(self : StyleCard) -> Unit raise {
  for layer in self.layers {
    if layer.hits == 0 || (layer.selector.contains("id") && layer.hits > 1) {
      raise @forge.Invalid(
        layer.path +
        ": expected a matching target, exact id must be unique. Check zone, asset and source with find --id. Unapplied: " +
        Json::object(layer.selector).stringify(escape_slash=false),
      )
    }
  }
}

///|
fn StyleLayer::run(
  self : StyleLayer,
  rules : StyleRules,
  target : StyleTarget,
) -> (Obj, String?) raise {
  let m = self.selector
  let computed = if m.get("rule") is Some(String(id)) {
    let rule = rules.lookup(id, self.path)
    let args = merge(rule.defaults, params(m, "args", self.path))
    let result = (rule.apply)(target, args) catch {
      @forge.Invalid(msg) =>
        raise @forge.Invalid(
          self.path + " " + id + " " + target.id + ": " + msg,
        )
      err => raise err
    }
    obj(result, self.path + " " + id, "params material")
  } else {
    Map([])
  }
  let patch = overlay(params(computed, "params", self.path), self.patch)
  let material = if m.contains("material") {
    Some(str(m, "material", self.path))
  } else if computed.contains("material") {
    Some(str(computed, "material", self.path))
  } else {
    None
  }
  (patch, material)
}
