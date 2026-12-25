///|
/// Only top-level placements pass through this callback. 'bounds' is the
/// rule's reservation or the effective footprint measured by expand_child.
priv struct RoutedSlot {
  batch : String
  item : @forge.Placement
  asset : String
  branch : Int32
  bounds : @forge.Footprint
}

///|
priv struct Grid {
  origin : @forge.Vec
  width : Double
  depth : Double
  columns : Int32
  rows : Int32
}

///|
fn read_grid(input : Json) -> Grid raise {
  let m = obj(input, "plan.zones", "position width depth columns rows")
  fn count(key : String) -> Int32 raise {
    let n = @forge.number(value(m, key), "plan.zones." + key, 1, 4096)
    if n != n.floor() {
      raise @forge.Invalid("plan.zones." + key + ": expected integer")
    }
    n.to_int()
  }
  let columns = count("columns")
  let rows = count("rows")
  if columns * rows > 4096 {
    raise @forge.Invalid("plan.zones: expected 1..4096 zones")
  }
  let origin = @forge.vector(
    m.get_or_default("position", [0, 0, 0]),
    "plan.zones.position",
    -100000,
    100000,
  )
  let width = @forge.number(
    value(m, "width"),
    "plan.zones.width",
    0.001,
    200000,
  )
  let depth = @forge.number(
    value(m, "depth"),
    "plan.zones.depth",
    0.001,
    200000,
  )
  if width < columns.to_double() * 0.001 || depth < rows.to_double() * 0.001 {
    raise @forge.Invalid("plan.zones: minimum cell extent is 0.001 m")
  }
  { origin, width, depth, columns, rows, }
}

///|
/// Union the leader and its followers so no seam can separate them.
priv struct Occupied {
  id : String
  mut left : Double
  mut right : Double
  mut back : Double
  mut front : Double
}

///|
fn Occupied::cover_point(self : Occupied, p : @forge.Vec) -> Bool {
  self.left = self.left.min(p.x)
  self.right = self.right.max(p.x)
  self.back = self.back.min(p.z)
  self.front = self.front.max(p.z)
  true
}

///|
/// Intervals have open interiors. Adjacent legal boxes may touch at a
/// seam. Each seam may move up to half a nominal cell, never move a slot.
fn grid_cuts(
  items : Array[Occupied],
  start : Double,
  span : Double,
  count : Int32,
  x_axis : Bool,
) -> Array[Double] raise {
  if count == 1 {
    return [start, start + span]
  }
  let ranges = items.map(b => {
    if x_axis {
      (b.left, b.right, b.id)
    } else {
      (b.back, b.front, b.id)
    }
  })
  ranges.sort()
  let merged = []
  for seg in ranges {
    if merged.last() is Some((lo, hi, id)) && seg.0 < hi - 1.0e-9 {
      merged[merged.length() - 1] = (lo, hi.max(seg.1), id)
    } else {
      merged.push(seg)
    }
  }
  let step = span / count.to_double()
  let cuts = [start]
  let mut j = 0
  for i in 1..<count {
    let target = start + step * i.to_double()
    let low = (cuts[i - 1] + 0.001).max(target - step / 2)
    let high = (start + span - (count - i).to_double() * 0.001).min(
      target + step / 2,
    )
    let mut cut = target.max(low).min(high)
    while j < merged.length() && merged[j].1 <= cut {
      j += 1
    }
    if j < merged.length() && merged[j].0 < cut {
      let (a, b, key) = merged[j]
      if a < low && b > high {
        let axis = if x_axis { "X" } else { "Z" }
        raise @forge.Invalid(
          "plan.zones: no safe " +
          axis +
          " cut near " +
          target.to_string() +
          " (occupied " +
          a.to_string() +
          ".." +
          b.to_string() +
          ", including " +
          key +
          "). Use fewer subdivisions, split long pieces or supply explicit zones.",
        )
      }
      cut = if a >= low && (b > high || cut - a <= b - cut) { a } else { b }
    }
    cuts.push(cut)
  }
  cuts.push(start + span)
  cuts
}

///|
fn grid_index(cuts : Array[Double], point : Double) -> Int32 {
  let mut lo = 0
  let mut hi = cuts.length() - 1
  while hi - lo > 1 {
    let mid = lo + (hi - lo) / 2
    if point < cuts[mid] {
      hi = mid
    } else {
      lo = mid
    }
  }
  lo
}

///|
/// Enclose the whole family once, including the effective reserve. Both
/// cross-batch clearance and automatic seams use these same support points.
fn Grid::envelopes(
  self : Grid,
  inputs : Array[RoutedSlot],
  calls : Map[String, Obj],
) -> Map[String, Occupied] raise {
  envelopes(inputs, calls, grid=self)
}

///|
fn envelopes(
  inputs : Array[RoutedSlot],
  calls : Map[String, Obj],
  grid? : Grid,
) -> Map[String, Occupied] raise {
  let boxes : Map[String, Occupied] = Map([])
  for input in inputs {
    let key = input.item.key
    let t = input.item.pose
    let p = t.position
    let id = input.batch + "/" + key
    if grid is Some(g) &&
      (
        p.x < g.origin.x - 1.0e-8 ||
        p.z < g.origin.z - 1.0e-8 ||
        p.x > g.origin.x + g.width + 1.0e-8 ||
        p.z > g.origin.z + g.depth + 1.0e-8
      ) {
      raise @forge.Invalid(
        id + ": outside zone grid at " + p.to_json().stringify(),
      )
    }
    let box = if calls[input.batch].get("follow") is Some(String(leader)) {
      guard boxes.get(leader + "/" + key) is Some(parent) else {
        raise @forge.Invalid(id + ": missing leader slot")
      }
      parent
    } else {
      // A point-like anchor must not become ambiguous on an interior seam.
      let b : Occupied = {
        id,
        left: p.x - 1.0e-7,
        right: p.x + 1.0e-7,
        back: p.z - 1.0e-7,
        front: p.z + 1.0e-7,
      }
      boxes[id] = b
      b
    }
    ignore(footprint_inside(t, input.bounds, id, v => box.cover_point(v)))
  }
  boxes
}

///|
/// Size the requested cells from the same validated reservations as the
/// placement rules. Each group is assigned once, without a full zone scan.
fn Grid::partition(
  self : Grid,
  inputs : Array[RoutedSlot],
  calls : Map[String, Obj],
  indices : Map[String, Int32],
) -> Array[Json] raise {
  let boxes = self.envelopes(inputs, calls)
  let items = boxes.values().collect()
  // Staggered rows may have no common horizontal gap. In that case
  // try columns first, keeping the same row-major naming and order.
  self.strips(items, indices, false) catch {
    @forge.Invalid(first) if self.columns > 1 && self.rows > 1 =>
      self.strips(items, indices, true) catch {
        @forge.Invalid(second) =>
          raise @forge.Invalid(first + " Alternate axis: " + second)
        e => raise e
      }
    e => raise e
  }
}

///|
fn Grid::strips(
  self : Grid,
  items : Array[Occupied],
  indices : Map[String, Int32],
  columns_first : Bool,
) -> Array[Json] raise {
  fn cuts(group : Array[Occupied], x_axis : Bool) -> Array[Double] raise {
    if x_axis {
      grid_cuts(group, self.origin.x, self.width, self.columns, true)
    } else {
      grid_cuts(group, self.origin.z, self.depth, self.rows, false)
    }
  }
  let outer = cuts(items, columns_first)
  let bands : Array[Array[Occupied]] = Array::makei(outer.length() - 1, _ => [])
  for b in items {
    let mid = if columns_first {
      (b.left + b.right) / 2
    } else {
      (b.back + b.front) / 2
    }
    bands[grid_index(outer, mid)].push(b)
  }
  let specs = Array::make(self.columns * self.rows, Json::null())
  for i, strip in bands {
    let inner = cuts(strip, !columns_first)
    let (xs, zs) = if columns_first { (outer, inner) } else { (inner, outer) }
    for b in strip {
      let col = grid_index(xs, (b.left + b.right) / 2)
      let row = grid_index(zs, (b.back + b.front) / 2)
      indices[b.id] = row * self.columns + col
    }
    for j in 0..<(inner.length() - 1) {
      let (row, col) = if columns_first { (j, i) } else { (i, j) }
      specs[row * self.columns + col] = {
        "id": "r\{row}c\{col}",
        "width": xs[col + 1] - xs[col],
        "depth": zs[row + 1] - zs[row],
        "position": [xs[col], self.origin.y, zs[row]],
      }
    }
  }
  specs
}
