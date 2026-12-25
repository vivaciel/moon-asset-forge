///|
/// Direct shared-cell or edge contacts on the resolved surface, including
/// the full paved widths. None means the entire graph exceeded its budget.
/// The visible ground material alone loses earlier roads at intersections.
pub fn Surface::road_contacts(
  self : Surface,
) -> Map[String, Array[String]]? raise {
  let names : Array[String] = []
  let cells : Map[Int32, Array[Int32]] = Map([])
  let mut work = 0
  for i, road in self.routes {
    guard road is Object(r) &&
      r["id"] is String(id) &&
      r["points"] is Array(path) else {
      raise @forge.Invalid("invalid resolved road")
    }
    names.push(id)
    let (rx, rz) = self.road_radii(@forge.num(r, "width"))
    let area = (2 * rx + 1) * (2 * rz + 1)
    if path.length() > (1000000 - work) / area {
      return None
    }
    work += path.length() * area
    for point in path {
      let p = self.cell(point)
      let x = p % self.nx
      let z = p / self.nx
      for j in (z - rz)..<(z + rz + 1) {
        for k in (x - rx)..<(x + rx + 1) {
          let key = j * self.nx + k
          match cells.get(key) {
            None => cells[key] = [i]
            Some(owners) => if owners.last() != Some(i) { owners.push(i) }
          }
        }
      }
    }
  }
  // Even without neighbours each cell contributes at least n² pairs.
  // Reject very dense overlaps before allocating the adjacency sets.
  let mut minimum = 0
  for _, owners in cells {
    minimum += owners.length() * owners.length()
    if minimum > 4000000 {
      return None
    }
  }
  let edges : Array[Map[String, Bool]] = Array::makei(names.length(), _ => {
    Map([])
  })
  let mut pairs = 0
  for key, owners in cells {
    let near = Map([])
    for i in owners {
      near[i] = true
    }
    // Count each shared edge once. Never wrap the last column onto the next row.
    if key % self.nx + 1 < self.nx && cells.get(key + 1) is Some(right) {
      for i in right {
        near[i] = true
      }
    }
    if cells.get(key + self.nx) is Some(below) {
      for i in below {
        near[i] = true
      }
    }
    pairs += owners.length() * near.length()
    if pairs > 4000000 {
      return None
    }
    for i in owners {
      for j, _ in near {
        if i != j {
          edges[i][names[j]] = true
          edges[j][names[i]] = true
        }
      }
    }
  }
  let result = Map([])
  for i, id in names {
    let linked = edges[i].keys().collect()
    linked.sort_by((a, b) => a.to_array().lexical_compare(b.to_array()))
    result[id] = linked
  }
  Some(result)
}
