///|
/// Use the same support points as zone checks and world partitioning.
/// The box is an XZ projection, independent of any artist's mesh precision.
fn style_box(n : Node) -> Occupied raise {
  let p = n.world.position
  let box : Occupied = {
    id: n.id,
    left: p.x,
    right: p.x,
    back: p.z,
    front: p.z,
  }
  ignore(footprint_inside(n.world, n.bounds, n.id, v => box.cover_point(v)))
  box
}

///|
/// Mounted attachments intentionally touch their host. Nested parts already
/// have an enclosing contract. Only compare independent top-level objects
/// whose new projection extends beyond the old one with their neighbours.
fn check_style_clearance(
  before : Scene,
  next : Map[String, Node],
) -> Unit raise {
  let roots = []
  let original : Map[String, Occupied] = Map([])
  let current : Map[String, Occupied] = Map([])
  let expanded : Map[String, Bool] = Map([])
  for n in before.nodes {
    if n.parent is Some(_) || before.mounts.contains(n.id) {
      continue
    }
    roots.push(n)
    let other = next[n.id]
    if n.world == other.world && same_bounds(n.bounds, other.bounds) {
      continue
    }
    let a = style_box(n)
    let b = style_box(other)
    original[n.id] = a
    current[n.id] = b
    if b.left < a.left ||
      b.right > a.right ||
      b.back < a.back ||
      b.front > a.front {
      expanded[n.id] = true
    }
  }
  if expanded.is_empty() || roots.length() < 2 {
    return
  }
  // Sweep along the less crowded axis. At a shared boundary removals come
  // first. For a stationary object only the active expanded set is relevant.
  let mut xmin = 1.0e100
  let mut xmax = -1.0e100
  let mut zmin = 1.0e100
  let mut zmax = -1.0e100
  let mut width = 0.0
  let mut depth = 0.0
  for n in roots {
    if !current.contains(n.id) {
      let box = style_box(n)
      current[n.id] = box
      original[n.id] = box
    }
    let b = current[n.id]
    xmin = xmin.min(b.left)
    xmax = xmax.max(b.right)
    zmin = zmin.min(b.back)
    zmax = zmax.max(b.front)
    width += b.right - b.left
    depth += b.front - b.back
  }
  let x_axis = (xmax - xmin) * depth >= (zmax - zmin) * width
  let events = []
  for key, box in current {
    if box.right <= box.left || box.front <= box.back {
      continue
    }
    events.push((if x_axis { box.left } else { box.back }, 1, key))
    events.push((if x_axis { box.right } else { box.front }, 0, key))
  }
  events.sort()
  let active : Map[String, Occupied] = Map([])
  let moving : Map[String, Occupied] = Map([])
  let mut checks = 0
  for event in events {
    let key = event.2
    if event.1 == 0 {
      active.remove(key)
      moving.remove(key)
      continue
    }
    let box = current[key]
    let candidates = if expanded.contains(key) { active } else { moving }
    for other, prior in candidates {
      checks += 1
      if checks > 4000000 {
        raise @forge.Invalid(
          key +
          ": style overlap check budget exceeded, narrow the selection or split the zone",
        )
      }
      if box.overlaps(prior, 0) && !original[key].overlaps(original[other], 0) {
        raise @forge.Invalid(
          key +
          " and " +
          other +
          ": new XZ footprint overlap " +
          box.bounds().stringify() +
          " vs " +
          prior.bounds().stringify() +
          ". Check the spacing or set allowOverlap:true on the card for intentional overlap",
        )
      }
    }
    active[key] = box
    if expanded.contains(key) {
      moving[key] = box
    }
  }
}
