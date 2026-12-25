///|
/// Manifest plus content-addressed local meshes. Hosts decide where to
/// write the strings and must reject different bytes for an existing key.
pub struct Pack {
  manifest : Json
  meshes : Map[String, String]
  // Counts refer to prototype JSON encoding, independent of file I/O.
  encoded : Int32
  reused : Int32
}

///|
fn vec3(out : Array[Double], v : @forge.Vec) -> Unit {
  out.push(v.x)
  out.push(v.y)
  out.push(v.z)
}

///|
fn normal(
  a : @forge.Vec,
  b : @forge.Vec,
  c : @forge.Vec,
  path : String,
) -> @forge.Vec raise {
  let u = b.plus(a.times(-1))
  let v = c.plus(a.times(-1))
  let n = @forge.vec(
    u.y * v.z - u.z * v.y,
    u.z * v.x - u.x * v.z,
    u.x * v.y - u.y * v.x,
  )
  let length = (n.x * n.x + n.y * n.y + n.z * n.z).sqrt()
  if !length.is_finite() || length <= 0 {
    raise @forge.Invalid(path + ": invalid or degenerate triangle")
  }
  n.times(1 / length)
}

///|
/// Arrays owned by the packer. No references to potentially mutable author
/// meshes survive the call. Hash only locates candidates; compare all bits,
/// including the sign of zero, before reusing a serialized prototype.
priv struct Prepared {
  positions : Array[Double]
  colors : Array[Double]
  normals : Array[Double]
  indices : Array[Int32]
}

///|
/// At most one full comparison per draw. A sample collision just means
/// doing the regular encoding, never substituting a different mesh.
fn Prepared::bucket(self : Prepared) -> Int32 {
  let h = Hasher(seed=0)
  h.combine_int(self.indices.length())
  h.combine_int(self.positions.length())
  for values in [self.positions, self.colors, self.normals] {
    let size = values.length()
    for i in [0, size / 6 * 3, size - 3] {
      h.combine_double(values[i])
      h.combine_double(values[i + 1])
      h.combine_double(values[i + 2])
    }
  }
  h.finalize()
}

///|
fn same_bits(a : Array[Double], b : Array[Double]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i, n in a {
    if n.reinterpret_as_uint64() != b[i].reinterpret_as_uint64() {
      return false
    }
  }
  true
}

///|
impl Eq for Prepared with fn equal(a, b) {
  same_bits(a.positions, b.positions) &&
  same_bits(a.colors, b.colors) &&
  same_bits(a.normals, b.normals) &&
  a.indices == b.indices
}

///|
fn Prepared::encode(self : Prepared) -> String {
  let doc : Json = {
    "positions": self.positions,
    "colors": self.colors,
    "normals": self.normals,
    "indices": self.indices,
  }
  doc.stringify()
}

///|
/// Split corners at hard edges. Index by original vertex and face normal
/// so adjacent coplanar triangles still share vertices.
fn prototype(
  m : @forge.Mesh,
  anchor : @forge.Vec,
  path : String,
  shading : ((@forge.Vec) -> @forge.Vec raise)?,
) -> Prepared raise {
  let n = m.vertices.length()
  if n != m.colors.length() || m.faces.is_empty() {
    raise @forge.Invalid(path + ": invalid mesh")
  }
  let positions = []
  let colors = []
  let normals = []
  let indices : Array[Int32] = []
  for i, p in m.vertices {
    let v = p.plus(anchor.times(-1))
    let c = m.colors[i]
    if !v.finite() ||
      !c.finite() ||
      c.x < 0 ||
      c.y < 0 ||
      c.z < 0 ||
      c.x > 255 ||
      c.y > 255 ||
      c.z > 255 {
      raise @forge.Invalid(path + ": invalid position or RGB")
    }
  }
  // Smooth vertices and the first face at a hard edge use a direct index.
  // Only additional directions for that vertex need the tuple map.
  let first = FixedArray::make(n, -1)
  let edges : Map[(Int32, Double, Double, Double), Int32] = Map([])
  for face in m.faces {
    let (a, b, c) = face
    if a < 0 || b < 0 || c < 0 || a >= n || b >= n || c >= n {
      raise @forge.Invalid(path + ": invalid triangle index")
    }
    let face_normal = normal(m.vertices[a], m.vertices[b], m.vertices[c], path)
    for i in [a, b, c] {
      let dir = match shading {
        None => face_normal
        Some(f) => f(m.vertices[i]).unit()
      }
      let j = first[i]
      let next = positions.length() / 3
      if j < 0 {
        first[i] = next
      } else {
        let offset = 3 * j
        if normals[offset] == dir.x &&
          normals[offset + 1] == dir.y &&
          normals[offset + 2] == dir.z {
          indices.push(j)
          continue
        }
        let key = (i, dir.x, dir.y, dir.z)
        if edges.get(key) is Some(other) {
          indices.push(other)
          continue
        }
        edges[key] = next
      }
      indices.push(next)
      vec3(positions, m.vertices[i].plus(anchor.times(-1)))
      vec3(colors, m.colors[i].times(1.0 / 255))
      vec3(normals, dir)
    }
  }
  { positions, colors, normals, indices, }
}

///|
/// FNV-1a is only a file lookup key. Compare complete contents on hits.
fn mesh_key(raw : String) -> String {
  let mut h : UInt64 = 14695981039346656037UL
  for i in 0..<raw.length() {
    h = (h ^ raw[i].to_uint64()) * 1099511628211UL
  }
  "m" + h.to_string(radix=16)
}

///|
fn parse_materials(style : Obj) -> Obj raise {
  let out : Obj = Map([])
  let raw = params(style, "materials", "style").copy()
  if !raw.contains("default") {
    raw["default"] = Json::empty_object()
  }
  for name, value in raw {
    let path = "materials." + name
    if name == "" {
      raise @forge.Invalid(path + ": empty key")
    }
    let spec = obj(value, path, "baseColor roughness metallic")
    let color = @forge.vector(
      spec.get_or_default("baseColor", [1, 1, 1]),
      path + ".baseColor",
      0,
      1,
    )
    let rough = @forge.number(
      spec.get_or_default("roughness", 0.8),
      path + ".roughness",
      0,
      1,
    )
    let metal = @forge.number(
      spec.get_or_default("metallic", 0),
      path + ".metallic",
      0,
      1,
    )
    out[name] = {
      "baseColor": color.to_json(),
      "roughness": rough,
      "metallic": metal,
    }
  }
  out
}

///|
fn bindings(
  style : Obj,
  kind : String,
  materials : Obj,
) -> Map[String, Obj] raise {
  let out : Map[String, Obj] = Map([])
  for key, v in params(style, kind, "style") {
    let path = kind + "." + key
    let b = obj(v, path, "material external version anchor")
    if key == "" || b.is_empty() {
      raise @forge.Invalid(path + ": empty binding")
    }
    if b.contains("material") && !materials.contains(str(b, "material", path)) {
      raise @forge.Invalid(path + ": unknown material")
    }
    if b.contains("external") || b.contains("version") || b.contains("anchor") {
      let resource = str(b, "external", path)
      if resource.has_prefix("/") ||
        resource.contains("..") ||
        resource.contains(":") ||
        resource.contains("\\") {
        raise @forge.Invalid(path + ": invalid external key")
      }
      ignore(str(b, "version", path))
      ignore(
        @forge.vector(
          b.get_or_default("anchor", [0, 0, 0]),
          path + ".anchor",
          -10000,
          10000,
        ),
      )
    }
    out[key] = b
  }
  out
}

///|
/// Apply the same ordered bindings for search and export. Only the exporter
/// needs the draw closure. Hidden descendants never acquire a binding.
fn Scene::bind_style(
  self : Scene,
  style : Json,
  rows : Array[Json],
  emit : (Node, Obj) -> Bool raise,
) -> Obj raise {
  let options = obj(style, "style", "materials sources slots assets paths")
  let materials = parse_materials(options)
  let sources = bindings(options, "sources", materials)
  let slots = bindings(options, "slots", materials)
  let aliases = bindings(options, "assets", materials)
  let targets = bindings(options, "paths", materials)
  let hidden : Map[String, Bool] = Map([])
  let inherited : Map[String, Json] = Map([])
  for i, node in self.nodes {
    let row = obj(rows[i], node.id, "")
    node.world.validate(node.id)
    let parent = node.parent.unwrap_or("")
    if hidden.contains(parent) {
      hidden[node.id] = true
      row.remove("external")
      row.remove("version")
      continue
    }
    let (source, external, anchor) = match node.part {
      Some(part) => (part.source, part.external, part.bounds.anchor)
      None => {
        let a = asset_at(self.assets, node.asset, node.id)
        match a.kind {
          Built(e, _) => (e.id, None, a.bounds.anchor)
          External(k, v) => (k, Some((k, v)), a.bounds.anchor)
          Group(_, _) => ("recipe/group@1", None, a.bounds.anchor)
        }
      }
    }
    let slot = match node.part {
      Some(p) => p.slot
      None => None
    }
    if slot is Some(key) {
      row["slot"] = Json::string(key)
    }
    let mut material = inherited.get_or_default(parent, "default")
    let mut resource = external
    let mut pivot = anchor.to_json()
    for
      binding in [
        sources.get(source),
        slots.get(slot.unwrap_or("")),
        aliases.get(node.asset),
        targets.get(node.id),
      ] {
      if binding is Some(b) {
        if b.get("material") is Some(mat) {
          material = mat
        }
        if b.contains("external") {
          resource = Some(
            (str(b, "external", node.id), str(b, "version", node.id)),
          )
          pivot = b.get_or_default("anchor", [0, 0, 0])
          hidden[node.id] = true
        }
      }
    }
    inherited[node.id] = material
    if resource is Some((key, version)) {
      row["external"] = Json::string(key)
      row["version"] = Json::string(version)
      row["resourceAnchor"] = pivot
      row["material"] = material
      continue
    }
    if emit(node, row) {
      row["material"] = material
    }
  }
  materials
}

///|
fn Scene::material_rows(self : Scene, style : Json) -> Obj raise {
  let rows = self.nodes.map(_ => Json::empty_object())
  ignore(
    self.bind_style(style, rows, (n, _) => {
      match n.part {
        Some(part) => part.draw is Some(_)
        None => self.assets[n.asset].kind is Built(_, _)
      }
    }),
  )
  let results : Obj = Map([])
  for i, n in self.nodes {
    results[n.id] = rows[i]
  }
  results
}

///|
pub fn Scene::pack(
  self : Scene,
  style~ : Json = Json::empty_object(),
  zone? : Zone,
) -> Pack raise {
  self.pack_with_checks(style, zone)
}

///|
fn Scene::pack_with_checks(
  self : Scene,
  style : Json,
  zone : Zone?,
  checks? : Obj,
) -> Pack raise {
  let (pack, _, _) = self.pack_visible(style, zone, Map([]), checks?) catch {
    PackLimit(msg) => raise @forge.Invalid(msg)
    err => raise err
  }
  pack
}

///|
/// Distinguish capacity errors from invalid author geometry. Only the former
/// may trigger an explicitly requested lower-detail retry.
priv suberror PackLimit {
  PackLimit(String)
}

///|
/// Keep every instance and its material. Suppress only the selected local
/// draws, before tessellation and the ordinary per-instance budget checks.
fn Scene::pack_visible(
  self : Scene,
  style : Json,
  zone : Zone?,
  hide : Map[String, Bool],
  checks? : Obj,
) -> (Pack, Int32, Int32) raise {
  let table : Obj = Map([])
  let blobs : Map[String, String] = Map([])
  let doc = obj(self.layout(), "layout", "")
  let rows = arr(doc, "instances", "layout")
  let mut vertices = 0
  let mut faces = 0
  let mut bytes = 0
  let mut encoded = 0
  let mut reused = 0
  // Per-pack admission limits: up to 8 MiB of numeric payload plus array
  // capacity and table overhead. A full cache never blocks a valid pack.
  let reuse : Map[Int32, (Prepared, String)] = Map([])
  let mut remaining = 8 * 1024 * 1024
  fn intern(data : Prepared, id : String) -> String raise {
    let bucket = data.bucket()
    if reuse.get(bucket) is Some((cached, key)) && cached == data {
      reused += 1
      return key
    }
    let raw = data.encode()
    encoded += 1
    let key = mesh_key(raw)
    if blobs.get(key) is Some(prev) {
      if prev != raw {
        raise @forge.Invalid(id + ": mesh key collision " + key)
      }
    } else {
      bytes += raw.length()
      if bytes > 134217728 {
        raise PackLimit(id + ": prototype budget exceeded")
      }
      blobs[key] = raw
      table[key] = Json::string("meshes/" + key + ".json")
      // Only shelf capture and replay request this secondary comparison.
      // A known byte key needs no extra encoding on replay.
      if checks is Some(keys) && !keys.contains(key) {
        keys[key] = Json::string(data.replay_key())
      }
    }
    let cost = 24 * data.positions.length() + 4 * data.indices.length()
    if cost <= remaining && reuse.length() < 2048 && !reuse.contains(bucket) {
      reuse[bucket] = (data, key)
      remaining -= cost
    }
    key
  }
  let pending = hide.copy()
  let materials = self.bind_style(style, rows, (node, row) => {
    if !pending.is_empty() && pending.contains(node.id) {
      pending.remove(node.id)
      return true
    }
    guard self.geometry(node) is Some((m, origin)) else { return false }
    vertices += m.vertices.length()
    faces += m.faces.length()
    if vertices > 500000 || faces > 1000000 {
      raise PackLimit(node.id + ": mesh budget exceeded")
    }
    let shading = match node.part {
      Some(p) => p.normal
      None => None
    }
    let data = prototype(m, origin, node.id, shading) catch {
      @forge.Invalid(msg) => raise @forge.Invalid(node.id + ": " + msg)
      err => raise err
    }
    row["mesh"] = Json::string(intern(data, node.id))
    true
  })
  for id, _ in pending {
    raise @forge.Invalid(id + ": cannot hide external or replaced geometry")
  }
  doc["packVersion"] = 1
  doc["zone"] = match zone {
    None => Json::null()
    Some(z) => {
      let rec = obj(z.record(self), "zone", "")
      rec.remove("layout")
      rec.remove("obj")
      Json::object(rec)
    }
  }
  doc["meshes"] = Json::object(table)
  doc["materials"] = Json::object(materials)
  (
    { manifest: Json::object(doc), meshes: blobs, encoded, reused, },
    vertices,
    faces,
  )
}
