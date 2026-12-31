///|
/// Input for an optional author-supplied far-level rule. Only value types
/// and fresh collections cross the callback boundary.
pub struct DetailTarget {
  id : String
  asset : String
  source : String
  slot : String?
  seed : Int32
  world : @forge.Transform
  bounds : @forge.Footprint
  counts : Map[String, Int32]
  edited : Array[String]
}

///|
priv struct DetailAction {
  caps : Obj
  hide : Bool?
  keep : Bool
}

///|
priv struct DetailPolicy {
  info : Json
  sources : Map[String, DetailAction]
  assets : Map[String, DetailAction]
  paths : Map[String, DetailAction]
  budget : Map[String, Int32]
  retry : Bool
}

///|
fn detail_integer(v : Json, at : String, lo : Int32) -> Int32 raise {
  let n = @forge.number(v, at, lo.to_double(), 2147483647)
  guard n == n.floor() else { raise @forge.Invalid(at + ": expected integer") }
  n.to_int()
}

///|
fn detail_action(input : Json, at : String) -> DetailAction raise {
  let row = obj(input, at, "params hide keep")
  let caps = params(row, "params", at)
  for key, v in caps {
    if key == "" {
      raise @forge.Invalid(at + ": empty field")
    }
    if key == "detail" && v is Number(n, ..) && n < 1 {
      ignore(@forge.number(v, at + ".params.detail", 0, 1))
    } else {
      ignore(detail_integer(v, at + ".params." + key, 1))
    }
  }
  let hide = match row.get("hide") {
    None => None
    Some(True) => Some(true)
    Some(False) => Some(false)
    _ => raise @forge.Invalid(at + ".hide: expected boolean")
  }
  let keep = row.get("keep") == Some(true)
  if row.contains("keep") && (!keep || row.length() != 1) {
    raise @forge.Invalid(at + ": use keep=true alone")
  }
  if !keep && caps.is_empty() && hide is None {
    raise @forge.Invalid(at + ": expected params, hide or keep")
  }
  { caps, hide, keep, }
}

///|
fn detail_policy(input : Json) -> DetailPolicy raise {
  let p = obj(
    input, "policy", "format id purpose tags sources assets paths budget onExceed",
  )
  if p.get_or_default("format", "forge-detail@1") != "forge-detail@1" {
    raise @forge.Invalid("policy.format: expected forge-detail@1")
  }
  let key = str(p, "id", "policy")
  guard key.split("@").collect() is [name, version] &&
    name != "" &&
    version != "" &&
    key.length() <= 96 &&
    !key.has_prefix("-") &&
    !key.contains_any(chars=":/\\ \n\t\r\u0000") else {
    raise @forge.Invalid(
      "policy.id: expected name@version without path separators",
    )
  }
  let purpose = if p.contains("purpose") {
    str(p, "purpose", "policy")
  } else {
    "精度策略 " + key
  }
  if p.contains("tags") {
    for tag in arr(p, "tags", "policy") {
      guard tag is String(s) && s != "" && s.length() <= 256 else {
        raise @forge.Invalid("policy.tags: expected nonempty strings")
      }
    }
  }
  let budget : Map[String, Int32] = Map([])
  for field, v in params(p, "budget", "policy") {
    let at = "policy.budget." + field
    guard ["triangles", "vertices", "prototypes", "bytes"].contains(field) else {
      raise @forge.Invalid(at + ": unknown budget")
    }
    budget[field] = detail_integer(v, at, 0)
  }
  let retry = match p.get_or_default("onExceed", "reject") {
    String("reject") => false
    String("far") => true
    _ => raise @forge.Invalid("policy.onExceed: expected reject or far")
  }
  fn actions(kind : String) -> Map[String, DetailAction] raise {
    let result = Map([])
    for id, v in params(p, kind, "policy") {
      let at = "policy." + kind + "." + id
      if id == "" {
        raise @forge.Invalid(at + ": empty selector")
      }
      result[id] = detail_action(v, at)
    }
    result
  }
  let sources = actions("sources")
  let assets = actions("assets")
  let paths = actions("paths")
  let info : Json = {
    "id": key,
    "kind": "detail",
    "version": version.to_owned(),
    "purpose": purpose,
    "tags": p.get_or_default("tags", ["精度", "LOD"]),
    "requires": sources.keys().collect(),
    "assets": assets.keys().collect(),
    "paths": paths.keys().collect(),
  }
  { info, sources, assets, paths, budget, retry, }
}

///|
/// Validate a portable policy without loading a recipe. The exact algorithm
/// versions, fields and instance paths are checked when applying it.
pub fn detail_info(policy : Json) -> Json raise {
  detail_policy(policy).info
}

///|
// Counts without a default are optional identifiers (e.g. shapeSeed).
// Only a registered normalized detail control may accept fractional caps.
fn detail_control(key : String, f : @forge.Field) -> Bool {
  (f.kind is Count(_, _) && f.fallback is Number(_, ..)) ||
  (key == "detail" && f.appearance && f.kind is Numeric(0.0, 1.0))
}

///|
fn detail_fields(
  action : DetailAction,
  entry : @forge.Entry?,
  at : String,
) -> Unit raise {
  for key, v in action.caps {
    let field = at + ".params." + key
    guard entry is Some(e) &&
      e.fields.get(key) is Some(f) &&
      detail_control(key, f) else {
      raise @forge.Invalid(
        field +
        ": expected registered Count field or normalized detail, see forge show",
      )
    }
    if f.kind is Count(lo, hi) {
      ignore(detail_integer(v, field, 1))
      ignore(@forge.number(v, field, lo.to_double(), hi.to_double()))
    } else {
      ignore(@forge.number(v, field, 0, 1))
    }
  }
}
