///|
/// Shape and colour are independent. Keep all construction in a unit cylinder,
/// fit it once at the end, including the outermost sprays and roots.
priv struct Crown {
  at : @forge.Vec
  span : Double
  rise : Double
  slant : Double
  twist : Double
}

///|
fn saturate(x : Double) -> Double {
  x.clamp(min=0.0, max=1.0)
}

///|
fn toned(c : @forge.Vec, r : Double, g : Double, b : Double) -> @forge.Vec {
  @forge.vec(
    (c.x * r).clamp(min=0.0, max=255.0),
    (c.y * g).clamp(min=0.0, max=255.0),
    (c.z * b).clamp(min=0.0, max=255.0),
  )
}

///|
/// Follow a bent centre line, with a flared base and continuous bark stripes.
fn limb(
  m : @forge.Mesh,
  points : Array[(@forge.Vec, Double)],
  sides : Int32,
  bark : @forge.Vec,
  seed : Int32,
  curved~ : Bool = false,
  twist~ : Double = 0.0,
) -> Unit raise {
  let start = m.vertices.length()
  let mut side = @forge.vec(1, 0, 0)
  for k, item in points {
    let (p, r) = item
    let along = points[(k + 1).min(points.length() - 1)].0
      .plus(points[(k - 1).max(0)].0.times(-1))
      .unit()
    if k == 0 && along.x.abs() > 0.88 {
      side = @forge.vec(0, 0, 1)
    }
    let across = sweep_cross(along, side).unit()
    side = sweep_cross(across, along)
    for j in 0..<sides {
      let phase = TAU * j.to_double() / sides.to_double()
      let a = phase + twist * p.y
      let stripe = @forge.sample(seed, "bark/\{j}")
      let d = side.times(@math.cos(a)).plus(across.times(@math.sin(a)))
      let q = p.plus(d.times(r * (0.896 + 0.158 * stripe)))
      let i = m.vertices.length()
      if curved {
        // Carry broad, warm ridges along the grain. Widen only the
        // planted end, keeping the bottom ring on the ground plane.
        let flare = if twist != 0.0 {
          let heel = saturate(1 - p.y / 0.17)
          let toe = @math.cos(4 * a - twist * p.y)
          heel * heel * (0.21 + 0.57 * toe + 0.49 * toe * toe)
        } else if points[0].0.y == 0.0 {
          let foot = saturate(1 - p.y / 0.135)
          foot * foot * (0.2 + 0.43 * stripe * stripe)
        } else {
          0.0
        }
        let pos = q.plus(d.times(flare * r))
        let ridge = if twist == 0.0 {
          0.0
        } else {
          0.20 * @math.cos(3 * phase) +
          0.082 * @math.sin(6 * phase + 0.4 + twist * p.y)
        }
        let tone = (0.91 + stripe * 0.26 + ridge) *
          (1.0 - 0.33 * saturate((p.y - 0.26) * 3.9))
        m.vertex(
          @forge.vec(
            pos.x,
            if points[0].0.y == 0.0 {
              p.y + (pos.y - p.y) * saturate((p.y - 0.05) / 0.14)
            } else {
              pos.y
            },
            pos.z,
          ),
          toned(bark, tone * 1.04, tone * 1.18, tone * 1.1),
        )
      } else {
        let v = (0.68 + 0.56 * stripe) *
          (1 - 0.47 * saturate((p.y - 0.32) * 3.5))
        m.vertex(@forge.vec(q.x, q.y.max(0), q.z), toned(bark, v, v, v))
      }
      if k > 0 {
        let next = if j == sides - 1 { i - j } else { i + 1 }
        m.quad(i - sides, next - sides, next, i)
      }
    }
  }
  let last = m.vertices.length() - sides
  for j in 2..<sides {
    m.faces.push((start, start + j, start + j - 1))
    m.faces.push((last, last + j - 1, last + j))
  }
}

///|
fn crown_form(seed : Int32, narrow : Double, jitter : Double) -> Array[Crown] {
  let out = []
  let turn = TAU * @forge.sample(seed, "lean")
  let lean = 0.06 + 0.22 * @forge.sample(seed, "sway")
  for ring in 0..<3 {
    let n = [7, 5, 3][ring]
    let drift = (ring.to_double() - 0.48) * lean
    let width = 1.0 - narrow * ring.to_double() * 0.29
    for j in 0..<n {
      let s = @forge.derive_seed(seed, "crown/\{ring}/\{j}")
      let a = turn +
        TAU * (j.to_double() + 0.37 * @forge.sample(s, "angle")) / n.to_double() +
        ring.to_double() * 1.06
      let d = [0.594, 0.4, 0.253][ring] *
        width *
        (0.77 + 0.38 * @forge.sample(s, "reach"))
      let size = 0.81 + 0.38 * @forge.sample(s, "size")
      let span = [0.48, 0.46, 0.397][ring] * size * width
      let rise = [0.158, 0.175, 0.164][ring] * size
      let y = [0.605, 0.725, 0.825][ring] +
        jitter * (@forge.sample(s, "height") - 0.5) * 1.59
      out.push({
        at: @forge.vec(
          d * @math.cos(a) + drift * @math.cos(turn),
          y,
          d * @math.sin(a) + drift * @math.sin(turn),
        ),
        span,
        rise,
        slant: 0.18 + 0.25 * @forge.sample(s, "slant"),
        twist: a + 1.19 * @forge.sample(s, "twist") - 0.59,
      })
    }
  }
  out
}

///|
/// Larger volumes carry the light. Flecks in the shade have lower contrast.
fn foliage_paint(
  leaf : @forge.Vec,
  y : Double,
  up : Double,
  fleck : Double,
) -> @forge.Vec {
  let t = saturate(0.4 + (y - 0.685) * 1.31 + up * 0.31)
  let warm = saturate((leaf.x - leaf.y * 0.86) / 80)
  let v = 1.0 + (fleck - 0.5) * (0.09 + 0.32 * t)
  toned(
    leaf,
    (0.38 + 0.38 * warm + (1.19 - 0.84 * warm) * t) * v,
    (0.60 + 0.67 * t) * v,
    (0.86 - 0.15 * warm + 0.17 * t) * v,
  )
}

///|
fn Crown::point(
  self : Crown,
  normal : @forge.Vec,
  scale : Double,
) -> @forge.Vec {
  // The exposed shoulder reaches out, while the top grows back over
  // the supporting limb. Distort the cluster before planting the sprays.
  let dx = @math.cos(self.twist)
  let dz = @math.sin(self.twist)
  let out = normal.x * dx + normal.z * dz
  let cross = normal.x * dz - normal.z * dx
  let fold = @math.sin(5.2 * cross + self.twist + 2.9 * normal.y)
  let lean = self.slant * (0.76 * normal.y + 0.19 * out + 0.21 * fold)
  let radius = self.span * (1.03 + 0.11 * fold)
  self.at.plus(
    @forge.vec(
      (normal.x - lean * dx) * radius,
      (normal.y - out * 0.14 + fold * 0.138) * self.rise,
      (normal.z - lean * dz) * radius,
    ).times(scale),
  )
}

///|
fn Crown::distance_sq(self : Crown, p : @forge.Vec) -> Double {
  let d = p.plus(self.at.times(-1))
  (d.x * d.x + d.z * d.z) / (self.span * self.span) +
  d.y * d.y / (self.rise * self.rise)
}

///|
fn leaf_mass(
  m : @forge.Mesh,
  mass : Crown,
  leaf : @forge.Vec,
  seed : Int32,
  detail : Double,
  layered : Bool,
  neighbors : Array[Crown],
) -> Unit {
  let cols = (if layered { 10 } else { 7 }) + (detail * 6).to_int()
  let rows = (if layered { 5 } else { 4 }) + (detail * 4).to_int()
  let start = m.vertices.length()
  for j in 0..<=rows {
    let b = 3.141592653589793 * (j.to_double() / rows.to_double() - 0.5)
    let up = @math.sin(b)
    let pole = j == 0 || j == rows
    let len = if pole { 1 } else { cols }
    for i in 0..<len {
      let a = TAU *
        (i.to_double() + 0.43 * (j % 2).to_double()) /
        cols.to_double()
      let n = @forge.vec(
        @math.cos(b) * @math.cos(a),
        up,
        @math.cos(b) * @math.sin(a),
      )
      let noise = @forge.sample(seed, "lobe/\{j}/\{i}")
      if layered {
        // Keep the folds of the whole crown. Don't emboss every vertex.
        let surface = mass.point(n, 0.901 + 0.038 * noise)
        let mut contact = 0.0
        for other in neighbors {
          if other.at != mass.at {
            contact = contact.max(
              saturate((1.65 - other.distance_sq(surface)) * 1.3),
            )
          }
        }
        let p = if contact > 0 {
          mix_point(surface, mass.at, -0.074 * contact)
        } else {
          surface
        }
        let lift = saturate(
          0.53 + 0.31 * up * (1 - 0.77 * contact) + (p.y - 0.72) * 0.94,
        )
        let gold = saturate((leaf.x - leaf.y * 0.8) / 100)
        let v = 0.985 + 0.03 * noise
        m.vertex(
          p,
          toned(
            leaf,
            (0.45 + 0.23 * gold + (0.98 - 0.51 * gold) * lift) * v,
            (0.77 + 0.48 * lift) * v,
            (0.91 - 0.18 * gold + 0.10 * lift) * v,
          ),
        )
      } else {
        let p = mass.point(n, 0.85 + 0.138 * noise)
        m.vertex(p, foliage_paint(leaf, p.y, up, noise))
      }
    }
  }
  let end = m.vertices.length() - 1
  for i in 0..<cols {
    let k = (i + 1) % cols
    m.faces.push((start, start + 1 + i, start + 1 + k))
    m.faces.push((end, end - cols + k, end - cols + i))
    for j in 0..<(rows - 2) {
      let a = start + 1 + j * cols
      m.quad(a + i, a + cols + i, a + cols + k, a + k)
    }
  }
}

///|
/// A pair of leaves in one gently tilted plane. Inherit the underlying
/// triangle's colour and orientation so the sun reads as a single broad wash.
fn leaf_pair(
  m : @forge.Mesh,
  mass : Crown,
  face : (Int32, Int32, Int32),
  p : @forge.Vec,
  t : Double,
  spin : Double,
  seed : Int32,
  detail : Double,
) -> Unit raise {
  let (a, b, c) = face
  let scale = mass.span / mass.rise
  fn in_crown(v : @forge.Vec) -> @forge.Vec {
    let d = v.plus(p.times(-1))
    @forge.vec(d.x, d.y * scale, d.z)
  }
  let q = in_crown(m.vertices[a])
  let normal = sweep_cross(
    in_crown(m.vertices[b]).plus(q.times(-1)),
    in_crown(m.vertices[c]).plus(q.times(-1)),
  ).unit()
  // Use the horizontal tangent for the spray, with a modest rise towards light.
  let u = sweep_cross(
    normal,
    if normal.y.abs() < 0.93 {
      @forge.vec(0, 1, 0)
    } else {
      @forge.vec(1, 0, 0)
    },
  ).unit()
  let v = sweep_cross(normal, u)
  let angle = TAU * @forge.sample(seed, "roll")
  let forward = u.times(@math.cos(angle)).plus(v.times(@math.sin(angle)))
  let side = sweep_cross(normal, forward)
  let color = mix_point(
    m.colors[a],
    mix_point(m.colors[b], m.colors[c], spin),
    t,
  )
  let size = mass.span *
    (0.039 + 0.076 * @forge.sample(seed, "size")) *
    (1.18 - 0.33 * detail)
  let value = (0.063 + 0.092 * normal.y.max(0.0)) * @forge.sample(seed, "tint")
  let base = m.vertices.length()
  m.vertex(p, color)
  for
    i, point in [
      (0.28, -0.49),
      (0.83, -0.54),
      (0.64, -0.01),
      (1.0, 0.36),
      (0.44, 0.5),
    ] {
    let (x, y) = point
    let d = forward
      .times(x)
      .plus(side.times(y))
      .plus(normal.times(0.141 * x + 0.009))
      .times(size)
    m.vertex(
      p.plus(@forge.vec(d.x, d.y / scale, d.z)),
      toned(color, 1 + value * x, 1 + value * x * 0.76, 1 + value * x * 0.3),
    )
    if i > 0 {
      m.faces.push((base, base + i, base + i + 1))
    }
  }
}

///|
/// Version 1.2 keeps its original serrated fans and seed sequence.
fn sprays(
  m : @forge.Mesh,
  crowns : Array[Crown],
  index : Int32,
  first_face : Int32,
  leaf : @forge.Vec,
  seed : Int32,
  detail : Double,
  layered : Bool,
) -> Unit raise {
  let mass = crowns[index]
  let face_count = m.faces.length() - first_face
  let area = mass.span * (mass.span + mass.rise * 2)
  let count = if layered {
    (detail * (0.38 + 0.62 * detail) * 845 * area).to_int()
  } else {
    (detail * (0.34 + 0.66 * detail) * 1020 * area).to_int()
  }
  for i in 0..<count {
    let s = @forge.derive_seed(seed, "bud/\{i}")
    // Anchor the spray on an actual triangle, including on the silhouette.
    let (a, b, c) = m.faces[first_face + i * 37 % face_count]
    let t = @forge.sample(s, "row").sqrt()
    let spin = @forge.sample(s, "spin")
    let p = mix_point(
      m.vertices[a],
      mix_point(m.vertices[b], m.vertices[c], spin),
      t,
    )
    let delta = p.plus(mass.at.times(-1))
    let n = @forge.vec(delta.x, delta.y * mass.span / mass.rise, delta.z).unit()
    let up = n.y
    let mut buried = false
    for j, other in crowns {
      if j == index {
        continue
      }
      if other.distance_sq(p) < 0.76 {
        buried = true
        break
      }
    }
    if buried {
      continue
    }
    if layered {
      if up > -0.69 && @forge.sample(s, "coverage") < 1.0 - up.abs() * 0.28 {
        leaf_pair(m, mass, (a, b, c), p, t, spin, s, detail)
      }
      continue
    }
    let u = sweep_cross(
      n,
      if up.abs() < 0.9 {
        @forge.vec(0, 1, 0)
      } else {
        @forge.vec(1, 0, 0)
      },
    ).unit()
    let v = sweep_cross(n, u).unit()
    let angle = TAU * @forge.sample(s, "roll")
    let size = mass.span *
      (0.062 + 0.095 * @forge.sample(s, "size")) *
      (1.34 - 0.54 * detail)
    let origin = p.plus(n.times(-0.003 * mass.span))
    let first = m.vertices.length()
    let tint = @forge.sample(s, "tint")
    m.vertex(origin, foliage_paint(leaf, origin.y, up, tint * 0.7))
    // One continuous, serrated spray. Rows alternate long tips and short notches.
    for j in 0..<7 {
      let f = angle + j.to_double() * 0.65
      let radius = size * (if j % 2 == 0 { 0.92 } else { 0.62 })
      let d = u.times(@math.cos(f)).plus(v.times(@math.sin(f))).times(radius)
      let out = radius * 0.53
      let q = p.plus(
        @forge.vec(d.x + n.x * out, (d.y + n.y * out) * 0.48, d.z + n.z * out),
      )
      m.vertex(
        q,
        foliage_paint(leaf, q.y, up, tint + 0.18 * (j % 2).to_double() + 0.08),
      )
      if j > 0 {
        m.faces.push((first, first + j, first + j + 1))
      }
    }
  }
}

///|
/// Pick alternate members of the seven lower lobes, starting from the
/// lean of the stem. One neighbour rides a secondary shoot. The remaining
/// lobes stay high so the outline opens up below them.
fn spread_boughs(
  m : @forge.Mesh,
  crowns : Array[Crown],
  bark : @forge.Vec,
  seed : Int32,
  first : Int32,
  axis : (Double) -> @forge.Vec,
  jitter : Double,
) -> Unit raise {
  let count = 2 + (@forge.sample(seed, "forks") * 3).to_int()
  for j in 0..<7 {
    if j == 1 {
      continue
    } // companion of the first bough
    let index = (first + j) % 7
    let mass = crowns[index]
    let i = j / 2
    if j % 2 == 1 || i >= count {
      crowns[index] = {
        ..mass,
        at: mass.at.plus(@forge.vec(0, 1.00 * jitter, 0)),
      }
      continue
    }
    let s = @forge.derive_seed(seed, "arm/\{index}")
    let height = 0.207 +
      0.073 * i.to_double() +
      0.048 * @forge.sample(s, "joint")
    let start = axis(height)
    let outward = @forge.vec(mass.at.x, 0, mass.at.z).unit()
    let cross = @forge.vec(-outward.z, 0, outward.x)
    // Reach, shoulder height relative to the basal ring, spread, thickness.
    let (run, offset, spread, width) = [
        (0.83, -1.85, 0.65, 0.036),
        (0.75, -0.88, 0.78, 0.030),
        (0.64, -0.32, 0.93, 0.022),
        (0.56, 0.11, 0.97, 0.015),
      ][i]
    let reach = run + 0.16 * (@forge.sample(s, "reach") - 0.5)
    let level = 0.605 +
      jitter * (offset + 0.84 * (@forge.sample(s, "lift") - 0.5))
    let tip = outward.times(reach).plus(@forge.vec(0, level, 0))
    crowns[index] = {
      ..mass,
      at: tip,
      span: mass.span * spread,
      rise: mass.rise * spread * 0.91,
    }
    let bend = 0.24 * (@forge.sample(s, "bend") - 0.5)
    let thickness = width * (0.90 + 0.20 * @forge.sample(s, "width"))
    let arm = []
    let lift = (@forge.sample(s, "elbow") - 0.5) * 0.135
    // Distance along the limb, rise, lateral displacement and radius.
    // Start inside the stem, broaden at the junction, then turn up to the light.
    for
      (t, rise, sway, r) in [
        (0.0, 0.0, 0.0, 0.78),
        (0.094, 0.18, 0.18, 1.04),
        (0.20, 0.32, 0.44, 0.85),
        (0.39, 0.42 + lift, 0.97, 0.60),
        (0.62, 0.56 + lift, 0.79, 0.42),
        (0.84, 0.77, 0.12, 0.19),
        (1.0, 1.0, 0.0, 0.035),
      ] {
      let joint = mix_point(start, tip, t)
        .plus(@forge.vec(0, (rise - t) * (level - height), 0))
        .plus(cross.times(bend * sway))
      arm.push((joint, thickness * r))
    }
    limb(m, arm, 5, bark, s, curved=true)
    if i == 0 {
      let fork = arm[3].0
      let end = tip
        .plus(cross.times(0.29))
        .plus(outward.times(-0.14))
        .plus(@forge.vec(0, 0.72 * jitter, 0))
      let partner = (first + 1) % 7
      let tuft = crowns[partner]
      crowns[partner] = {
        ..tuft,
        at: end,
        span: tuft.span * 0.47,
        rise: tuft.rise * 0.46,
      }
      let elbow = mix_point(fork, end, 0.36)
        .plus(@forge.vec(0, 0.03, 0))
        .plus(cross.times(0.067))
      let wrist = mix_point(fork, end, 0.69)
        .plus(@forge.vec(0, 0.008, 0))
        .plus(cross.times(0.043))
      limb(
        m,
        [
          (fork, 0.31 * thickness),
          (elbow, 0.24 * thickness),
          (wrist, 0.15 * thickness),
          (end, 0.002),
        ],
        5,
        bark,
        s,
        curved=true,
      )
    } else if i == 1 || (i == 2 && @forge.sample(s, "split") > 0.55) {
      let fork = arm[4].0
      let side = cross.times(if bend < 0 { -1 } else { 1 })
      let end = tip
        .plus(side.times(0.61 * mass.span * spread))
        .plus(outward.times(-0.107))
      let elbow = mix_point(fork, end, 0.53)
        .plus(side.times(0.04))
        .plus(@forge.vec(0, 0.034, 0))
      limb(
        m,
        [(fork, 0.23 * thickness), (elbow, 0.13 * thickness), (end, 0.002)],
        5,
        bark,
        s,
        curved=true,
      )
    }
  }
}

///|
/// Start lateral limbs inside the stem, taper them into the individual lobes.
fn living_frame(
  m : @forge.Mesh,
  crowns : Array[Crown],
  bark : @forge.Vec,
  seed : Int32,
  detail : Double,
  dx : Double,
  dz : Double,
  spread : Double?,
) -> Unit raise {
  let turn = (@forge.sample(seed, "fork_side") * 7).to_int().min(6)
  let right = crowns[(turn + 2) % 7].at
  let back = crowns[(turn + 5) % 7].at
  let guide = @forge.vec(back.x - right.x, 0, back.z - right.z).unit()
  let roll = if spread is Some(_) {
    (0.052 + 0.035 * @forge.sample(seed, "arc")) * (if dx < 0 { -1 } else { 1 })
  } else {
    0.0
  }
  fn axis(h : Double) -> @forge.Vec {
    let t = h / 0.55
    let curve = 0.039 * @math.sin(t * 5.4) - 0.136 * t * t
    let stem = @forge.vec(dx * t, h, dz * t).plus(guide.times(curve))
    if roll == 0.0 {
      return stem
    }
    let side = @forge.vec(-guide.z, 0, guide.x)
    stem
    .plus(guide.times(roll * 0.39 * @math.sin(t * 6.5)))
    .plus(side.times(roll * t * @math.sin(t * 5.4)))
  }
  let leader = []
  for h in [0.0, 0.034, 0.079, 0.148, 0.215, 0.282, 0.335, 0.39, 0.465, 0.55] {
    let foot = saturate(1 - h / 0.123)
    let flare = 0.021 * foot * foot
    let taper = if spread is Some(_) {
      0.079 - 0.064 * h - 0.024 * saturate((h - 0.21) / 0.33)
    } else {
      0.080 - 0.083 * h - 0.026 * saturate((h - 0.315) / 0.245)
    }
    leader.push((axis(h), taper + flare))
  }
  if spread is Some(_) {
    let stem = axis(0.55)
    let mut top = crowns[7]
    for i in 8..<12 {
      if crowns[i].distance_sq(stem) < top.distance_sq(stem) {
        top = crowns[i]
      }
    }
    leader.push((mix_point(axis(0.605), top.at, 0.16), 0.011))
    leader.push((top.at, 0.005))
  } else {
    leader.push((crowns[13].at, 0.006))
  }
  limb(
    m,
    leader,
    if detail < 0.35 {
      8
    } else if spread is Some(_) {
      18
    } else {
      14
    },
    bark,
    seed,
    curved=true,
    twist=roll * 29,
  )
  if spread is Some(jitter) {
    return spread_boughs(m, crowns, bark, seed, (turn + 5) % 7, axis, jitter)
  }
  let s = @forge.derive_seed(seed, "arm/0")
  let start = axis(0.226 + 0.10 * @forge.sample(s, "height"))
  let delta = back.plus(start.times(-1))
  let side = @forge.vec(-delta.z, 0, delta.x)
  let bend = 0.35 * (@forge.sample(s, "bend") - 0.5)
  let thickness = 0.028 + 0.012 * @forge.sample(s, "width")
  let branch = []
  for k in 0..<=5 {
    let t = k.to_double() / 5
    let run = t * (1.6 - 0.6 * t)
    let rise = t + 0.036 * @math.sin(TAU * t) - 0.46 * t * (1 - t)
    let line = @forge.vec(delta.x * run, delta.y * rise, delta.z * run)
    let point = start.plus(line).plus(side.times(4 * bend * t * (1 - t)))
    let width = if k == 0 { 0.7 } else { 1.18 - 1.14 * t }
    branch.push((point, thickness * width))
  }
  limb(m, branch, 6, bark, s, curved=true)
}

///|
fn finish_crown(
  m : @forge.Mesh,
  crowns : Array[Crown],
  i : Int32,
  leaf : @forge.Vec,
  seed : Int32,
  detail : Double,
  layered : Bool,
  blend~ : Bool = false,
) -> Unit raise {
  let s = @forge.derive_seed(seed, "arm/\{i}")
  let first = m.faces.length()
  leaf_mass(
    m,
    crowns[i],
    leaf,
    s,
    detail,
    layered,
    if blend {
      crowns
    } else {
      []
    },
  )
  sprays(m, crowns, i, first, leaf, s, detail, layered)
}

///|
fn classic_frame(
  m : @forge.Mesh,
  crowns : Array[Crown],
  leaf : @forge.Vec,
  bark : @forge.Vec,
  seed : Int32,
  detail : Double,
  dx : Double,
  dz : Double,
  layered : Bool,
) -> Unit raise {
  let low = @forge.vec(dx * 0.54, 0.09, dz * 0.54)
  let fork = @forge.vec(dx, 0.215, dz)
  let top = @forge.vec(dx * 0.32, 0.51, dz * 0.32)
  limb(
    m,
    [
      (@forge.vec(0, 0, 0), 0.15),
      (low, 0.091),
      (fork, 0.077),
      (top, 0.053),
      (crowns[13].at, 0.012),
    ],
    10,
    bark,
    seed,
  )
  for i in 0..<6 {
    let a = i.to_double() * TAU / 6
    let s = @forge.derive_seed(seed, "root/\{i}")
    let d = @forge.vec(@math.cos(a), 0, @math.sin(a))
    limb(
      m,
      [
        (low, 0.057),
        (d.times(0.12).plus(@forge.vec(0, 0.034, 0)), 0.041),
        (
          d
          .times(0.22 + @forge.sample(s, "tip") * 0.1)
          .plus(@forge.vec(0, 0.006, 0)),
          0.005,
        ),
      ],
      5,
      bark,
      s,
    )
  }
  for i, crown in crowns {
    let s = @forge.derive_seed(seed, "arm/\{i}")
    // Pair adjacent outer crowns on a common scaffold, and let the
    // higher branches split off farther up the leader.
    let parent = if i < 7 { i - i % 2 } else { i }
    let fork_seed = @forge.derive_seed(seed, "fork/\{parent}")
    let start = mix_point(
      fork,
      top,
      (if i < 7 { 0.0 } else { 0.55 }) +
      0.33 * @forge.sample(fork_seed, "level"),
    )
    let elbow = mix_point(start, crowns[parent].at, 0.36).plus(
      @forge.vec(
        0.07 * @math.cos(parent.to_double()),
        -0.043,
        0.06 * @math.sin(parent.to_double()),
      ),
    )
    let joint = mix_point(elbow, crown.at, 0.53).plus(
      @forge.vec(
        0.047 * @math.cos(i.to_double()),
        -0.051 * @forge.sample(s, "droop"),
        0.08 * @math.sin(i.to_double()),
      ),
    )
    let branch = [(elbow, 0.029), (joint, 0.018), (crown.at, 0.006)]
    if i == parent {
      limb(m, [(start, 0.044)] + branch, 6, bark, s)
    } else {
      limb(m, branch, 5, bark, s)
    }
    if detail > 0.16 {
      let tip = crown.at.plus(
        @forge.vec(-0.45 * crown.span, 0, 0.3 * crown.span),
      )
      limb(m, [(joint, 0.019), (tip, 0.005)], 4, bark, s)
    }
    finish_crown(m, crowns, i, leaf, seed, detail, layered)
  }
}

///|
priv enum TreeForm {
  Serrated
  Layered
  SingleFork
  Spreading
}

///|
fn canopy(
  p : @forge.Params,
  seed : Int32,
  form : TreeForm,
) -> @forge.Mesh raise {
  let m = @forge.Mesh::new()
  let bark = @forge.color(p, "trunkColor")
  let leaf = @forge.color(p, "crownColor")
  let detail = @forge.num(p, "detail")
  let jitter = @forge.num(p, "crownJitter")
  let crowns = crown_form(seed, @forge.num(p, "taper"), jitter)
  let dx = (@forge.sample(seed, "dx") - 0.5) * 0.16
  let dz = (@forge.sample(seed, "dz") - 0.5) * 0.16
  match form {
    SingleFork | Spreading => {
      let spread = if form is Spreading { Some(jitter) } else { None }
      living_frame(m, crowns, bark, seed, detail, dx, dz, spread)
      for i in 0..<crowns.length() {
        finish_crown(m, crowns, i, leaf, seed, detail, true, blend=true)
      }
    }
    Serrated | Layered =>
      classic_frame(
        m,
        crowns,
        leaf,
        bark,
        seed,
        detail,
        dx,
        dz,
        form is Layered,
      )
  }
  let mut reach = 0.0
  let mut high = 0.0
  for v in m.vertices {
    reach = reach.max(v.x * v.x + v.z * v.z)
    high = high.max(v.y)
  }
  let scale = @forge.num(p, "radius") / reach.sqrt()
  let height = @forge.num(p, "height") / high
  m.map_vertices((v, c) => {
    (@forge.vec(v.x * scale, v.y * height, v.z * scale), c)
  })
}

///|
fn shape_seed_field() -> @forge.Field {
  @forge.field(
    Count(0, 2147483647),
    Json::null(),
    "复用原形可填原实例的 seed。省略时随实例变化。",
    appearance=true,
  )
}

///|
fn shape_seed(p : @forge.Params, seed : Int32) -> Int32 {
  match p.get("shapeSeed") {
    Some(Number(v, ..)) => v.to_int()
    _ => seed
  }
}

///|
fn natural_detail() -> @forge.Field {
  @forge.field(
    Numeric(0, 1),
    0.58,
    "细节量，近看可取 1，铺远景用 0。占地不变。",
    appearance=true,
  )
}

///|
fn register_canopy(
  book : @forge.Catalog,
  old : @forge.Entry,
  original : Map[String, @forge.Field],
) -> Unit raise {
  let fields = original.copy()
  fields["radius"] = @forge.field(
    Numeric(0.05, 10),
    1.17,
    "最大冠半径（米）",
  )
  fields["crownJitter"] = @forge.field(
    Numeric(0, 0.1),
    0.08,
    "各叶团的高度起伏占树高的比例",
    appearance=true,
  )
  fields["detail"] = natural_detail()
  let classic : @forge.Entry = {
    ..old,
    id: "forge/tree@1.2.0",
    purpose: "树，按种子长出分枝和叶簇。收窄树冠用 taper，转秋色改 crownColor。",
    tags: [
      "树", "树木", "tree", "树冠", "阔叶树", "叶簇", "种子", "随机树",
      "随机",
    ],
    fields,
    algorithm: Generator(p => tree_bounds(p), (p, s) => canopy(p, s, Serrated)),
  }
  let spreading = fields.copy()
  spreading["shapeSeed"] = shape_seed_field()
  @forge.register(book, {
    ..classic,
    id: "forge/tree@1.5.0",
    fields: spreading,
    purpose: "树，枝叶随种子一起长。taper 收冠，crownJitter 调高低，detail 调细节。",
    algorithm: Generator(p => tree_bounds(p), (p, s) => {
      canopy(p, shape_seed(p, s), Spreading)
    }),
  })
  @forge.register(book, {
    ..classic,
    id: "forge/tree@1.4.0",
    purpose: "树，种子变形。trunkColor 改干，crownColor 改叶，detail 调细节。",
    algorithm: Generator(p => tree_bounds(p), (p, s) => canopy(p, s, SingleFork)),
  })
  @forge.register(book, {
    ..classic,
    id: "forge/tree@1.3.0",
    purpose: "树，分枝托起叶簇。taper 收冠，crownColor 换色，远处调低 detail。",
    algorithm: Generator(p => tree_bounds(p), (p, s) => canopy(p, s, Layered)),
  })
  @forge.register(book, classic)
}
