///|
/// A look-up only. Keep authoring metadata out of layout and mesh output.
fn code_location(book : @forge.Catalog, source : String) -> Json {
  guard book.get(source) is Some(entry) else { return Json::null() }
  match entry.algorithm {
    Component(path, _) | Spatial(path, _, _) => Json::string(path)
    Generator(_, _) | Rule(_) =>
      { "searchLiteral": source, "in": ["library", "project"] }
  }
}

///|
pub fn Scene::explain(
  self : Scene,
  id : String,
  raw : Json,
  book : @forge.Catalog,
) -> Json raise {
  let n = self.node(id)
  let mut owner = n
  let mut top = n
  while top.parent is Some(parent) {
    top = self.node(parent)
    if owner.invocation is None {
      owner = top
    }
  }
  guard top.invocation is Some(call) else {
    raise @forge.Invalid(id + ": explain requires the original scene")
  }
  let draft = self.refinements.original.get_or_default(top.id, top.asset)
  let proxy = asset_at(self.assets, draft, id)
  let slot = match self.refinements.slots.get(top.id) {
    Some(b) => b
    None => call.reserve.unwrap_or(proxy.bounds)
  }
  let doc = obj(raw, "recipe", "")
  let refs : Obj = Map([])
  for item in arr(doc, "assets", "recipe") {
    if item is Object(m) &&
      m.get("id") is Some(String(key)) &&
      (key == top.asset || key == owner.asset || key == draft) &&
      m.get("ref") is Some(link) {
      refs[key] = link
    }
  }
  let mut placement = Json::null()
  let scene = arr(doc, "scene", "recipe")
  let batch = self.batches.get_or_default(top.id, top.id)
  for item in scene {
    if item is Object(m) && m.get("id") == Some(Json::string(batch)) {
      placement = item
      // Return the relevant input pose, never the whole external plan.
      let input = match m.get("follow") {
        Some(String(source)) =>
          scene
          .iter()
          .find_first(r => {
            r is Object(row) && row.get("id") == Some(Json::string(source))
          })
        _ => Some(item)
      }
      if input is Some(Object(source)) &&
        source.get("slots") is Some(Array(slots)) {
        let summary = m.copy()
        summary.remove("slots")
        summary["slotCount"] = Json::number(slots.length().to_double())
        for slot in slots {
          if slot is Object(row) &&
            row.get("key") is Some(String(key)) &&
            top.id == batch + "/" + key {
            summary["slot"] = slot
            break
          }
        }
        placement = Json::object(summary)
      }
      break
    }
  }
  let overrides = []
  for key, _ in self.branch(id) {
    if self.overrides.contains(key) {
      overrides.push(key)
    }
  }
  {
    "implementation": code_location(book, self.node_source(n)),
    "owner": owner.id,
    "ownerSource": self.node_source(owner),
    "ownerImplementation": code_location(book, self.node_source(owner)),
    "placement": placement,
    "refs": Json::object(refs),
    "swapRoot": top.id,
    "using": top.asset,
    "draft": draft,
    "topImplementation": code_location(book, self.node_source(top)),
    "swapLimit": dimensions(slot),
    "overrideIds": overrides,
    "extend": "docs/authoring.md",
  }
}
