///|
priv struct Layout {
  rule : @forge.Entry
  area : @forge.Space
  options : Obj
}

///|
priv struct SharedSlots {
  frame : @forge.Transform
  slots : Array[@forge.Placement]
  bounds : @forge.Footprint
}

///|
priv struct Space {
  area : @forge.Space
  frame : @forge.Transform
}

///|
fn area(m : Obj, path : String) -> @forge.Area raise {
  {
    width: @forge.number(value(m, "width"), path + ".width", 0, 10000),
    depth: @forge.number(value(m, "depth"), path + ".depth", 0, 10000),
  }
}

///|
fn read_spaces(doc : Obj, path : String) -> Map[String, Space] raise {
  let spaces : Map[String, Space] = Map([])
  if !doc.contains("spaces") {
    return spaces
  }
  for i, j in arr(doc, "spaces", path) {
    let at = "\{path}.spaces[\{i}]"
    let m = obj(j, at, "id width depth points position yaw pitch roll scale")
    let id = identifier(m, at)
    if spaces.contains(id) {
      raise @forge.Invalid(at + ".id: duplicate space " + id)
    }
    let region : @forge.Space = if m.contains("points") {
      if m.contains("width") || m.contains("depth") {
        raise @forge.Invalid(at + ": path cannot declare area")
      }
      let points = []
      for k, v in arr(m, "points", at) {
        points.push(
          @forge.vector(
            v,
            at + ".points[" + k.to_string() + "]",
            -100000,
            100000,
          ),
        )
      }
      Path(@forge.Polyline::new(points))
    } else {
      Rect(area(m, at))
    }
    spaces[id] = { area: region, frame: pose(m, at), }
  }
  spaces
}

///|
/// A scene and a group use the same child grammar, including rule calls.
fn read_child(
  item : Json,
  path : String,
  book : @forge.Catalog,
  spaces : Map[String, Space],
  names : Map[String, Bool],
) -> Child raise {
  let common = "id asset position yaw pitch roll scale override seed"
  let raw = obj(item, path, "")
  let has_rule = raw.contains("rule")
  let has_slots = raw.contains("slots")
  let follow = if raw.contains("follow") {
    let source = str(raw, "follow", path)
    if names.get(source) != Some(true) {
      raise @forge.Invalid(
        path + ".follow: expected earlier sibling rule or slots " + source,
      )
    }
    Some(source)
  } else {
    None
  }
  let m = obj(
    item,
    path,
    if raw.contains("mount") {
      "id asset mount face at stations offset lift pin orient yaw pitch roll scale override seed"
    } else if has_rule {
      common + " rule params width depth space reserve mix"
    } else if has_slots {
      common + " slots pivot reserve mix slotDefaults"
    } else if follow is Some(_) {
      common + " follow reserve mix"
    } else {
      common + " align at pin fit"
    },
  )
  let contact = if m.contains("at") && !m.contains("mount") {
    let target = str(m, "at", path)
    ignore(contact_key(target))
    Some(target)
  } else {
    None
  }
  let fit = if m.get("fit") is Some(ratio) {
    guard contact is Some(_) else {
      raise @forge.Invalid(path + ".fit: 先用 at 选择参照部件")
    }
    Some(@forge.number(ratio, path + ".fit", 0.00001, 1000))
  } else {
    None
  }
  let pin = if m.contains("pin") && !m.contains("mount") {
    let name = str(m, "pin", path)
    guard contact is Some(_) && name != "drawing" else {
      raise @forge.Invalid(path + ".pin: 请指定 at 和自身对齐面")
    }
    Some(name)
  } else {
    None
  }
  if m.contains("align") &&
    (
      contact is Some(_) ||
      !(m.get("align") is Some("start" | "drawing" | "center"))
    ) {
    raise @forge.Invalid(
      path +
      ".align: expected start or drawing without at，也可按占地中心用 center",
    )
  }
  let name = identifier(m, path)
  if names.contains(name) {
    raise @forge.Invalid(path + ".id: duplicate " + name)
  }
  names[name] = has_rule || has_slots
  let mix : Array[(String, Double)] = []
  if m.contains("mix") {
    if m.contains("asset") || !m.contains("reserve") {
      raise @forge.Invalid(path + ".mix: use reserve and omit asset")
    }
    let seen : Map[String, Bool] = Map([])
    let mut total = 0.0
    for i, choice in arr(m, "mix", path) {
      let at = path + ".mix[" + i.to_string() + "]"
      let item = obj(choice, at, "asset weight")
      let id = str(item, "asset", at)
      if seen.contains(id) {
        raise @forge.Invalid(at + ": duplicate candidate " + id)
      }
      seen[id] = true
      total += @forge.number(
        item.get_or_default("weight", 1),
        at + ".weight",
        0.000001,
        1000000,
      )
      mix.push((id, total))
    }
    if mix.is_empty() || mix.length() > 256 {
      raise @forge.Invalid(path + ".mix: expected 1..256 candidates")
    }
  }
  let mut frame = pose(m, path)
  let layout = if has_rule {
    let rule = @forge.lookup(book, str(m, "rule", path), path + ".rule")
    guard rule.algorithm is Rule(_) || rule.algorithm is Spatial(_, _, _) else {
      raise @forge.Invalid(path + ".rule: expected rule")
    }
    let region = if m.contains("space") {
      let id = str(m, "space", path)
      if m.contains("width") || m.contains("depth") {
        raise @forge.Invalid(path + ".space: remove inline dimensions")
      }
      guard spaces.get(id) is Some(space) else {
        raise @forge.Invalid(path + ".space: missing " + id)
      }
      frame = space.frame.compose(frame)
      space.area
    } else {
      Rect(area(m, path))
    }
    let options = rule.resolve(params(m, "params", path), path + ".params")
    Some(Layout::{ rule, area: region, options, })
  } else {
    None
  }
  let reserve = if m.get("reserve") is Some(Number(_, ..)) {
    Some(
      @forge.footprint(
        radius=@forge.number(
          value(m, "reserve"),
          path + ".reserve",
          0.001,
          10000,
        ),
      ),
    )
  } else if m.contains("reserve") {
    Some(
      @forge.footprint(
        size=@forge.vector(value(m, "reserve"), path + ".reserve", 0.001, 10000),
      ),
    )
  } else {
    None
  }
  {
    name,
    align: if m.get("align") is Some(String(mode)) {
      Some(mode)
    } else {
      None
    },
    contact,
    fit,
    pin,
    mount: if m.contains("mount") {
      Some(read_mount(m, path))
    } else {
      None
    },
    follow,
    slot_defaults: params(m, "slotDefaults", path),
    slots: if has_slots {
      let items = read_slots(arr(m, "slots", path), path + ".slots")
      if m.get("pivot") is Some(point) {
        // The authored point is relative to the measured bottom centre.
        // Resolve it before routing or checking any reservations.
        let p = @forge.vector(point, path + ".pivot", -1.0e12, 1.0e12)
        let shift = @forge.at(-p.x, -p.y, -p.z)
        for i, item in items {
          items[i] = { ..item, pose: item.pose.compose(shift), }
        }
        checked_slots(items, path + ".slots")
      }
      Some(items)
    } else {
      None
    },
    mix,
    reserve,
    asset: if mix.is_empty() {
      str(m, "asset", path)
    } else {
      mix[0].0
    },
    pose: frame,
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
  plans : Map[String, SharedSlots],
  parent : Node?,
  anchor : @forge.Vec,
  inherited : Obj,
  options : Obj,
  seed : Int32,
  route? : (RoutedSlot) -> Unit raise,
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
    child.slots is Some(_) ||
    child.follow is Some(_) ||
    child.seed is Some(_) {
    @forge.derive_seed(seed, id + "#" + child.seed.unwrap_or(0).to_string())
  } else {
    seed
  }
  let patch = overlay(child.patch, inherited)
  if child.layout is None && child.slots is None && child.follow is None {
    let count = match child.mount {
      None => 1
      Some(m) => m.points.length()
    }
    if count > 20000 - self.nodes.length() {
      raise @forge.Invalid(path + " (" + id + "): instance budget exceeded")
    }
    let mounted = match child.mount {
      Some(m) => Some((m, self.mount_host(m, parent, id)))
      None => None
    }
    for i in 0..<count {
      let (id, placement) = match mounted {
        None => (id, t)
        Some((m, host)) => {
          let (key, at, adjust) = m.points.point(i)
          let target = if key == "" { id } else { id + "/" + key }
          if key != "" {
            self.batches[target] = id
          }
          (target, self.mount_pose(child, m, at, adjust, host, target))
        }
      }
      let (placement, contact) = if child.contact is Some(target) {
        self.contact_pose(target, child, parent, id)
      } else if child.align == Some("center") {
        (placement, Some(Contact::{ pin: "center", width: None, }))
      } else {
        (placement, None)
      }
      let first = self.nodes.length()
      if child.align is Some(mode) {
        self.alignments[id] = (mode, placement)
      }
      self.place(
        id,
        child.asset,
        placement,
        parent,
        branch,
        patch,
        path,
        pin_top=child.mount is Some(m) && m.pin_top,
        contact~,
      )
      let actual = self.nodes[first]
      if child.mount is None {
        self.siblings[id] = actual
      }
      if child.mount is None &&
        actual.part is Some(p) &&
        (p.guide is Some(_) || p.surface is Some(_)) {
        if p.surface is Some(_) &&
          parent is Some(group) &&
          !fits_replacement(actual.pose, actual, group.bounds) {
          raise @forge.Invalid(id + ": surface exceeds group size")
        }
      }
      if (child.align is Some(_) || child.contact is Some(_)) &&
        parent is Some(group) &&
        !fits_replacement(actual.pose, actual, group.bounds) {
        raise @forge.Invalid(id + ": aligned guide exceeds group size")
      }
      if child.mount is Some(_) &&
        parent is Some(group) &&
        !fits_replacement(actual.pose, actual, group.bounds) {
        raise @forge.Invalid(id + ": mounted component exceeds group size")
      }
    }
    return
  }
  let asset = asset_at(self.assets, child.asset, path)
  let reserve = child.reserve
  asset.bounds.check_slot(asset.bounds, path, reserve?)
  for (name, _) in child.mix {
    let candidate = asset_at(self.assets, name, path)
    candidate.bounds.check_slot(
      candidate.bounds,
      path + ".mix." + name,
      reserve?,
    )
    validate_patch(
      self.assets,
      name,
      patch,
      path + ".mix." + name,
      Map([]),
      reserve?,
    )
  }
  let slot = reserve.unwrap_or(asset.bounds)
  let plan = if child.follow is None {
    let generated : @forge.Plan = if child.layout is Some(layout) {
      let p = merge(layout.options, options)
      layout.rule.plan(layout.area, slot, p, branch, id) catch {
        @forge.Invalid(msg) =>
          raise @forge.Invalid(path + " (" + id + "): " + msg)
        e => raise e
      }
    } else {
      { placements: child.slots.unwrap(), warnings: [], }
    }
    if generated.placements.is_empty() {
      self.warnings.push(id + ": no units fit")
    }
    for note in generated.warnings {
      self.warnings.push(id + ": " + note)
    }
    let result : SharedSlots = {
      frame: t,
      slots: generated.placements.copy(),
      bounds: slot,
    }
    plans[child.name] = result
    result
  } else {
    let source = child.follow.unwrap()
    let result = plans[source]
    if !slot.fits_slot(child.pose, result.bounds, path) {
      raise @forge.Invalid(
        path + ".follow: " + id + " exceeds shared reservation of " + source,
      )
    }
    result
  }
  if plan.slots.length() > 20000 - self.nodes.length() {
    raise @forge.Invalid(path + ": instance budget exceeded")
  }
  if child.follow is Some(_) && plan.slots.is_empty() {
    self.warnings.push(id + ": no units fit")
  }
  let patches = child.slot_defaults.copy()
  for item in plan.slots {
    let frame = plan.frame.compose(item.pose)
    let pose = if child.follow is Some(_) {
      frame.compose(child.pose)
    } else {
      frame
    }
    if parent is Some(n) &&
      !fits_parent(pose, slot, asset_at(self.assets, n.asset, path).bounds) {
      raise @forge.Invalid(
        path + ": " + id + "/" + item.key + " exceeds group size",
      )
    }
    let first = self.nodes.length()
    let mut chosen = child.asset
    if !child.mix.is_empty() {
      let ticket = @forge.sample(branch, "mix/" + item.key) *
        child.mix[child.mix.length() - 1].1
      for (name, ceiling) in child.mix {
        if ticket < ceiling {
          chosen = name
          break
        }
      }
    }
    // Record the actual call, including nested rules and refined slots.
    // Descendants do not inherit the label of the batch.
    let member_id = id + "/" + item.key
    if route is Some(emit) {
      patches.remove(item.key)
      emit({
        batch: id,
        item: { key: item.key, pose, },
        asset: chosen,
        branch: @forge.derive_seed(branch, member_id),
        bounds: slot,
      })
      continue
    }
    let patch = if patches.get(item.key) is Some(value) {
      patches.remove(item.key)
      let delta = obj(value, member_id, "")
      validate_patch(self.assets, chosen, delta, member_id, Map([]), reserve?)
      overlay(patch, delta)
    } else {
      patch
    }
    self.batches[member_id] = id
    self.place(
      member_id,
      chosen,
      pose,
      parent,
      branch,
      patch,
      path,
      strict=true,
      reserve?,
    )
    if child.follow is Some(source) {
      let inverse = match parent {
        Some(n) => n.world.compose(frame).inverse()
        None => frame.inverse()
      }
      let enclosing = match parent {
        Some(n) => Some((n.world.inverse(), n.bounds))
        None => None
      }
      for i in first..<self.nodes.length() {
        let n = self.nodes[i]
        if enclosing is Some((to_parent, bounds)) {
          let relative = to_parent.compose(n.world)
          // A radius with no height only certifies the upright base.
          let fits = if bounds.size is Some(box) &&
            n.bounds.radius is Some(_) &&
            n.bounds.cylinder_height is None {
            relative.position.y >= -1.0e-8 &&
            relative.position.y <= box.y + 1.0e-8 &&
            relative.axis.x.abs() + relative.axis.z.abs() <= 1.0e-8 &&
            fits_parent(relative, n.bounds, bounds)
          } else {
            fits_replacement(relative, n, bounds)
          }
          if !fits {
            raise @forge.Invalid(path + ": " + n.id + " exceeds group size")
          }
        }
        if !fits_replacement(inverse.compose(n.world), n, plan.bounds) {
          raise @forge.Invalid(
            path +
            ".follow: " +
            n.id +
            " exceeds shared reservation of " +
            source,
          )
        }
      }
    }
  }
  for key, _ in patches {
    raise @forge.Invalid(id + ".slotDefaults: stale key " + key)
  }
}

///|
/// Radius-only contracts have no vertical bound. Test horizontal clearance
/// for upright units. A box in a circle uses a conservative bounding disc.
fn fits_parent(
  t : @forge.Transform,
  unit : @forge.Footprint,
  parent : @forge.Footprint,
) -> Bool {
  if parent.size is Some(box) && unit.size is Some(s) {
    return t.fits_box(s, box)
  }
  let r = (match (unit.radius, unit.size) {
      (Some(radius), _) => radius
      (_, Some(size)) => (size.x * size.x + size.z * size.z).sqrt() / 2
      _ => return true
    }) *
    t.scale
  let p = t.position
  if parent.radius is Some(radius) {
    return (p.x * p.x + p.z * p.z).sqrt() + r <= radius + 1.0e-8
  }
  if parent.size is Some(box) {
    return p.x.abs() + r <= box.x / 2 + 1.0e-8 &&
      p.z.abs() + r <= box.z / 2 + 1.0e-8
  }
  true
}
