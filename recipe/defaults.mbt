///|
/// A definition may own relative patches for recipe and SDK descendants.
/// Keep them separate from the author's sparse, absolute instance edits.
fn read_defaults(raw : Obj, path : String) -> Map[String, Edit] raise {
  let result : Map[String, Edit] = Map([])
  for key, item in params(raw, "childDefaults", path) {
    let at = path + ".childDefaults." + key
    ignore(relative_key("unit", "unit/" + key))
    let row = obj(item, at, "asset params")
    result[key] = {
      asset: str(row, "asset", at),
      params: params(row, "params", at),
      path: at,
    }
  }
  result
}

///|
/// Reuse the strict edit consumers. Outer defaults override inner ones,
/// instance edits win last. Never let an unconsumed key escape the call.
fn Scene::begin_defaults(
  self : Scene,
  id : String,
  name : String,
) -> Unit raise {
  guard self.defaults.get(name) is Some(items) else { return }
  if items.length() > 20000 - self.nodes.length() {
    raise @forge.Invalid(id + ": child defaults exceed instance budget")
  }
  for key, base in items {
    let target = id + "/" + key
    self.edits[target] = match self.edits.get(target) {
      None => base
      Some(edit) => {
        if edit.asset != base.asset {
          raise @forge.Invalid(edit.path + ".asset: target changed " + target)
        }
        { ..edit, params: overlay(base.params, edit.params), }
      }
    }
  }
}

///|
fn Scene::end_defaults(self : Scene, id : String, name : String) -> Unit raise {
  guard self.defaults.get(name) is Some(items) else { return }
  for key, base in items {
    if self.edits.contains(id + "/" + key) {
      raise @forge.Invalid(
        base.path + ": stale child default " + id + "/" + key,
      )
    }
  }
}

///|
fn put_default(
  children : Obj,
  key : String,
  asset : String,
  patch : Obj,
) -> Unit raise {
  let prev = params(children, key, "childDefaults")
  children[key] = {
    "asset": asset,
    "params": Json::object(overlay(params(prev, "params", key), patch)),
  }
}

///|
/// A recipe child remains an independent replay root. Retain only defaults
/// applied from outside its branch, including ones targeting SDK children.
fn Scene::project_defaults(
  self : Scene,
  owner : Node,
  branch : Map[String, Node],
  patch : Obj,
) -> (Obj, Map[String, Edit]) raise {
  let mut root = patch
  let children : Map[String, Edit] = Map([])
  if self.defaults.is_empty() {
    return (root, children)
  }
  let mut cursor = owner
  while cursor.parent is Some(parent) {
    cursor = self.node(parent)
    guard self.defaults.get(cursor.asset) is Some(items) else { continue }
    for key, edit in items {
      let target = cursor.id + "/" + key
      if !branch.contains(target) {
        continue
      }
      if target == owner.id {
        root = overlay(root, edit.params)
      } else {
        let rel = relative_key(owner.id, target)
        children[rel] = match children.get(rel) {
          None => edit
          Some(inner) => { ..edit, params: overlay(inner.params, edit.params), }
        }
      }
    }
  }
  (root, children)
}
