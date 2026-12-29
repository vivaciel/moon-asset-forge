///|
/// The outputs can be passed directly to build() and Scene::pack(style~).
pub struct StyleResult {
  input : Json
  recipe : Json
  style : Json
  report : Json
}

///|
pub struct StyledWorld {
  world : Json
  zones : Map[String, StyleResult]
}

///|
priv struct StylePlan {
  changes : Array[Json]
  protected_edits : Array[String]
  origins : Map[String, Obj]
  kept : Obj
  bindings : Obj
  paths : Obj
  material_from : Obj
}

///|
fn StyleCard::plan(
  self : StyleCard,
  scene : Scene,
  rules : StyleRules,
  base : Obj,
  zone : String?,
) -> StylePlan raise {
  let materials = params(base, "materials", "base").copy()
  let paths = params(base, "paths", "base").copy()
  let bindings = base.copy()
  let plan : StylePlan = {
    changes: [],
    protected_edits: [],
    origins: Map([]),
    kept: Map([]),
    bindings,
    paths,
    material_from: Map([]),
  }
  for n in scene.nodes {
    let target : StyleTarget = {
      zone,
      id: n.id,
      asset: n.asset,
      seed: n.seed,
      source: scene.node_source(n),
      slot: match n.part {
        Some(p) => p.slot
        None => None
      },
      params: n.config.copy(),
    }
    // Keep is an explicit veto for the whole branch, independent of order.
    let matched = self.layers.filter(l => l.matches(target))
    if n.parent is Some(p) && plan.kept.get(p) is Some(reason) {
      plan.kept[n.id] = reason
    }
    for layer in matched {
      layer.hits += 1
      if layer.keep {
        plan.kept[n.id] = Json::string(layer.path)
      }
    }
    let origin : Obj = Map([])
    let manual = scene.overrides.get_or_default(n.id, Map([]))
    for key, _ in manual {
      origin[key] = "edits"
    }
    plan.origins[n.id] = origin
    if plan.kept.contains(n.id) || matched.is_empty() {
      continue
    }
    let patch : Obj = Map([])
    let mut blocked = false
    let binding = params(paths, n.id, "base.paths").copy()
    let locked = binding.contains("material")
    for layer in matched {
      let (computed, material) = layer.run(rules, target)
      for key, v in computed {
        if !manual.contains(key) {
          patch[key] = v
          target.params[key] = v
          origin[key] = Json::string(layer.path)
        } else {
          blocked = true
        }
      }
      if material is Some(name) && !locked {
        if name != "default" &&
          !self.materials.contains(name) &&
          !materials.contains(name) {
          raise @forge.Invalid(
            layer.path +
            " " +
            n.id +
            ": missing material " +
            name +
            ", define in card.materials or --base",
          )
        }
        binding["material"] = Json::string(name)
        plan.material_from[n.id] = Json::string(layer.path)
      }
    }
    // Count the instance once even when multiple layers target its edited field.
    if blocked {
      plan.protected_edits.push(n.id)
    }
    if !patch.is_empty() {
      plan.changes.push({
        "id": n.id,
        "asset": n.asset,
        "params": Json::object(patch),
      })
    }
    if plan.material_from.contains(n.id) {
      let name = str(binding, "material", n.id)
      if self.materials.get(name) is Some(value) {
        if materials.get(name) is Some(prev) && prev != value {
          raise @forge.Invalid(
            "material " +
            name +
            ": conflicting base definition, choose a new name",
          )
        }
        materials[name] = value
        bindings["materials"] = Json::object(materials)
      }
      paths[n.id] = Json::object(binding)
      bindings["paths"] = Json::object(paths)
    }
  }
  plan
}

///|
/// Let the pack binder resolve provenance too, including inheritance, hidden
/// descendants and external replacements. No second precedence table.
fn StylePlan::material_origins(self : StylePlan, scene : Scene) -> Obj raise {
  let tagged : Obj = Map([])
  let labels : Obj = Map([])
  let names : Obj = Map([])
  for kind in ["sources", "slots", "assets", "paths"] {
    let entries : Obj = Map([])
    for name, raw in params(self.bindings, kind, "style") {
      let binding = obj(raw, name, "").copy()
      if binding.contains("material") {
        let label = if kind == "paths" && self.material_from.contains(name) {
          str(self.material_from, name, "style")
        } else {
          "base." + kind + "." + name
        }
        let index = "m" + labels.length().to_string()
        labels[index] = Json::empty_object()
        names[index] = Json::string(label)
        binding["material"] = Json::string(index)
      }
      entries[name] = Json::object(binding)
    }
    tagged[kind] = Json::object(entries)
  }
  tagged["materials"] = Json::object(labels)
  let resolved = scene.material_rows(Json::object(tagged))
  for _, entry in resolved {
    if entry is Object(row) &&
      row.get("material") is Some(String(key)) &&
      names.contains(key) {
      row["material"] = names[key]
    }
  }
  resolved
}

///|
fn StylePlan::check(
  self : StylePlan,
  before : Scene,
  after : Scene,
  base : Obj,
  book : @forge.Catalog,
  allow_overlap : Bool,
) -> Json raise {
  let old : Map[String, Node] = Map([])
  let next : Map[String, Node] = Map([])
  for n in before.nodes {
    old[n.id] = n
  }
  for n in after.nodes {
    next[n.id] = n
  }
  for n in before.nodes {
    guard next.get(n.id) is Some(fresh) &&
      n.asset == fresh.asset &&
      before.node_source(n) == after.node_source(fresh) &&
      n.part.map(p => (p.slot, p.external)) ==
      fresh.part.map(p => (p.slot, p.external)) &&
      n.parent == fresh.parent &&
      n.seed == fresh.seed &&
      before.mounts.get(n.id) == after.mounts.get(n.id) else {
      raise @forge.Invalid(
        n.id +
        ": style target disappeared or identity changed, unapplied. Check find --id",
      )
    }
    for key, _ in before.overrides.get_or_default(n.id, Map([])) {
      if n.config.get(key) != fresh.config.get(key) {
        raise @forge.Invalid(n.id + "." + key + ": unapplied manual edit")
      }
    }
    if self.kept.contains(n.id) &&
      (
        n.world != fresh.world ||
        n.pose != fresh.pose ||
        n.config != fresh.config ||
        !same_bounds(n.bounds, fresh.bounds) ||
        n.part.map(p => p.sockets) != fresh.part.map(p => p.sockets) ||
        !same_local_geometry(n, fresh)
      ) {
      raise @forge.Invalid(n.id + ": keep conflicts with an indirect change")
    }
    // A mounted part may follow its host. Compare the actual local volumes
    // against every enclosing part, preserving unchanged legacy overhangs.
    let mut parent = fresh.parent
    while parent is Some(key) {
      let a = old[key]
      let b = next[key]
      let relative = b.world.inverse().compose(fresh.world)
      if (b.bounds.size is Some(_) || b.bounds.radius is Some(_)) &&
        (
          !same_bounds(n.bounds, fresh.bounds) ||
          !same_bounds(a.bounds, b.bounds) ||
          n.world != fresh.world ||
          a.world != b.world
        ) &&
        !fits_replacement(relative, fresh, b.bounds) {
        raise @forge.Invalid(
          n.id +
          ": exceeds parent " +
          key +
          ", footprint " +
          dimensions(fresh.bounds).stringify() +
          ", available " +
          dimensions(b.bounds).stringify(),
        )
      }
      parent = b.parent
    }
  }
  if !allow_overlap {
    check_style_clearance(before, next)
  }
  let prior = before.material_rows(Json::object(base))
  let mut bound = after.material_rows(Json::object(self.bindings))
  // A new binding on an ancestor could otherwise recolor a protected child.
  let mut restore = false
  for id, reason in self.kept {
    if prior[id] != bound[id] &&
      prior[id] is Object(prev) &&
      prev.get("material") is Some(mat) {
      let binding = params(self.paths, id, "paths").copy()
      binding["material"] = mat
      self.paths[id] = Json::object(binding)
      self.material_from[id] = reason
      restore = true
    }
  }
  if restore {
    self.bindings["paths"] = Json::object(self.paths)
    bound = after.material_rows(Json::object(self.bindings))
  }
  let origins = self.material_origins(after)
  let records : Obj = Map([])
  let sources : Obj = Map([])
  let moved = []
  let changed = []
  for n in after.nodes {
    guard old.get(n.id) is Some(previous) else {
      raise @forge.Invalid(
        n.id + ": new identity, rebuild the source before styling",
      )
    }
    if self.kept.contains(n.id) && prior[n.id] != bound[n.id] {
      raise @forge.Invalid(n.id + ": keep material conflict")
    }
    if n.world != previous.world {
      moved.push(n.id)
    }
    if n.config != previous.config || bound[n.id] != prior[n.id] {
      changed.push(n.id)
    }
    let from = self.origins[n.id]
    for key, v in n.config {
      if !from.contains(key) {
        from[key] = if previous.config.get(key) == Some(v) {
          "input"
        } else {
          "generated"
        }
      }
    }
    let binding = obj(bound[n.id], n.id, "")
    let source = after.node_source(n)
    if !sources.contains(source) {
      sources[source] = code_location(book, source)
    }
    records[n.id] = {
      "asset": n.asset,
      "source": source,
      "parent": n.parent.map(Json::string).unwrap_or(Json::null()),
      "mount": value(after.mounts, n.id),
      "params": Json::object(n.config),
      "paramsFrom": Json::object(from),
      "material": value(binding, "material"),
      "materialFrom": value(obj(origins[n.id], n.id, ""), "material"),
      "keep": value(self.kept, n.id),
    }
  }
  {
    "instances": Json::object(records),
    "sources": Json::object(sources),
    "changed": changed,
    "protectedEdits": self.protected_edits,
    "moved": moved,
    "warnings": after.warnings,
    "allowOverlap": allow_overlap,
  }
}

///|
fn StyleRules::apply_one(
  self : StyleRules,
  card : StyleCard,
  input : Json,
  book : @forge.Catalog,
  base : Json,
  zone : Zone?,
) -> StyleResult raise {
  fn rebuild(data : Json) -> Scene raise {
    let scene = build(data, book)
    if zone is Some(z) {
      z.check_bounds(scene)
    }
    scene
  }
  let before = rebuild(input)
  let options = obj(base, "base", "materials sources slots assets paths")
  let plan = card.plan(before, self, options, zone.map(z => z.id))
  let result = if plan.changes.is_empty() {
    input
  } else {
    merge_edits(input, plan.changes)
  }
  let after = if plan.changes.is_empty() { before } else { rebuild(result) }
  let report = plan.check(before, after, options, book, card.allow_overlap)
  { input, recipe: result, style: Json::object(plan.bindings), report, }
}

///|
/// Pass the expanded input to keep every output independent of the project.
pub fn StyleRules::apply(
  self : StyleRules,
  card : Json,
  input : Json,
  book : @forge.Catalog,
  base~ : Json = Json::empty_object(),
) -> StyleResult raise {
  let spec = style_card(card)
  ignore(self.dependencies(spec, book))
  let output = self.apply_one(spec, input, book, base, None)
  spec.finish()
  output
}

///|
/// Load each expanded template once. Zone-local recipes inherit the resolved
/// seed, edits and refinements exactly once, also when built independently.
pub fn StyleRules::apply_world(
  self : StyleRules,
  card : Json,
  input : Json,
  book : @forge.Catalog,
  load : (String) -> Json raise,
  base~ : Json = Json::empty_object(),
) -> StyledWorld raise {
  let spec = style_card(card)
  ignore(self.dependencies(spec, book))
  let world = World::new(input)
  let manifest = obj(input, "world", "").copy()
  let zones = arr(manifest, "zones", "world").copy()
  let templates : Obj = Map([])
  let results = Map([])
  for i, z in world.zones {
    if !templates.contains(z.file) {
      templates[z.file] = load(z.file)
    }
    let doc = z.materialize(templates[z.file])
    doc["seedScope"] = "shared"
    results[z.id] = self.apply_one(spec, Json::object(doc), book, base, Some(z)) catch {
      @forge.Invalid(msg) => raise @forge.Invalid(z.id + "/" + msg)
      e => raise e
    }
    let copy = obj(zones[i], z.id, "").copy()
    copy["recipe"] = Json::string(z.id + "/result.json")
    copy.remove("edits")
    copy.remove("refine")
    zones[i] = Json::object(copy)
  }
  spec.finish()
  manifest["zones"] = Json::array(zones)
  { world: Json::object(manifest), zones: results, }
}
