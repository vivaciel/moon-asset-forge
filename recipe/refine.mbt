///|
/// Only a scene placement may be rebound. Descendants retain the usual
/// edit semantics. Keying by the original asset keeps mix draws stable.
priv struct Refinement {
  asset : String
  target : String
  at : @forge.Vec?
  within : RefinementArea?
  path : String
}

///|
/// Test the original anchor in scene (or zone-local) metres. Never feed
/// the size of a replacement back into selection or into the layout rule.
priv struct RefinementArea {
  center : @forge.Vec
  radius : Double
}

///|
fn RefinementArea::contains(self : RefinementArea, p : @forge.Vec) -> Bool {
  let d = p.plus(self.center.times(-1))
  d.x * d.x + d.y * d.y + d.z * d.z <= self.radius * self.radius
}

///|
priv struct Refinements {
  kinds : Map[String, Refinement]
  singles : Map[String, Refinement]
  matched : Map[String, Bool]
  original : Map[String, String]
  slots : Map[String, @forge.Footprint]
}

///|
fn refinements(root : Obj, assets : Map[String, Asset]) -> Refinements raise {
  let plan : Refinements = {
    kinds: Map([]),
    singles: Map([]),
    matched: Map([]),
    original: Map([]),
    slots: Map([]),
  }
  if !root.contains("refine") {
    return plan
  }
  for i, item in arr(root, "refine", "recipe") {
    let path = "refine[\{i}]"
    let row = obj(item, path, "asset use id at within")
    let asset = str(row, "asset", path)
    let target = str(row, "use", path)
    ignore(asset_at(assets, asset, path))
    if !assets.contains(target) {
      raise @forge.Invalid(path + ".use: missing asset " + target)
    }
    let (table, key) = if row.contains("id") {
      if row.contains("within") {
        raise @forge.Invalid(path + ".within: use a separate id exception")
      }
      (plan.singles, str(row, "id", path))
    } else {
      if row.contains("at") {
        raise @forge.Invalid(path + ".at: requires instance id")
      }
      (plan.kinds, asset)
    }
    if table.contains(key) {
      raise @forge.Invalid(path + ": duplicate refinement " + key)
    }
    let at = if row.contains("at") {
      Some(@forge.vector(value(row, "at"), path + ".at", -1.0e12, 1.0e12))
    } else {
      None
    }
    let within : RefinementArea? = if row.get("within") is Some(spec) {
      let p = path + ".within"
      let area = obj(spec, p, "center radius")
      let center = @forge.vector(
        value(area, "center"),
        p + ".center",
        -1.0e12,
        1.0e12,
      )
      let radius = @forge.number(
        value(area, "radius"),
        p + ".radius",
        0.0,
        1.0e12,
      )
      if radius <= 0 {
        raise @forge.Invalid(p + ".radius: expected positive distance")
      }
      Some({ center, radius, })
    } else {
      None
    }
    table[key] = { asset, target, at, within, path, }
  }
  for _, r in plan.kinds {
    if r.asset == r.target {
      raise @forge.Invalid(r.path + ".use: same asset " + r.asset)
    }
  }
  for _, r in plan.singles {
    if r.asset == r.target && !plan.kinds.contains(r.asset) {
      raise @forge.Invalid(r.path + ".use: same asset " + r.asset)
    }
  }
  plan
}

///|
fn Refinements::choose(
  self : Refinements,
  id : String,
  name : String,
  pose : @forge.Transform,
) -> Refinement? raise {
  if self.kinds.contains(name) {
    self.matched[name] = true
  }
  guard self.singles.get(id) is Some(r) else {
    let rule = self.kinds.get(name)
    if rule is Some(r) &&
      r.within is Some(area) &&
      !area.contains(pose.position) {
      return None
    }
    return rule
  }
  if r.asset != name {
    raise @forge.Invalid(r.path + ".asset: target changed " + id)
  }
  if r.at is Some(at) {
    let d = pose.position.plus(at.times(-1))
    if d.x.abs().max(d.y.abs()).max(d.z.abs()) > 1.0e-6 {
      raise @forge.Invalid(
        r.path + ".at: placement moved " + id + ", check find again",
      )
    }
  }
  self.singles.remove(id)
  Some(r)
}

///|
/// Expand after layout has picked the slot. Do not feed detailed dimensions
/// back into the spacing rule or change its random stream.
fn Scene::place(
  self : Scene,
  id : String,
  name : String,
  t : @forge.Transform,
  parent : Node?,
  branch : Int32,
  patch : Obj,
  path : String,
  strict~ : Bool = false,
  reserve? : @forge.Footprint,
) -> Unit raise {
  let replacement = if parent is None {
    self.refinements.choose(id, name, t)
  } else {
    None
  }
  guard replacement is Some(r) && r.target != name else {
    return self.place_asset(
      id,
      name,
      t,
      parent,
      branch,
      patch,
      path,
      strict~,
      reserve?,
    )
  }
  let proxy = asset_at(self.assets, name, path).bounds
  let slot = reserve.unwrap_or(proxy)
  let at = r.path + " (" + id + ", " + name + " -> " + r.target + ")"
  let target = asset_at(self.assets, r.target, path)
  let limit = replacement_limit(target.bounds, proxy, slot, at)
  validate_patch(
    self.assets,
    r.target,
    patch,
    at + ".override",
    Map([]),
    reserve=limit,
  )
  let first = self.nodes.length()
  self.place_asset(
    id,
    r.target,
    t,
    parent,
    branch,
    patch,
    at,
    strict=true,
    reserve=limit,
  )
  let placed = self.nodes[first]
  ignore(replacement_limit(placed.bounds, proxy, slot, at))
  // Check the transformed children too. A static group's declared size
  // alone cannot catch a protruding window after an instance edit.
  let inverse = placed.world.inverse()
  for i in (first + 1)..<self.nodes.length() {
    let child = self.nodes[i]
    let relative = inverse.compose(child.world)
    if !fits_replacement(relative, child, slot) {
      raise @forge.Invalid(
        at +
        ": child exceeds reservation " +
        child.id +
        ", local pose " +
        transform_json(relative).stringify() +
        ", footprint " +
        dimensions(child.bounds).stringify() +
        ", available " +
        dimensions(slot).stringify(),
      )
    }
  }
  self.refinements.original[id] = name
  self.refinements.slots[id] = slot
}

///|
/// Always validate the finished version before showing its draft. An edit
/// belongs to the branch actually hit, never to a similarly named proxy.
fn build_scene(
  data : Json,
  book : @forge.Catalog,
  draft : Bool,
  validate : (Scene) -> Unit raise,
) -> Scene raise {
  let scene = assemble(data, book)
  validate(scene)
  if !draft || scene.refinements.original.is_empty() {
    return scene
  }
  let base = obj(data, "recipe", "").copy()
  base.remove("refine")
  if base.get("edits") is Some(Array([_, ..])) {
    let replaced = scene.refinements.original.copy()
    for n in scene.nodes {
      if n.parent is Some(parent) && replaced.contains(parent) {
        replaced[n.id] = n.asset
      }
    }
    let keep = []
    for edit in arr(base, "edits", "recipe") {
      guard edit is Object(m) && m.get("id") is Some(String(id)) else {
        raise @forge.Invalid("edits: expected id")
      }
      if !replaced.contains(id) {
        keep.push(edit)
      }
    }
    base["edits"] = Json::array(keep)
  }
  let plain = assemble(Json::object(base), book)
  validate(plain)
  plain
}

///|
/// In a rectangular draft, a measured cylinder occupies its enclosing
/// box. Pass an inscribed disc to the old radial slot validator, then
/// recheck the actual instance (including height) after edits.
fn replacement_limit(
  b : @forge.Footprint,
  proxy : @forge.Footprint,
  slot : @forge.Footprint,
  path : String,
) -> @forge.Footprint raise {
  if slot.size is Some(s) && b.radius is Some(r) && b.size is None {
    guard b.cylinder_height is Some(h) else {
      raise @forge.Invalid(
        path + ": rectangular reservation requires cylinder height",
      )
    }
    @forge.footprint(size=@forge.vec(2 * r, h, 2 * r), anchor=b.anchor).check_slot(
      proxy,
      path,
      reserve=slot,
    )
    return @forge.footprint(radius=s.x.min(s.z) / 2, anchor=slot.anchor)
  }
  b.check_slot(proxy, path, reserve=slot)
  slot
}

///|
fn fits_replacement(
  t : @forge.Transform,
  n : Node,
  slot : @forge.Footprint,
) -> Bool raise {
  let b = n.bounds
  t.validate(n.id)
  if b.size is None && b.radius is None {
    return n.part is Some(p) && p.draw is None && p.external is None
  }
  if slot.size is Some(s) {
    if b.size is Some(box) {
      return fits_box(t, box, s)
    }
    guard b.radius is Some(r) && b.cylinder_height is Some(h) else {
      raise @forge.Invalid(
        n.id + ": rectangular reservation requires cylinder height",
      )
    }
    return cylinder_inside(t, r, h, p => {
      p.x.abs() <= s.x / 2 + 1.0e-8 &&
      p.z.abs() <= s.z / 2 + 1.0e-8 &&
      p.y >= -1.0e-8 &&
      p.y <= s.y + 1.0e-8
    })
  }
  // A radial slot has no ceiling. Account for tilted axes at both ends.
  guard slot.radius is Some(limit) else { return false }
  fn inside_disc(p : @forge.Vec, r : Double) -> Bool {
    (p.x * p.x + p.z * p.z).sqrt() + r <= limit + 1.0e-8
  }
  if b.size is Some(box) {
    for x in [-box.x / 2, box.x / 2] {
      for y in [0.0, box.y] {
        for z in [-box.z / 2, box.z / 2] {
          if !inside_disc(t.apply(@forge.vec(x, y, z)), 0) {
            return false
          }
        }
      }
    }
    return true
  }
  let radius = b.radius.unwrap() * t.scale
  if b.cylinder_height is Some(h) {
    if !inside_disc(t.apply(@forge.vec(0, h, 0)), radius) {
      return false
    }
  } else if t.axis.x.abs() + t.axis.z.abs() > 1.0e-8 {
    return false
  }
  inside_disc(t.position, radius)
}
