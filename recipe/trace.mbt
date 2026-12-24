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
  for item in arr(doc, "scene", "recipe") {
    if item is Object(m) &&
      m.get("id") is Some(String(key)) &&
      (key == top.id || top.id.has_prefix(key + "/")) {
      placement = item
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
