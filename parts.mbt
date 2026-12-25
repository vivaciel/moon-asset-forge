///|
pub(all) enum Space {
  Point(Transform)
  Rect(Area)
  Path(Polyline)
}

///|
/// Each execution owns a budget and a lookup for consuming instance edits.
struct Runtime {
  book : Catalog
  patch : (String, String) -> Params raise
  mut calls : Int32
  mut count : Int32
  warnings : Array[String]
}

///|
pub fn Runtime::new(
  book : Catalog,
  patch~ : (String, String) -> Params raise = (_, _) => Map([]),
) -> Runtime {
  { book: book.copy(), patch, calls: 0, count: 0, warnings: [], }
}

///|
pub fn Runtime::warnings(self : Runtime) -> Array[String] {
  self.warnings.copy()
}

///|
pub struct Call {
  path : String
  seed : Int32
  source : String
  priv config : Params
  priv runtime : Runtime
  priv stack : Array[String]
  priv preview : Bool
  priv issued : Map[String, Bool]
}

///|
/// Positions and sockets are relative to the anchor. Only raw mesh vertices
/// are in model coordinates, before subtracting bounds.anchor.
pub struct Part {
  path : String
  source : String
  seed : Int32
  config : Params
  bounds : Footprint
  pose : Transform
  children : Array[Part]
  sockets : Map[String, Transform]
  guide : ((Double) -> Transform raise)?
  surface : Surface?
  spaces : Map[String, Space]
  normal : ((Vec) -> Vec raise)?
  slot : String?
  draw : (() -> Mesh raise)?
  external : (String, String)?
}

///|
pub fn Part::place(self : Part, pose : Transform) -> Part raise {
  pose.validate(self.path)
  { ..self, pose, }
}

///|
pub fn Part::socket(self : Part, name : String) -> Transform raise {
  guard self.sockets.get(name) is Some(t) else {
    raise Invalid(self.path + ": missing socket " + name)
  }
  let world = self.pose.compose(t)
  world.validate(self.path + "." + name)
  world
}

///|
pub fn Part::attach(
  self : Part,
  name : String,
  target : Transform,
  offset~ : Transform = at(0, 0, 0),
) -> Part raise {
  target.validate(self.path)
  offset.validate(self.path)
  guard self.sockets.get(name) is Some(t) else {
    raise Invalid(self.path + ": missing socket " + name)
  }
  self.place(target.compose(offset).compose(t.inverse()))
}

///|
pub fn Footprint::check(self : Footprint, path : String) -> Unit raise {
  if self.size is Some(s) {
    for n in [s.x, s.y, s.z] {
      if !n.is_finite() || n < 0.001 || n > 10000 {
        raise Invalid(path + ": invalid layout dimensions")
      }
    }
  }
  if self.radius is Some(r) && (!r.is_finite() || r < 0.001 || r > 10000) {
    raise Invalid(path + ": invalid radius")
  }
  if self.cylinder_height is Some(h) &&
    (
      self.radius is None ||
      self.size is Some(_) ||
      !h.is_finite() ||
      h <= 0 ||
      h > 10000
    ) {
    raise Invalid(
      path + ": expected circular footprint and positive cylinder height",
    )
  }
  if !self.anchor.finite() {
    raise Invalid(path + ": invalid anchor")
  }
}

///|
pub fn Footprint::box_size(self : Footprint) -> Vec raise {
  guard self.size is Some(s) else {
    raise Invalid("expected rectangular footprint")
  }
  s
}

///|
fn Footprint::extent(self : Footprint) -> String {
  if self.size is Some(size) {
    return "size " + size.to_json().stringify()
  }
  self.radius.map(r => "radius " + r.to_string()).unwrap_or("no extent")
}

///|
pub fn Footprint::check_slot(
  self : Footprint,
  expected : Footprint,
  path : String,
  reserve? : Footprint,
) -> Unit raise {
  self.check(path)
  expected.check(path)
  if self.anchor != expected.anchor {
    raise Invalid(
      path +
      ": changes anchor " +
      expected.anchor.to_json().stringify() +
      " -> " +
      self.anchor.to_json().stringify(),
    )
  }
  match reserve {
    None =>
      if self.size != expected.size || self.radius != expected.radius {
        raise Invalid(
          path +
          ": changes footprint in strict slot, required " +
          self.extent() +
          ", expected " +
          expected.extent(),
        )
      }
    Some(r) => {
      r.check(path)
      if r.anchor != expected.anchor {
        raise Invalid(path + ": reservation anchor mismatch")
      }
      for b in [expected, self] {
        if b.size is Some(s) &&
          r.size is Some(limit) &&
          b.radius is None &&
          r.radius is None &&
          s.x <= limit.x + 1.0e-8 &&
          s.y <= limit.y + 1.0e-8 &&
          s.z <= limit.z + 1.0e-8 {
          continue
        }
        if b.radius is Some(rad) &&
          r.radius is Some(maximum) &&
          b.size is None &&
          r.size is None &&
          rad <= maximum + 1.0e-8 {
          continue
        }
        raise Invalid(
          path +
          ": exceeds reservation or incompatible footprint, required " +
          b.extent() +
          ", available " +
          r.extent() +
          ". Adjust the asset or replan with a new reserve.",
        )
      }
    }
  }
}

///|
pub fn Call::part(
  self : Call,
  bounds : Footprint,
  children~ : Array[Part] = [],
  sockets~ : Map[String, Transform] = Map([]),
  guide? : (Double) -> Transform raise,
  surface? : Surface,
  spaces~ : Map[String, Space] = Map([]),
  normal? : (Vec) -> Vec raise,
  draw? : () -> Mesh raise,
  external? : (String, String),
) -> Part raise {
  bounds.check(self.path)
  if external is Some((key, version)) {
    if draw is Some(_) ||
      version == "" ||
      key == "" ||
      key.has_prefix("/") ||
      key.contains(":") ||
      key.contains("..") ||
      key.contains("\\") {
      raise Invalid(self.path + ": invalid external resource")
    }
  }
  for name, t in sockets {
    if name == "" {
      raise Invalid(self.path + ": empty socket")
    }
    t.validate(self.path + "." + name)
  }
  for name, s in spaces {
    s.check(self.path + "." + name)
  }
  let left = self.issued.copy()
  for child in children {
    if !left.contains(child.path) {
      raise Invalid(self.path + ": duplicate or foreign child " + child.path)
    }
    left.remove(child.path)
  }
  for id, _ in left {
    raise Invalid(id + ": child missing from result")
  }
  {
    path: self.path,
    source: self.source,
    seed: self.seed,
    config: self.config.copy(),
    bounds,
    pose: at(0, 0, 0),
    children: children.copy(),
    sockets: sockets.copy(),
    guide,
    surface,
    spaces: spaces.copy(),
    draw,
    normal,
    slot: None,
    external,
  }
}

///|
fn Space::check(self : Space, path : String) -> Unit raise {
  match self {
    Rect(a) =>
      for n in [a.width, a.depth] {
        if !n.is_finite() || n < 0 || n > 10000 {
          raise Invalid(path + ": invalid area")
        }
      }
    Point(t) => t.validate(path)
    Path(_) => ()
  }
}

///|
fn Runtime::charge(self : Runtime, path : String) -> Unit raise {
  self.calls += 1
  if self.calls > 80000 {
    raise Invalid(path + ": call budget exceeded")
  }
}

///|
fn Runtime::invoke(
  self : Runtime,
  path : String,
  seed : Int32,
  entry : Entry,
  input : Params,
  stack : Array[String],
  preview : Bool,
) -> Part raise {
  self.charge(path)
  if stack.length() >= 32 || path.split("/").count() > 32 {
    raise Invalid(path + ": nesting exceeds 32")
  }
  if stack.contains(entry.id) {
    raise Invalid(path + ": cycle at " + entry.id)
  }
  let args = input.copy()
  if !preview {
    self.count += 1
    if self.count > 20000 {
      raise Invalid(path + ": instance budget exceeded")
    }
    if !stack.is_empty() {
      for k, v in (self.patch)(path, entry.id) {
        args[k] = v
      }
    }
  }
  let p = entry.resolve(args, path + ".params")
  let ancestors = stack.copy()
  ancestors.push(entry.id)
  let c : Call = {
    path,
    seed,
    source: entry.id,
    config: p.copy(),
    runtime: self,
    stack: ancestors,
    preview,
    issued: Map([]),
  }
  let result = try {
    match entry.algorithm {
      Generator(describe, draw) => {
        let bounds = describe(p)
        c.part(bounds, draw=() => draw(p.copy(), seed))
      }
      Component(_, build) => build(c, p)
      _ => raise Invalid("expected part generator")
    }
  } catch {
    Invalid(msg) =>
      if msg.has_prefix(path) {
        raise Invalid(msg)
      } else {
        raise Invalid(path + " (" + entry.id + "): " + msg)
      }
    e => raise e
  }
  if result.path != path ||
    result.source != entry.id ||
    result.pose != at(0, 0, 0) ||
    result.children.length() != c.issued.length() {
    raise Invalid(path + ": return the local part with all its children")
  }
  result
}

///|
pub fn Runtime::run(
  self : Runtime,
  path : String,
  source : String,
  input : Params,
  seed : Int32,
  preview~ : Bool = false,
) -> Part raise {
  self.invoke(path, seed, lookup(self.book, source, path), input, [], preview)
}

///|
struct Binding {
  entry : Entry
  args : Params
  owner : Call
}

///|
pub fn Call::bind(
  self : Call,
  source : String,
  args~ : Params = Map([]),
) -> Binding raise {
  let entry = lookup(self.runtime.book, source, self.path)
  let args = entry.resolve(args, self.path + "." + source)
  { entry, args, owner: self, }
}

///|
pub fn Binding::measure(self : Binding) -> Footprint raise {
  let c = self.owner
  c.runtime.invoke(
    c.path + "/measure",
    c.seed,
    self.entry,
    self.args,
    c.stack,
    true,
  ).bounds
}

///|
fn valid_key(key : String, path : String) -> Unit raise {
  if key == "" || key.contains("/") || key.length() > 256 {
    raise Invalid(path + ": invalid placement key " + key)
  }
}

///|
fn Binding::spawn(self : Binding, suffix : String) -> Part raise {
  let c = self.owner
  let path = c.path + "/" + suffix
  if c.issued.contains(path) {
    raise Invalid(path + ": duplicate ID")
  }
  c.issued[path] = true
  c.runtime.invoke(
    path,
    derive_seed(c.seed, path),
    self.entry,
    self.args,
    c.stack,
    c.preview,
  )
}

///|
pub fn Binding::make(self : Binding, name : String) -> Part raise {
  valid_key(name, self.owner.path)
  self.spawn(name)
}

///|
pub fn Call::make(
  self : Call,
  name : String,
  source : String,
  args~ : Params = Map([]),
) -> Part raise {
  self.bind(source, args~).make(name)
}

///|
pub fn Entry::plan(
  self : Entry,
  space : Space,
  unit : Footprint,
  options : Params,
  seed : Int32,
  path : String,
) -> Plan raise {
  space.check(path)
  unit.check(path)
  let p = self.resolve(options, path + ".params")
  let result = match self.algorithm {
    Rule(run) => {
      guard space is Rect(area) else {
        raise Invalid(path + ": expected rectangle")
      }
      run(area, unit, p, seed)
    }
    Spatial(_, _, run) => run(space, unit, p, seed)
    _ => raise Invalid(path + ": expected rule")
  }
  result.validate(path)
  result
}

///|
/// Common boundary for registered layout rules and externally supplied poses.
pub fn Plan::validate(self : Plan, path : String) -> Unit raise {
  if self.placements.length() > 20000 {
    raise Invalid(path + ": placement budget exceeded")
  }
  let keys : Map[String, Bool] = Map([])
  for slot in self.placements {
    valid_key(slot.key, path)
    if keys.contains(slot.key) {
      raise Invalid(path + ": duplicate placement " + slot.key)
    }
    keys[slot.key] = true
    slot.pose.validate(path + "/" + slot.key)
  }
}

///|
pub struct Batch {
  priv owner : Call
  priv slots : Array[Placement]
  priv reserve : Footprint
  items : Array[Part]
  last : Transform?
  warnings : Array[String]
}

///|
/// Highest occupied Y in the result frame, using all transformed box corners.
pub fn Batch::top(self : Batch) -> Double? raise {
  let mut high : Double? = None
  for part in self.items {
    let s = part.bounds.box_size()
    for x in [-s.x / 2, s.x / 2] {
      for y in [0.0, s.y] {
        for z in [-s.z / 2, s.z / 2] {
          let h = part.pose.apply(vec(x, y, z)).y
          high = Some(high.unwrap_or(h).max(h))
        }
      }
    }
  }
  high
}

///|
pub fn Binding::arrange(
  self : Binding,
  name : String,
  rule : String,
  space : Space,
  params~ : Params = Map([]),
  reserve? : Footprint,
  frame~ : Transform = at(0, 0, 0),
) -> Batch raise {
  let unit = self.measure()
  unit.check_slot(unit, self.owner.path + "/" + name, reserve?)
  self.owner.place_batch(
    name,
    rule,
    space,
    params,
    frame,
    reserve.unwrap_or(unit),
    reserve,
    (_, _) => (self, unit),
  )
}

///|
fn Call::place_batch(
  c : Call,
  name : String,
  rule : String,
  space : Space,
  params : Params,
  frame : Transform,
  slot_bounds : Footprint,
  reserve : Footprint?,
  choose : (Placement, Int32) -> (Binding, Footprint) raise,
  vary? : (Placement, String, Int32) -> (Double, Params) raise,
  keep? : (Transform, Footprint) -> Bool raise,
) -> Batch raise {
  valid_key(name, c.path)
  let id = c.path + "/" + name
  frame.validate(id)
  let seed = derive_seed(c.seed, id)
  let plan = lookup(c.runtime.book, rule, id).plan(
    space, slot_bounds, params, seed, id,
  )
  let items = []
  let slots = []
  let mut last = None
  for slot in plan.placements {
    let pose = frame.compose(slot.pose)
    if keep is Some(accept) && !accept(pose, slot_bounds) {
      continue
    }
    // Followers inherit accepted slots before per-asset variation.
    slots.push({ key: slot.key, pose, })
    let (base, unit) = choose(slot, seed)
    let (binding, scale) = match vary {
      None => (base, 1.0)
      Some(change) => {
        let (scale, patch) = change(
          slot,
          base.entry.id,
          derive_seed(seed, "vary/" + slot.key),
        )
        let args = base.args.copy()
        for k, v in patch {
          args[k] = v
        }
        ({ ..base, args, }, scale)
      }
    }
    let part = binding
      .spawn(name + "/" + slot.key)
      .place({ ..pose, scale: pose.scale * scale, })
    // The rule allocated an unscaled reservation, in slot coordinates.
    // Compare the actual edited dimensions after uniform variation.
    let b = part.bounds
    let actual : Footprint = if scale == 1.0 {
      b
    } else {
      {
        ..b,
        size: b.size.map(s => s.times(scale)),
        radius: b.radius.map(r => r * scale),
        cylinder_height: b.cylinder_height.map(h => h * scale),
      }
    }
    actual.check_slot(unit, part.path, reserve?)
    items.push(part)
    last = Some(part.pose)
  }
  let warnings = plan.warnings.copy()
  let skipped = plan.placements.length() - items.length()
  if skipped > 0 {
    warnings.push("filtered \{skipped} of \{plan.placements.length()} slots")
  }
  if !c.preview {
    for warning in warnings {
      c.runtime.warnings.push(id + ": " + warning)
    }
    if items.is_empty() {
      c.runtime.warnings.push(id + ": no units fit")
    }
  }
  { owner: c, slots, reserve: slot_bounds, items, last, warnings, }
}

///|
/// Adapt a legacy leaf by exposing a connection in its local frame.
pub fn Part::with_socket(
  self : Part,
  name : String,
  t : Transform,
) -> Part raise {
  if name == "" || self.sockets.contains(name) {
    raise Invalid(self.path + ": duplicate or empty socket " + name)
  }
  t.validate(self.path + "." + name)
  let sockets = self.sockets.copy()
  sockets[name] = t
  { ..self, sockets, }
}

///|
pub fn Part::with_slot(self : Part, name : String) -> Part raise {
  if name == "" {
    raise Invalid(self.path + ": empty material slot")
  }
  { ..self, slot: Some(name), }
}

///|
pub fn Vec::unit(self : Vec) -> Vec raise {
  let d = @math.hypot(@math.hypot(self.x, self.y), self.z)
  if !d.is_finite() || d < 1.0e-15 {
    raise Invalid("invalid normal")
  }
  self.times(1 / d)
}

///|
/// Evaluate a provider in the same anchor frame as its sockets, before
/// applying the part placement. Host components can provide their own guide.
pub fn Part::frame(self : Part, fraction : Double) -> Transform raise {
  guard fraction.is_finite() && fraction >= 0 && fraction <= 1 else {
    raise Invalid(self.path + ": expected fraction in [0,1]")
  }
  guard self.guide is Some(sample) else {
    raise Invalid(self.path + ": no path frame provider")
  }
  let frame = sample(fraction)
  frame.validate(self.path)
  frame
}
