///|
/// Adapt a self-contained V1 scene after its own overrides, seed and
/// placement rules have run. Keep its hierarchy and require each attached
/// leaf to stay in its original envelope. Do not bake any triangles.
pub fn legacy_parts(
  c : @forge.Call,
  data : Json,
  frame~ : @forge.Transform = @forge.at(0, 0, 0),
) -> Array[@forge.Part] raise {
  let doc = obj(data, c.path, "").copy()
  doc["seed"] = Json::number(
    @forge.derive_seed(c.seed, seed(doc, c.path).to_string()).to_double(),
  )
  let scene = build(Json::object(doc), c.legacy_catalog())
  for message in scene.warnings {
    c.warn(message)
  }
  let grouped : Map[String, Array[Node]] = Map([])
  for n in scene.nodes {
    let parent = n.parent.unwrap_or("")
    if !grouped.contains(parent) {
      grouped[parent] = []
    }
    grouped[parent].push(n)
  }
  fn visit(parent : @forge.Call, key : String) -> Array[@forge.Part] raise {
    let items = []
    for n in grouped.get_or_default(key, []) {
      let name = if key == "" {
        n.id
      } else {
        n.id.strip_prefix(key + "/").unwrap().to_owned()
      }
      let a = asset_at(scene.assets, n.asset, n.id)
      let (entry, args) = match a.kind {
        Built(e, _) => (e, n.config)
        Group(_, _) | External(_, _) => {
          let entry : @forge.Entry = {
            id: c.source + "/" + n.asset,
            purpose: "embedded definition",
            tags: [],
            contract: "static",
            fields: Map([]),
            algorithm: Component("recipe/legacy.mbt", (ctx, _) => {
              if a.kind is External(resource, version) {
                ctx.part(a.bounds, external=(resource, version))
              } else {
                ctx.part(a.bounds, children=visit(ctx, n.id))
              }
            }),
          }
          (entry, Map([]))
        }
      }
      let part = parent.adopt(name, entry, args)
      let expected = match n.part {
        Some(p) => p.bounds
        None => a.bounds
      }
      part.bounds.check_slot(expected, part.path)
      let pose = if key == "" { frame.compose(n.pose) } else { n.pose }
      items.push(part.place(pose))
    }
    items
  }
  visit(c, "")
}
