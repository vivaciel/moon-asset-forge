///|
/// Ground disks are conservative for rotated rectangular units. A missing
/// footprint cannot silently turn a layer into an empty obstacle.
fn ground_radius(unit : @forge.Footprint) -> Double raise {
  match (unit.size, unit.radius) {
    (Some(s), None) => @math.hypot(s.x, s.z) * 0.5
    (None, Some(r)) => r
    _ => raise @forge.Invalid("expected a rectangle or ground radius")
  }
}

///|
priv struct Disk {
  center : @forge.Vec
  radius : Double
}

///|
fn disk(pose : @forge.Transform, unit : @forge.Footprint) -> Disk raise {
  pose.validate("avoid")
  unit.check("avoid")
  if pose.axis.x.abs() > 1.0e-9 || pose.axis.z.abs() > 1.0e-9 {
    raise @forge.Invalid("avoid: expected upright placement")
  }
  { center: pose.position, radius: pose.scale * ground_radius(unit), }
}

///|
fn free(disks : Array[Disk], candidate : Disk, gap : Double) -> Bool {
  for other in disks {
    let dx = other.center.x - candidate.center.x
    let dz = other.center.z - candidate.center.z
    let distance = other.radius + candidate.radius + gap
    if dx * dx + dz * dz < distance * distance {
      return false
    }
  }
  true
}

///|
/// Snapshot an earlier layer of upright parts in their parent's coordinates.
/// Pass to Call::mix as keep. No retry, displacement or change of slot keys.
pub fn avoid(
  parts : Array[@forge.Part],
  gap~ : Double = 0.0,
) -> ((@forge.Transform, @forge.Footprint) -> Bool raise) raise {
  if !gap.is_finite() || gap < 0 {
    raise @forge.Invalid("avoid: expected nonnegative finite gap")
  }
  let occupied = parts.map(p => disk(p.pose, p.bounds))
  (pose, unit) => free(occupied, disk(pose, unit), gap)
}

///|
fn cluster(
  space : @forge.Space,
  unit : @forge.Footprint,
  p : @forge.Params,
  seed : Int32,
) -> @forge.Plan raise {
  guard space is Rect(area) else {
    raise @forge.Invalid("cluster: expected rectangle")
  }
  let radius = ground_radius(unit)
  let count = @forge.num(p, "count").to_int()
  let groups = @forge.num(p, "groups").to_int()
  let spread = @forge.num(p, "spread")
  let gap = @forge.num(p, "gap")
  let slots : Array[@forge.Placement] = []
  let occupied : Array[Disk] = []
  if area.width >= radius * 2 && area.depth >= radius * 2 {
    let centers = Array::makei(groups, i => {
      let x = @forge.sample(seed, "group/\{i}/x")
      let z = @forge.sample(seed, "group/\{i}/z")
      @forge.vec(
        radius + x * (area.width - 2 * radius),
        0,
        radius + z * (area.depth - 2 * radius),
      )
    })
    for i in 0..<(count * 12) {
      if slots.length() == count {
        break
      }
      let key = "p\{i}"
      let center = centers[i % groups]
      let angle = @forge.sample(seed, key + "/angle") * 6.283185307179586
      let distance = @forge.sample(seed, key + "/r").sqrt() * spread
      let x = center.x + distance * @math.cos(angle)
      let z = center.z + distance * @math.sin(angle)
      if x < radius ||
        x > area.width - radius ||
        z < radius ||
        z > area.depth - radius {
        continue
      }
      let point = @forge.vec(x, 0, z)
      let candidate : Disk = { center: point, radius, }
      if free(occupied, candidate, gap) {
        occupied.push(candidate)
        slots.push({
          key,
          pose: @forge.transform(
            point,
            yaw=@forge.sample(seed, key + "/yaw") * 360,
          ),
        })
      }
    }
  }
  let warnings = if slots.length() < count {
    ["placed \{slots.length()} of \{count}"]
  } else {
    []
  }
  { placements: slots, warnings, }
}

///|
fn register_cluster(book : @forge.Catalog) -> Unit raise {
  let example : Json = {
    "format": 1,
    "seed": 7,
    "assets": [
      { "id": "rugged", "source": "forge/rounded-box@1" },
      { "id": "plain", "source": "forge/brick@1.0.0" },
    ],
    "scene": [
      {
        "id": "field",
        "mix": [{ "asset": "rugged" }, { "asset": "plain" }],
        "reserve": [1, 1, 1],
        "width": 20,
        "depth": 16,
        "rule": "forge/cluster@1",
        "params": { "count": 18, "groups": 3, "spread": 4 },
      },
    ],
  }
  @forge.register(book, {
    id: "forge/cluster@1",
    purpose: "矩形区域内成团散布，混排共享占地",
    tags: ["cluster", "成团", "散布", "混排"],
    contract: "直立矩形按底面外接圆避让，圆形按半径。键为候选点编号，密度过高时返回警告",
    fields: {
      "count": @forge.field(
        Count(0, 1000),
        24,
        "目标数量，最多尝试 12 倍",
      ),
      "groups": @forge.field(
        Count(1, 256),
        4,
        "团中心数量，团间可能重叠",
      ),
      "spread": @forge.field(
        Numeric(0, 10000),
        3,
        "距团中心最远距离（米）",
      ),
      "gap": @forge.field(
        Numeric(0, 10000),
        0,
        "占地圆之间最小净距（米）",
      ),
    },
    algorithm: Spatial("library/cluster.mbt#cluster", example, cluster),
  })
}
