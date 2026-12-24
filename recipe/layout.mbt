///|
priv struct Layout {
  rule : @forge.Entry
  area : @forge.Area
  options : Obj
}

///|
/// A scene and a group use the same child grammar, including rule calls.
fn read_child(item : Json, path : String, book : @forge.Catalog) -> Child raise {
  let common = "id asset position yaw pitch scale override seed"
  let has_rule = obj(item, path, "").contains("rule")
  let m = obj(
    item,
    path,
    if has_rule {
      common + " rule params width depth"
    } else {
      common
    },
  )
  let layout = if has_rule {
    let rule = @forge.lookup(book, str(m, "rule", path), path + ".rule")
    guard rule.algorithm is Rule(_) else {
      raise @forge.Invalid(path + ".rule: expected rule")
    }
    let width = @forge.number(value(m, "width"), path + ".width", 0, 10000)
    let depth = @forge.number(value(m, "depth"), path + ".depth", 0, 10000)
    let options = rule.resolve(params(m, "params", path), path + ".params")
    Some(Layout::{ rule, area: { width, depth, }, options, })
  } else {
    None
  }
  {
    name: identifier(m, path),
    asset: str(m, "asset", path),
    pose: pose(m, path),
    patch: params(m, "override", path),
    layout,
    seed: if m.contains("seed") {
      Some(seed(m, path))
    } else {
      None
    },
    path,
  }
}

///|
fn split_group(
  children : Array[Child],
  config : Obj,
  path : String,
) -> (Obj, Obj) raise {
  let common = config.copy()
  common.remove("rules")
  let overrides = params(config, "rules", path)
  for name, j in overrides {
    let at = path + ".rules." + name
    guard children.iter().find_first(c => c.name == name) is Some(child) &&
      child.layout is Some(layout) else {
      raise @forge.Invalid(at + ": expected a named rule child")
    }
    ignore(layout.rule.resolve(merge(layout.options, obj(j, at, "")), at))
  }
  (common, overrides)
}

///|
/// Nested layout parameters merge by child ID, then by parameter.
fn overlay(base : Obj, patch : Obj) -> Obj {
  let result = merge(base, patch)
  if base.get("rules") is Some(Object(a)) &&
    patch.get("rules") is Some(Object(b)) {
    let rules = a.copy()
    for key, j in b {
      rules[key] = match (a.get(key), j) {
        (Some(Object(old)), Object(new_values)) =>
          Json::object(merge(old, new_values))
        _ => j
      }
    }
    result["rules"] = Json::object(rules)
  }
  result
}

///|
fn Scene::expand_child(
  self : Scene,
  child : Child,
  parent : Node?,
  anchor : @forge.Vec,
  inherited : Obj,
  options : Obj,
  seed : Int32,
) -> Unit raise {
  let path = child.path
  self.calls += 1
  if self.calls > 40000 {
    raise @forge.Invalid(path + ": child expansion budget exceeded")
  }
  let id = match parent {
    Some(n) => n.id + "/" + child.name
    None => child.name
  }
  let t = {
    ..child.pose,
    position: child.pose.position.plus(anchor.times(-1)),
  }
  let branch = if parent is None ||
    child.layout is Some(_) ||
    child.seed is Some(_) {
    @forge.derive_seed(seed, id + "#" + child.seed.unwrap_or(0).to_string())
  } else {
    seed
  }
  let patch = overlay(child.patch, inherited)
  guard child.layout is Some(layout) else {
    self.place(id, child.asset, t, parent, branch, patch, path)
    return
  }
  let asset = asset_at(self.assets, child.asset, path)
  guard layout.rule.algorithm is Rule(run) else {
    raise @forge.Invalid(path + ".rule: expected rule")
  }
  let p = merge(layout.options, options)
  let plan = run(layout.area, asset.bounds, p, branch) catch {
    @forge.Invalid(msg) => raise @forge.Invalid(path + " (" + id + "): " + msg)
    e => raise e
  }
  if plan.placements.length() > 20000 - self.nodes.length() {
    raise @forge.Invalid(path + ": instance budget exceeded")
  }
  if plan.placements.is_empty() {
    self.warnings.push(id + ": no units fit")
  }
  for note in plan.warnings {
    self.warnings.push(id + ": " + note)
  }
  for item in plan.placements {
    if item.key == "" || item.key.contains("/") {
      raise @forge.Invalid(path + ": invalid placement key")
    }
    let pose = t.compose(item.pose)
    if parent is Some(n) &&
      asset.bounds.size is Some(s) &&
      asset_at(self.assets, n.asset, path).bounds.size is Some(box) &&
      !fits_box(pose, s, box) {
      raise @forge.Invalid(
        path + ": " + id + "/" + item.key + " exceeds group size",
      )
    }
    self.place(
      id + "/" + item.key,
      child.asset,
      pose,
      parent,
      branch,
      patch,
      path,
    )
  }
}
