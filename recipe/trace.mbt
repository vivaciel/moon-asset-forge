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
  let doc = obj(recipe_source(raw), "recipe", "")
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

///|
/// Replay the author's plan, not the materialized copy. Resolve the complete
/// path (including children) before explaining the original top-level call.
pub fn Project::trace_plan(
  self : Project,
  input : Json,
  id : String,
  book : @forge.Catalog,
) -> Json raise {
  let plan = self.world_plan(input, book)
  guard id.split("/").take(2).collect() is [batch, key] else {
    raise @forge.Invalid("trace expects a full path including the slot key")
  }
  let root = Json::string(batch.to_owned() + "/" + key.to_owned())
  for slot in plan.slots {
    guard slot is Object(row) && row.get("id") == Some(root) else { continue }
    let zone = World::new(plan.world).zone(str(row, "zone", "slot"))
    let scene = zone.build(self.expand(plan.recipes[zone.file]), book)
    let trace = obj(scene.explain(id, input, book), id, "")
    let result : Obj = {
      "id": id,
      "slot": slot,
      "placement": trace["placement"],
      "refs": trace["refs"],
      "owner": trace["owner"],
      "implementation": trace["implementation"],
      "geometry": false,
      "scope": "plan",
    }
    if row.get("follow") is Some(String(leader)) {
      let parent = leader + "/" + key.to_owned()
      result["leader"] = obj(scene.explain(parent, input, book), parent, "")["placement"]
    }
    if input is Object(source) && source.get("moves") is Some(Array(moves)) {
      let leader = if row.get("follow") is Some(String(name)) {
        name
      } else {
        batch.to_owned()
      }
      for change in moves {
        if change is Object(m) &&
          m.get("id") == Some(Json::string(leader + "/" + key.to_owned())) {
          result["move"] = change
        }
      }
    }
    return Json::object(result)
  }
  if plan.land is Some(_) {
    let calls = arr(obj(input, "plan", ""), "scene", "plan")
    let mut leader = batch.to_owned()
    for call in calls {
      if call is Object(m) &&
        m.get("id") == Some(Json::string(leader)) &&
        m.get("follow") is Some(String(name)) {
        leader = name
        break
      }
    }
    raise @forge.Invalid(
      id +
      ": no such slot in plan; inspect land PLAN --id " +
      leader +
      "/" +
      key.to_owned(),
    )
  }
  raise @forge.Invalid(id + ": no such slot in plan")
}
