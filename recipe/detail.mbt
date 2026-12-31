///|
pub struct DetailResult {
  pack : Pack
  report : Json
}

///|
priv struct DetailPlan {
  allowed : Map[String, Obj]
  edits : Array[Json]
  hidden : Map[String, Bool]
  preserved : Array[Json]
  hidden_edits : Array[String]
  unused : Array[String]
}

///|
fn detail_target(
  n : Node,
  source : String,
  entry : @forge.Entry?,
  edited : Obj,
) -> DetailTarget {
  let counts = Map([])
  if entry is Some(e) {
    for key, f in e.fields {
      if f.kind is Count(_, _) &&
        detail_control(key, f) &&
        n.config.get(key) is Some(Number(v, ..)) {
        counts[key] = v.to_int()
      }
    }
  }
  {
    id: n.id,
    asset: n.asset,
    source,
    slot: match n.part {
      Some(p) => p.slot
      None => None
    },
    seed: n.seed,
    world: n.world,
    bounds: n.bounds,
    counts,
    edited: edited.keys().collect(),
  }
}

///|
fn Scene::plan_detail(
  self : Scene,
  policy : DetailPolicy,
  book : @forge.Catalog,
  style : Json,
  far : Bool,
  choose : ((DetailTarget) -> Json raise)?,
) -> DetailPlan raise {
  let plan : DetailPlan = {
    allowed: Map([]),
    edits: [],
    hidden: Map([]),
    preserved: [],
    hidden_edits: [],
    unused: [],
  }
  let styles = params(obj(style, "style", ""), "paths", "style")
  let sources = policy.sources.copy()
  let assets = policy.assets.copy()
  let paths = policy.paths.copy()
  for source, action in sources {
    guard book.get(source) is Some(e) else {
      raise @forge.Invalid(
        "policy.sources: missing " +
        source +
        ", register the exact version in project/catalog.mbt and rebuild",
      )
    }
    detail_fields(action, Some(e), "policy.sources." + source)
  }
  for n in self.nodes {
    let source = self.node_source(n)
    let entry = book.get(source)
    let by_asset = policy.assets.get(n.asset)
    let by_path = policy.paths.get(n.id)
    if by_asset is Some(action) {
      detail_fields(action, entry, "policy.assets." + n.asset)
      assets.remove(n.asset)
    }
    if by_path is Some(action) {
      detail_fields(action, entry, "policy.paths." + n.id)
      paths.remove(n.id)
    }
    sources.remove(source)
    guard far else { continue }
    let edited = self.overrides.get_or_default(n.id, Map([]))
    let rules = [policy.sources.get(source), by_asset, by_path]
    if choose is Some(f) {
      let v = f(detail_target(n, source, entry, edited))
      if v != Json::empty_object() {
        let action = detail_action(v, n.id)
        detail_fields(action, entry, n.id)
        rules.push(Some(action))
      }
    }
    let mut caps : Obj = Map([])
    let mut hide = false
    let mut exact = false
    let mut keep = false
    for i, rule in rules {
      guard rule is Some(action) else { continue }
      if action.keep {
        caps = Map([])
        hide = false
        keep = true
      } else {
        for key, v in action.caps {
          caps[key] = v
        }
        if action.hide is Some(value) {
          hide = value
          exact = i >= 2
        }
      }
    }
    if hide {
      let drawable = match n.part {
        Some(part) => part.draw is Some(_)
        None => self.assets[n.asset].kind is Built(_, _)
      }
      if !drawable {
        raise @forge.Invalid(
          n.id + ": hide requires a local mesh, select its drawable children",
        )
      }
      let exception = self.overrides.contains(n.id) ||
        styles.contains(n.id) ||
        self.refinements.original.contains(n.id)
      if exception && !exact {
        plan.preserved.push({ "id": n.id, "field": "hide" })
      } else {
        plan.hidden[n.id] = true
        if exception {
          plan.hidden_edits.push(n.id)
        }
      }
    }
    let patch : Obj = Map([])
    for field, cap in caps {
      guard n.config.get(field) is Some(Number(v, ..)) &&
        cap is Number(limit, ..) else {
        raise @forge.Invalid(n.id + ": missing count " + field)
      }
      if limit < v {
        if edited.contains(field) {
          plan.preserved.push({ "id": n.id, "field": field })
        } else {
          patch[field] = cap
        }
      }
    }
    // An SDK parent may forward its lower segment count. Pin a kept
    // child's already-resolved value in the same sparse replay, without
    // copying unrelated parameters or guessing the parent's defaults.
    let inherited = plan.allowed.get_or_default(n.parent.unwrap_or(""), Map([]))
    if keep && entry is Some(e) {
      for key, cap in inherited {
        if !patch.contains(key) &&
          !edited.contains(key) &&
          e.fields.get(key) is Some(f) &&
          detail_control(key, f) &&
          n.config.get(key) is Some(value) &&
          value != cap {
          patch[key] = value
        }
      }
    }
    if !patch.is_empty() {
      plan.allowed[n.id] = merge(inherited, patch)
      plan.edits.push({
        "id": n.id,
        "asset": n.asset,
        "params": Json::object(patch),
      })
    } else if !inherited.is_empty() {
      plan.allowed[n.id] = inherited
    }
  }
  for id, _ in paths {
    raise @forge.Invalid(
      "policy.paths: stale target " + id + ", check forge find",
    )
  }
  for name, _ in assets {
    raise @forge.Invalid(
      "policy.assets: no matching instance for " + name + ", check forge find",
    )
  }
  for name, _ in sources {
    plan.unused.push(name)
  }
  plan
}

///|
/// Rebuild from sparse edits, then check the actual result. A parent can
/// pass a lower Count on to its children under the same field name. Never
/// let this authorize unrelated fields, changes of identity or new poses.
fn Scene::check_detail(
  self : Scene,
  next : Scene,
  plan : DetailPlan,
  book : @forge.Catalog,
) -> Unit raise {
  for i, n in self.nodes {
    guard next.nodes.get(i) is Some(m) &&
      n.id == m.id &&
      n.asset == m.asset &&
      n.parent == m.parent &&
      self.node_source(n) == next.node_source(m) &&
      n.seed == m.seed &&
      self.refinements.original.get(n.id) == next.refinements.original.get(m.id) else {
      raise @forge.Invalid(n.id + ": detail changed instance identity or order")
    }
    if n.pose != m.pose ||
      n.world != m.world ||
      !same_bounds(n.bounds, m.bounds) ||
      n.part.map(p => p.sockets) != m.part.map(p => p.sockets) ||
      self.mounts.get(n.id) != next.mounts.get(m.id) {
      raise @forge.Invalid(
        n.id + ": detail changed placement, footprint or socket",
      )
    }
    if n.part.map(p => (p.slot, p.external, p.draw is Some(_))) !=
      m.part.map(p => (p.slot, p.external, p.draw is Some(_))) {
      raise @forge.Invalid(n.id + ": detail changed slot, external or drawable")
    }
    if n.config == m.config {
      continue
    }
    guard n.config.length() == m.config.length() else {
      raise @forge.Invalid(n.id + ": detail changed parameter keys")
    }
    for key, v in m.config {
      if n.config.get(key) == Some(v) {
        continue
      }
      guard plan.allowed.get(n.id) is Some(caps) &&
        caps.get(key) == Some(v) &&
        v is Number(limit, ..) &&
        n.config.get(key) is Some(Number(old, ..)) &&
        old > limit &&
        book.get(self.node_source(n)) is Some(e) &&
        e.fields.get(key) is Some(f) &&
        detail_control(key, f) &&
        !(self.overrides.get(n.id) is Some(edits) && edits.contains(key)) else {
        raise @forge.Invalid(
          n.id + ": detail changed protected or unrelated parameter " + key,
        )
      }
    }
  }
  if next.count() > self.count() {
    raise @forge.Invalid(
      next.nodes[self.count()].id + ": detail added an instance",
    )
  }
}

///|
/// The mesh JSON is numeric ASCII. Only the manifest can include Unicode
/// names. Count exactly the bytes used by the compact pack writer.
fn detail_bytes(pack : Pack) -> Int32 {
  let mut bytes = 0
  for _, text in pack.meshes {
    bytes += text.length()
  }
  for c in pack.manifest.stringify(escape_slash=false) {
    let n = c.to_int()
    bytes += if n <= 0x7F {
      1
    } else if n <= 0x7FF {
      2
    } else if n <= 0xFFFF {
      3
    } else {
      4
    }
  }
  bytes
}

///|
/// Export a fully resolved recipe at the requested level. The optional
/// author rule returns a sparse action for a single far-level instance.
/// The original data, including edits and refine, is never rewritten.
pub fn detail_pack(
  data : Json,
  book : @forge.Catalog,
  policy : Json,
  level~ : String = "near",
  style~ : Json = Json::empty_object(),
  choose? : (DetailTarget) -> Json raise,
) -> DetailResult raise {
  if level != "near" && level != "far" {
    raise @forge.Invalid("detail level: expected near or far")
  }
  let spec = detail_policy(policy)
  let base = build(data, book)
  fn generate(selected : String, reason : String) -> DetailResult raise {
    let plan = base.plan_detail(spec, book, style, selected == "far", choose)
    let scene = if plan.edits.is_empty() {
      base
    } else {
      let next = build(merge_edits(data, plan.edits), book)
      base.check_detail(next, plan, book)
      next
    }
    let (pack, vertices, triangles) = scene.pack_visible(
      style,
      None,
      plan.hidden,
    )
    let cost : Map[String, Int32] = {
      "triangles": triangles,
      "vertices": vertices,
      "prototypes": pack.meshes.length(),
      "bytes": detail_bytes(pack),
      "instances": scene.count(),
      "encoded": pack.encoded,
      "reused": pack.reused,
    }
    let violations = []
    for key, limit in spec.budget {
      if cost[key] > limit {
        violations.push(
          key + " " + cost[key].to_string() + " > " + limit.to_string(),
        )
      }
    }
    if !violations.is_empty() {
      raise PackLimit(violations.join(", "))
    }
    let report : Json = {
      "requested": level,
      "level": selected,
      "downgraded": selected != level,
      "reason": reason,
      "policy": policy,
      "custom": choose is Some(_),
      "cost": cost,
      "scope": "local geometry, compact pack.json and distinct mesh files",
      "edits": base.overrides.length(),
      "changes": plan.edits,
      "hidden": plan.hidden.keys().collect(),
      "protected": plan.preserved,
      "hiddenEdits": plan.hidden_edits,
      "unusedSources": plan.unused,
      "warnings": scene.warnings,
    }
    { pack, report, }
  }
  generate(level, "") catch {
    PackLimit(msg) => {
      let failure = level + " budget exceeded: " + msg
      if level != "near" || !spec.retry {
        raise @forge.Invalid(failure)
      }
      generate("far", failure) catch {
        PackLimit(reason) =>
          raise @forge.Invalid(failure + ", far budget exceeded: " + reason)
        err => raise err
      }
    }
    err => raise err
  }
}
